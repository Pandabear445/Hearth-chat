//! A small Socket.IO v4 client (Engine.IO protocol 4, WebSocket transport only), enough for the test bot, with the
//! web client's reconnect and sign-out rules (public/js/conn.js). The Dart app has its own implementation of the same
//! protocol (app/lib/core/realtime); docs/native-design/socketio-decision.md says why there is no third-party client.
//!
//! Wire format, as the server's socket.io 4.8 / engine.io 6.6 speak it over a WebSocket:
//!   engine.io  0{json} open (sid, pingInterval, pingTimeout), 1 close, 2 ping (server -> client), 3 pong, 4 message,
//!              6 noop; binary attachments are WebSocket binary frames, sent right after the packet that counts them
//!   socket.io  (inside an engine.io message) 0 CONNECT {auth}, 1 DISCONNECT, 2 EVENT [name, ...args],
//!              3 ACK [..], 4 CONNECT_ERROR {message}, 5 BINARY_EVENT, 6 BINARY_ACK; an ack id is the number right
//!              after the type (and after "<n>-" for binary packets)

use serde_json::{json, Value};
use std::collections::{HashMap, VecDeque};
use std::io::ErrorKind;
use std::net::TcpStream;
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tungstenite::stream::MaybeTlsStream;
use tungstenite::{client::IntoClientRequest, Message, WebSocket};

/// What the connection tells its owner.
#[derive(Debug, Clone)]
pub enum SioEvent {
    Connected,
    /// The server refused the connection (its middleware's message: "unauthorized", "maintenance", "rate_limited",
    /// "too_many_connections").
    ConnectError(String),
    /// An event from the server: its name and arguments.
    Event(String, Vec<Value>),
    /// The connection closed: "io server disconnect", "transport close", "ping timeout" or "transport error".
    Disconnected(String),
    /// The rules say this device is signed out (conn.js onSignedOut): no more reconnects.
    SignedOut(String),
}

enum Out {
    Emit(String, Vec<Value>, Option<Sender<Vec<Value>>>),
    Close,
}

/// An emit waiting for the connection: (event name, arguments, where its acknowledgement goes).
type Held = (String, Vec<Value>, Option<Sender<Vec<Value>>>);

/// How many emits wait for the connection at most (socket.io-client's sendBuffer has no limit; a test bot that
/// floods while down would otherwise replay all of it at once and be dropped again). The oldest go first.
const MAX_HELD: usize = 1000;

fn hold(held: &mut VecDeque<Held>, e: Held) {
    if held.len() >= MAX_HELD {
        held.pop_front();
    }
    held.push_back(e);
}

/// conn.js's decision after a close or a refusal: reconnect after a delay, or treat it as a sign-out.
#[derive(Debug, Clone, PartialEq)]
pub enum Next {
    Reconnect(Duration),
    SignOut(String),
    /// Wait for a new token (token_rotated); sign out if none comes.
    AwaitToken,
}

/// The reconnect rules of public/js/conn.js plus socket.io-client's backoff, as plain functions (unit-tested).
pub mod rules {
    use super::Next;
    use std::time::Duration;

    pub const RETRY_MS: u64 = 2000;

    /// socket.io-client's default backoff: 1 s doubling up to 5 s, each with up to 50 % random jitter.
    pub fn backoff(attempt: u32, jitter: f64) -> Duration {
        let base = (1000u64 << attempt.min(16)).min(5000) as f64;
        let deviation = (jitter.clamp(0.0, 1.0) * 2.0 - 1.0) * 0.5 * base;
        Duration::from_millis((base + deviation).clamp(0.0, 5000.0) as u64)
    }

    /// After the server sent 'session:revoked'.
    pub fn on_revoked(reason: &str) -> Next {
        if reason == "token_rotated" {
            Next::AwaitToken
        } else {
            Next::SignOut(reason.to_string())
        }
    }

    /// After the server refused the connection.
    pub fn on_connect_error(message: &str) -> Next {
        match message {
            "unauthorized" => Next::AwaitToken,
            // Maintenance has its own retry on the web (the app polls /api/config); here: wait as for a refusal.
            _ => Next::Reconnect(Duration::from_millis(RETRY_MS * 5)),
        }
    }

