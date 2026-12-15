//! cindrly-bot: a test client for the end-to-end protocol tests (docs/NATIVE-APPS-PLAN.md section 4, milestone M3).
//!
//!   cindrly-bot --server http://127.0.0.1:PORT [--forwarded-for 198.18.1.1]
//!
//! Reads one JSON command per line on stdin and answers each with one JSON line on stdout:
//!   {"id": 1, "cmd": "register", "username": "bot1", "password": "..."}  ->  {"id": 1, "ok": true, "userId": "..."}
//!   on failure                                                          ->  {"id": 1, "ok": false, "code": "...", "error": "..."}
//! The same command set as the Dart headless client (tools/headless), so one driver (tools/interop) runs both:
//!   register, register_legacy {twoFactor?}, login {totp?}, logout, enable_2fa {password}, step_up {totp?, password},
//!   connect, join {code},
//!   wait_key {serverId}, channel_send {channelId, text}, wait_channel {channelId, text?}, dm_open {userId},
//!   dm_send {dmId, text}, wait_dm {dmId, text?}, emit_ack, flood, wait_connects, wait_signed_out,
//!   revoke_from_elsewhere {username, password, totp?}, summary, quit. Waits take timeoutMs (default 30000).
//! It is a test tool: plain HTTP to a local server, X-Forwarded-For only to give each test account its own network.

mod client;
mod rest;
mod sio;
mod totp;

use client::{Client, Failure};
use serde_json::{json, Value};
use std::io::{BufRead, Write};
use std::time::Duration;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let arg = |name: &str| args.iter().position(|a| a == name).and_then(|i| args.get(i + 1)).cloned();
    let Some(server) = arg("--server") else {
        eprintln!("usage: cindrly-bot --server http://127.0.0.1:PORT [--forwarded-for IP]");
        std::process::exit(2);
    };
    let mut c = Client::new(&server);
    if let Some(ip) = arg("--forwarded-for") {
        c.rest.headers.push(("X-Forwarded-For".into(), ip));
    }
    let stdin = std::io::stdin();
    let mut out = std::io::stdout();
    for line in stdin.lock().lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let cmd: Value = match serde_json::from_str(&line) {
            Ok(v) => v,
            Err(e) => {
                let _ = writeln!(out, "{}", json!({ "ok": false, "code": "bad_json", "error": e.to_string() }));
                continue;
            }
        };
        let id = cmd["id"].clone();
        if cmd["cmd"] == "quit" {
            let _ = writeln!(out, "{}", json!({ "id": id, "ok": true }));
            break;
        }
        let reply = match run(&mut c, &cmd) {
            Ok(Value::Object(mut m)) => {
                m.insert("id".into(), id);
                m.insert("ok".into(), Value::Bool(true));
                Value::Object(m)
            }
            Ok(v) => json!({ "id": id, "ok": true, "result": v }),
            Err(f) => json!({ "id": id, "ok": false, "code": f.code, "status": f.status, "error": f.message,
                "retryAfter": f.retry_after, "codeUsed": f.code_used }),
        };
        let _ = writeln!(out, "{reply}");
        let _ = out.flush();
    }
}

fn run(c: &mut Client, cmd: &Value) -> Result<Value, Failure> {
    let s = |k: &str| cmd[k].as_str().unwrap_or_default().to_string();
    let opt = |k: &str| cmd[k].as_str().map(str::to_string);
    let timeout = Duration::from_millis(cmd["timeoutMs"].as_u64().unwrap_or(30_000));
    match cmd["cmd"].as_str().unwrap_or_default() {
        "register" => c.register(&s("username"), &s("password")),
        "register_legacy" => {
            c.register_legacy(&s("username"), &s("password"), cmd["twoFactor"].as_bool().unwrap_or(false))
        }
        "login" => c.login(&s("username"), &s("password"), opt("totp").as_deref()),
        "logout" => c.logout(),
        "enable_2fa" => c.enable_2fa(&s("password")),
        "step_up" => c.step_up(opt("totp").as_deref(), &s("password")),
        "connect" => c.connect(timeout),
        "join" => c.join(&s("code")),
        "wait_key" => c.wait_key(&s("serverId"), timeout),
        "channel_send" => c.channel_send(&s("channelId"), &s("text")),
        "wait_channel" => c.wait_channel(&s("channelId"), opt("text").as_deref(), timeout),
        "dm_open" => c.dm_open(&s("userId")),
        "dm_send" => c.dm_send(&s("dmId"), &s("text")),
        "wait_dm" => c.wait_dm(&s("dmId"), opt("text").as_deref(), timeout),
        "emit_ack" => c.emit_ack(&s("event"), cmd["data"].clone(), timeout),
        "flood" => c.flood(cmd["count"].as_u64().unwrap_or(400) as u32),
        "wait_connects" => c.wait_connects(cmd["count"].as_u64().unwrap_or(1) as u32, timeout),
        "wait_signed_out" => c.wait_signed_out(timeout),
        "revoke_from_elsewhere" => c.revoke_from_elsewhere(&s("username"), &s("password"), opt("totp").as_deref()),
        "summary" => Ok(c.summary()),
        other => client::fail("unknown_command", format!("unknown command {other}")),
    }
}