    /// After the connection closed. `flooded`: the server sent 'flood' first.
    pub fn on_disconnect(reason: &str, flooded: bool, attempt: u32, jitter: f64) -> Next {
        if reason == "io server disconnect" {
            Next::Reconnect(Duration::from_millis(if flooded { RETRY_MS * 5 } else { RETRY_MS }))
        } else {
            Next::Reconnect(backoff(attempt, jitter))
        }
    }
}

/// Options for a connection.
#[derive(Clone)]
pub struct Options {
    /// The server, e.g. http://127.0.0.1:45678
    pub base: String,
    /// The session token; shared so a rotated token is used on the next connect.
    pub token: Arc<Mutex<String>>,
    /// Extra HTTP headers for the WebSocket handshake (tests: X-Forwarded-For).
    pub headers: Vec<(String, String)>,
    pub reconnect: bool,
}

/// A live Socket.IO connection run by a thread of its own. Events arrive on `events`.
pub struct Socket {
    out: Sender<Out>,
    pub events: Receiver<SioEvent>,
}

impl Socket {
    pub fn connect(opts: Options) -> Socket {
        let (out_tx, out_rx) = channel();
        let (ev_tx, ev_rx) = channel();
        std::thread::spawn(move || run(opts, out_rx, ev_tx));
        Socket { out: out_tx, events: ev_rx }
    }

    /// Emits an event without waiting.
    pub fn emit(&self, name: &str, args: Vec<Value>) {
        let _ = self.out.send(Out::Emit(name.to_string(), args, None));
    }

    /// Emits an event and waits for the server's acknowledgement (the arguments it called back with).
    pub fn emit_ack(&self, name: &str, args: Vec<Value>, timeout: Duration) -> Option<Vec<Value>> {
        let (tx, rx) = channel();
        self.out.send(Out::Emit(name.to_string(), args, Some(tx))).ok()?;
        rx.recv_timeout(timeout).ok()
    }

    pub fn close(&self) {
        let _ = self.out.send(Out::Close);
    }
}

type Ws = WebSocket<MaybeTlsStream<TcpStream>>;

fn ws_url(base: &str) -> String {
    let b = base.trim_end_matches('/');
    let b =
        b.strip_prefix("https://").map(|r| format!("wss://{r}")).unwrap_or_else(|| b.replacen("http://", "ws://", 1));
    format!("{b}/socket.io/?EIO=4&transport=websocket")
}

/// One encoded socket.io packet: the text frame and the binary attachments that follow it.
pub fn encode(kind: u8, id: Option<u64>, data: &Value) -> (String, Vec<Vec<u8>>) {
    let mut bins = Vec::new();
    let data = take_binaries(data, &mut bins);
    let kind = if bins.is_empty() {
        kind
    } else if kind == 2 {
        5
    } else if kind == 3 {
        6
    } else {
        kind
    };
    let mut s = format!("4{kind}");
    if !bins.is_empty() {
        s.push_str(&format!("{}-", bins.len()));
    }
    if let Some(id) = id {
        s.push_str(&id.to_string());
    }
    s.push_str(&data.to_string());
    (s, bins)
}

// Binary values travel as {"_placeholder":true,"num":n}; in this client a binary value is {"$bytes": base64}.
fn take_binaries(v: &Value, bins: &mut Vec<Vec<u8>>) -> Value {
    match v {
        Value::Object(m) if m.len() == 1 && m.get("$bytes").is_some_and(Value::is_string) => {
            use base64::{engine::general_purpose::STANDARD, Engine};
            bins.push(STANDARD.decode(m["$bytes"].as_str().unwrap_or("")).unwrap_or_default());
            json!({ "_placeholder": true, "num": bins.len() - 1 })
        }
        Value::Object(m) => Value::Object(m.iter().map(|(k, x)| (k.clone(), take_binaries(x, bins))).collect()),
        Value::Array(a) => Value::Array(a.iter().map(|x| take_binaries(x, bins)).collect()),
        x => x.clone(),
    }
}

fn put_binaries(v: Value, bins: &[Vec<u8>]) -> Value {
    use base64::{engine::general_purpose::STANDARD, Engine};
    match v {
        Value::Object(m) if m.get("_placeholder") == Some(&Value::Bool(true)) => {
            let n = m.get("num").and_then(Value::as_u64).unwrap_or(u64::MAX) as usize;
            bins.get(n).map(|b| json!({ "$bytes": STANDARD.encode(b) })).unwrap_or(Value::Null)
        }
        Value::Object(m) => Value::Object(m.into_iter().map(|(k, x)| (k, put_binaries(x, bins))).collect()),
        Value::Array(a) => Value::Array(a.into_iter().map(|x| put_binaries(x, bins)).collect()),
        x => x,
    }
}

/// A decoded socket.io packet (the part after the engine.io "4").
#[derive(Debug, PartialEq)]
pub struct Packet {
    pub kind: u8,
    pub attachments: usize,
    pub id: Option<u64>,
    pub data: Value,
}

pub fn decode(s: &str) -> Option<Packet> {
    let b = s.as_bytes();
    let kind = (*b.first()? as char).to_digit(10)? as u8;
    let mut i = 1;
    let mut attachments = 0;
    if kind == 5 || kind == 6 {
        let dash = s[1..].find('-')? + 1;
        attachments = s[1..dash].parse().ok()?;
        i = dash + 1;
    }
    // A namespace other than "/" starts with '/' and ends at ','.
    if b.get(i) == Some(&b'/') {
        i = s[i..].find(',').map(|j| i + j + 1)?;
    }
    let digits = b[i..].iter().take_while(|c| c.is_ascii_digit()).count();
    let id = if digits > 0 { s[i..i + digits].parse().ok() } else { None };
    i += digits;
    let data = if i < s.len() { serde_json::from_str(&s[i..]).ok()? } else { Value::Null };
    Some(Packet { kind, attachments, id, data })
}

fn run(opts: Options, out: Receiver<Out>, ev: Sender<SioEvent>) {
    let mut attempt = 0u32;
    // Emits made while there is no connection (between sessions, or before the server's CONNECT ack): sent once
    // the namespace is connected, never thrown away.
    let mut held: VecDeque<Held> = VecDeque::new();
    let mut seed = 0x9e37_79b9_7f4a_7c15u64;
    let mut jitter = move || {
        seed ^= seed << 13;
        seed ^= seed >> 7;
        seed ^= seed << 17;
        (seed % 1000) as f64 / 1000.0
    };
    loop {
        let token_used = opts.token.lock().map(|t| t.clone()).unwrap_or_default();
        let next = match session(&opts, &token_used, &out, &ev, &mut held) {
            Ended::Closed => return,
            Ended::Refused(msg) => {
                let _ = ev.send(SioEvent::ConnectError(msg.clone()));
                rules::on_connect_error(&msg)
            }
            Ended::Revoked(reason) => rules::on_revoked(&reason),
            Ended::Down(reason, flooded, was_up) => {
                let _ = ev.send(SioEvent::Disconnected(reason.clone()));
                if was_up {
                    attempt = 0;
                }
                let n = rules::on_disconnect(&reason, flooded, attempt, jitter());
                // Only the backoff counts attempts (socket.io-client resets it on every successful connect).
                if reason != "io server disconnect" {
                    attempt += 1;
                }
                n
            }
        };
        let wait = match next {
            Next::SignOut(why) => {
                let _ = ev.send(SioEvent::SignedOut(why));
                return;
            }
            Next::AwaitToken => {
                // conn.js tokenMoved: a new token for this sign-in within 15 s, or it's a sign-out.
                let until = Instant::now() + Duration::from_secs(15);
                loop {
                    if opts.token.lock().map(|t| *t != token_used).unwrap_or(false) {
                        break Duration::ZERO;
                    }
                    if Instant::now() > until {
                        let _ = ev.send(SioEvent::SignedOut("token_rotated".into()));
                        return;
                    }
                    std::thread::sleep(Duration::from_millis(100));
                }
            }
            Next::Reconnect(d) => d,
        };
        if !opts.reconnect {
            return;
        }
        // Wait, but stop at once if the owner closes; emits made meanwhile wait for the next connection.
        let until = Instant::now() + wait;
        loop {
            match out.recv_timeout(until.saturating_duration_since(Instant::now())) {
                Ok(Out::Close) | Err(RecvTimeoutError::Disconnected) => return,
                Ok(Out::Emit(name, args, ack)) => hold(&mut held, (name, args, ack)),
                Err(RecvTimeoutError::Timeout) => break,
            }
        }
    }
}

enum Ended {
    Closed,
    Refused(String),
    Revoked(String),
    /// reason, flooded, whether it had connected
    Down(String, bool, bool),
}

fn open(opts: &Options) -> Result<Ws, String> {
    let mut req = ws_url(&opts.base).into_client_request().map_err(|e| e.to_string())?;
    for (k, v) in &opts.headers {
        let name = tungstenite::http::HeaderName::from_bytes(k.as_bytes()).map_err(|e| e.to_string())?;
        req.headers_mut().insert(name, v.parse().map_err(|_| "bad header")?);
    }
    let (ws, _) = tungstenite::connect(req).map_err(|e| e.to_string())?;
    // (tungstenite is built without TLS here: ws:// only, so the plain stream is the only one there is. With a TLS
    // feature on, its inner TcpStream needs the same read timeout, or a read blocks until the next server frame.)
    #[allow(irrefutable_let_patterns)]
    if let MaybeTlsStream::Plain(s) = ws.get_ref() {
        s.set_read_timeout(Some(Duration::from_millis(50))).map_err(|e| e.to_string())?;
    }
    Ok(ws)
}

fn session(
    opts: &Options,
    token: &str,
    out: &Receiver<Out>,
    ev: &Sender<SioEvent>,
    held: &mut VecDeque<Held>,
) -> Ended {
    let mut ws = match open(opts) {
        Ok(ws) => ws,
        Err(e) => return Ended::Down(format!("transport error: {e}"), false, false),
    };
    let mut up = false;
    let mut flooded = false;
    let mut ping_deadline = Instant::now() + Duration::from_secs(30);
    let mut ping_window = Duration::from_secs(30);
    let mut acks: HashMap<u64, Sender<Vec<Value>>> = HashMap::new();
    let mut next_id = 0u64;
    let mut pending: Option<(Packet, Vec<Vec<u8>>)> = None;
    loop {
        // Outgoing.
        while let Ok(o) = out.try_recv() {
            match o {
                Out::Close => {
                    let _ = ws.send(Message::text("41"));
                    let _ = ws.close(None);
                    return Ended::Closed;
                }
                Out::Emit(name, args, ack) => hold(held, (name, args, ack)),
            }
        }
        // Events only once the namespace is connected (socket.io closes a connection that sends one before:
        // "invalid state").
        while up && let Some((name, args, ack)) = held.pop_front() {
            let mut data = vec![Value::String(name)];
            data.extend(args);
            let id = ack.map(|tx| {
                next_id += 1;
                acks.insert(next_id, tx);
                next_id
            });
            let (text, bins) = encode(2, id, &Value::Array(data));
            if ws.send(Message::text(text)).is_err() {
                return Ended::Down("transport error".into(), flooded, up);
            }
            for b in bins {
                let _ = ws.send(Message::binary(b));
            }
        }
        if Instant::now() > ping_deadline {
            return Ended::Down("ping timeout".into(), flooded, up);
        }
        let msg = match ws.read() {
            Ok(m) => m,
            Err(tungstenite::Error::Io(e)) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {
                continue
            }
            Err(_) => return Ended::Down("transport close".into(), flooded, up),
        };
        let text = match msg {
            Message::Text(t) => t.to_string(),
            Message::Binary(b) => {
                if let Some((p, mut bins)) = pending.take() {
                    bins.push(b.to_vec());
                    if bins.len() < p.attachments {
                        pending = Some((p, bins));
                        continue;
                    }
                    let p = Packet { data: put_binaries(p.data, &bins), ..p };
                    if let Some(end) = handle(p, ev, &mut acks, &mut flooded) {
                        return end;
                    }
                }
                continue;
            }
            Message::Close(_) => return Ended::Down("transport close".into(), flooded, up),
            _ => continue,
        };
        match text.as_bytes().first() {
            Some(b'0') => {
                let o: Value = serde_json::from_str(&text[1..]).unwrap_or(Value::Null);
                let iv = o["pingInterval"].as_u64().unwrap_or(25000);
                let to = o["pingTimeout"].as_u64().unwrap_or(20000);
                ping_window = Duration::from_millis(iv + to);
                ping_deadline = Instant::now() + ping_window;
                let (connect, _) = encode(0, None, &json!({ "token": token }));
                if ws.send(Message::text(connect)).is_err() {
                    return Ended::Down("transport error".into(), flooded, up);
                }
            }
            Some(b'2') => {
                ping_deadline = Instant::now() + ping_window;
                let _ = ws.send(Message::text("3"));
            }
            Some(b'1') => return Ended::Down("transport close".into(), flooded, up),
            Some(b'4') => {
                let Some(p) = decode(&text[1..]) else { continue };
                match p.kind {
                    0 => {
                        up = true;
                        let _ = ev.send(SioEvent::Connected);
                    }
                    4 => return Ended::Refused(p.data["message"].as_str().unwrap_or("error").to_string()),
                    1 => return Ended::Down("io server disconnect".into(), flooded, up),
                    5 | 6 if p.attachments > 0 => pending = Some((p, Vec::new())),
                    _ => {
                        if let Some(end) = handle(p, ev, &mut acks, &mut flooded) {
                            return end;
                        }
                    }
                }
            }
            _ => {}
        }
    }
}

fn handle(
    p: Packet,
    ev: &Sender<SioEvent>,
    acks: &mut HashMap<u64, Sender<Vec<Value>>>,
    flooded: &mut bool,
) -> Option<Ended> {
    let args = match p.data {
        Value::Array(a) => a,
        _ => Vec::new(),
    };
    match p.kind {
        2 | 5 => {
            let mut it = args.into_iter();
            let name = it.next().and_then(|v| v.as_str().map(str::to_string)).unwrap_or_default();
            let rest: Vec<Value> = it.collect();
            if name == "flood" {
                *flooded = true;
            }
            if name == "session:revoked" {
                let reason = rest.first().and_then(|v| v["reason"].as_str()).unwrap_or("revoked").to_string();
                let _ = ev.send(SioEvent::Event(name, rest));
                return Some(Ended::Revoked(reason));
            }
            let _ = ev.send(SioEvent::Event(name, rest));
        }
        3 | 6 => {
            if let Some(tx) = p.id.and_then(|id| acks.remove(&id)) {
                let _ = tx.send(args);
            }
        }
        _ => {}
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn packets_round_trip() {
        let (s, b) = encode(2, Some(7), &json!(["typing", { "dmId": "d1" }]));
        assert_eq!(s, r#"427["typing",{"dmId":"d1"}]"#);
        assert!(b.is_empty());
        let p = decode(&s[1..]).unwrap();
        assert_eq!((p.kind, p.id, p.attachments), (2, Some(7), 0));
        assert_eq!(p.data[0], "typing");
        let (s, b) = encode(2, None, &json!(["blob", { "$bytes": "AQID" }]));
        assert_eq!(s, r#"451-["blob",{"_placeholder":true,"num":0}]"#);
        assert_eq!(b, vec![vec![1, 2, 3]]);
        let p = decode(&s[1..]).unwrap();
        assert_eq!((p.kind, p.attachments), (5, 1));
        assert_eq!(put_binaries(p.data, &b)[1]["$bytes"], "AQID");
        assert_eq!(decode(r#"4{"message":"unauthorized"}"#).unwrap().data["message"], "unauthorized");
        assert_eq!(decode("1").unwrap().data, Value::Null);
        assert_eq!(decode(r#"3/admin,12["ok"]"#).unwrap().id, Some(12));
    }

    #[test]
    fn rules_follow_conn_js() {
        assert_eq!(rules::on_revoked("logged_out"), Next::SignOut("logged_out".into()));
        assert_eq!(rules::on_revoked("token_rotated"), Next::AwaitToken);
        assert_eq!(rules::on_connect_error("unauthorized"), Next::AwaitToken);
        assert_eq!(rules::on_connect_error("too_many_connections"), Next::Reconnect(Duration::from_secs(10)));
        assert_eq!(
            rules::on_disconnect("io server disconnect", false, 0, 0.5),
            Next::Reconnect(Duration::from_secs(2))
        );
        assert_eq!(
            rules::on_disconnect("io server disconnect", true, 0, 0.5),
            Next::Reconnect(Duration::from_secs(10))
        );
        assert_eq!(rules::backoff(0, 0.5), Duration::from_secs(1));
        assert_eq!(rules::backoff(10, 0.5), Duration::from_secs(5));
        assert!(rules::backoff(1, 0.0) >= Duration::from_secs(1) && rules::backoff(1, 1.0) <= Duration::from_secs(3));
    }

    /// A fake server: emits made before the namespace is connected (and while the connection is down) wait, and
    /// are sent after the server's CONNECT ack, in order; nothing is lost.
    #[test]
    fn emits_wait_for_the_connect_ack_and_survive_a_drop() {
        use std::net::TcpListener;
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://{}", listener.local_addr().unwrap());
        let (seen_tx, seen_rx) = channel::<String>();
        let server = std::thread::spawn(move || {
            for round in 0..2 {
                let (stream, _) = listener.accept().unwrap();
                let mut ws = tungstenite::accept(stream).unwrap();
                ws.send(Message::text(r#"0{"sid":"x","pingInterval":25000,"pingTimeout":20000}"#)).unwrap();
                // The client's CONNECT; then hold the ack back a moment: no event may come before it.
                let connect = ws.read().unwrap().to_string();
                assert!(connect.starts_with("40"), "{connect}");
                stream_timeout(&ws);
                match ws.read() {
                    Err(tungstenite::Error::Io(e))
                        if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
                    other => panic!("sent before the CONNECT ack: {other:?}"),
                }
                ws.send(Message::text(r#"40{"sid":"y"}"#)).unwrap();
                let mut got = 0;
                while got < 2 {
                    match ws.read() {
                        Ok(Message::Text(t)) if t.starts_with("42") => {
                            seen_tx.send(format!("{round}:{t}")).unwrap();
                            got += 1;
                        }
                        Ok(_) => {}
                        Err(tungstenite::Error::Io(e))
                            if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
                        Err(e) => panic!("{e}"),
                    }
                }
                if round == 0 {
                    // Drop the connection (transport close): the client comes back after its backoff.
                    drop(ws);
                }
            }
        });
        fn stream_timeout(ws: &WebSocket<TcpStream>) {
            ws.get_ref().set_read_timeout(Some(Duration::from_millis(300))).unwrap();
        }
        let sock = Socket::connect(Options {
            base,
            token: Arc::new(Mutex::new("t".into())),
            headers: vec![],
            reconnect: true,
        });
        sock.emit("a", vec![json!(1)]);
        sock.emit("b", vec![json!(2)]);
        let first: Vec<String> = (0..2).map(|_| seen_rx.recv_timeout(Duration::from_secs(10)).unwrap()).collect();
        assert_eq!(first, vec![r#"0:42["a",1]"#, r#"0:42["b",2]"#]);
        // Down now: these wait for the next connection.
        std::thread::sleep(Duration::from_millis(200));
        sock.emit("c", vec![json!(3)]);
        sock.emit("d", vec![json!(4)]);
        let second: Vec<String> = (0..2).map(|_| seen_rx.recv_timeout(Duration::from_secs(20)).unwrap()).collect();
        assert_eq!(second, vec![r#"1:42["c",3]"#, r#"1:42["d",4]"#]);
        sock.close();
        server.join().unwrap();
    }

    #[test]
    fn the_held_emits_are_capped_oldest_first() {
        let mut held = VecDeque::new();
        for i in 0..MAX_HELD + 5 {
            hold(&mut held, (format!("e{i}"), vec![], None));
        }
        assert_eq!(held.len(), MAX_HELD);
        assert_eq!(held.front().unwrap().0, "e5");
    }
}
