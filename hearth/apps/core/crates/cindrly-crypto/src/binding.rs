//! Where a message belongs, bound into its encrypted payload (hearth/public/js/binding.js, "crypto-7"). Not
//! cryptography itself: the payload is already authenticated (c2 is signed, a DM opened with a trusted key); these
//! fields let a reader notice a server that replays a message, moves it under another reply or thread, re-dates it or
//! serves the words from before an edit.
//!
//! Every new message carries, beside t, f, p, x and l:
//! - `u`  16 random bytes in base64url (22 characters), the same through every edit;
//! - `r`  the server id of the message it replies to, or null; `th` the thread's first message, or null;
//! - `ts` when it was sent (ms), `v` its edit count (0..=1,000,000), `sch: 1` for a scheduled message.
//!
//! Nothing here fails on odd input: malformed fields come out as values that fail the checks.

use serde_json::{json, Map, Value};
use std::collections::{HashMap, HashSet};

/// Clocks and slow connections: a message's time may be this far off either way (ms).
pub const SKEW: f64 = 10.0 * 60.0 * 1000.0;
/// How late a scheduled message may go out without a flag (ms).
pub const SCHEDULED_LATE: f64 = 24.0 * 3600.0 * 1000.0;
pub const MAX_V: i64 = 1_000_000;
/// The highest photo index a comment can name.
pub const PHOTO_MAX: i64 = 99;
const MAX_SAFE: f64 = 9_007_199_254_740_991.0;

/// `^[A-Za-z0-9_-]{22}$`
pub fn is_uid(s: &str) -> bool {
    s.len() == 22 && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

/// A server id as binding.js takes one (`^[A-Za-z0-9_-]{1,64}$`), or None.
pub fn id_or(s: Option<&str>) -> Option<&str> {
    s.filter(|s| {
        !s.is_empty() && s.len() <= 64 && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
    })
}

fn id_value(v: &Value) -> Option<String> {
    id_or(v.as_str()).map(str::to_owned)
}

/// JavaScript's Number.isSafeInteger for a JSON value.
fn safe_integer(v: &Value) -> Option<i64> {
    let f = v.as_f64()?;
    (f.is_finite() && f.trunc() == f && f.abs() <= MAX_SAFE).then_some(f as i64)
}

/// What a message says about itself.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Binding {
    pub u: String,
    pub r: Option<String>,
    pub th: Option<String>,
    /// When it was sent (ms); 0 when the payload gave no usable time (then it fails the time check).
    pub ts: i64,
    pub v: i64,
    pub sch: bool,
}

impl Binding {
    /// The fields as they go into the payload, in binding.js's order (u, r, th, ts, v, sch).
    pub fn to_json(&self) -> Map<String, Value> {
        let mut m = Map::new();
        m.insert("u".into(), json!(self.u));
        m.insert("r".into(), json!(self.r));
        m.insert("th".into(), json!(self.th));
        m.insert("ts".into(), json!(self.ts));
        m.insert("v".into(), json!(self.v));
        if self.sch {
            m.insert("sch".into(), json!(1));
        }
        m
    }
}

/// binding.js newUid(): 16 random bytes as base64url without padding.
pub fn new_uid() -> String {
    use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
    URL_SAFE_NO_PAD.encode(crate::group::random::<16>())
}

/// JavaScript's Math.round(Number(at) || 0).
fn js_round(at: f64) -> i64 {
    if !at.is_finite() || at == 0.0 {
        return if at.is_nan() || at == 0.0 {
            0
        } else if at > 0.0 {
            i64::MAX
        } else {
            i64::MIN
        };
    }
    (at + 0.5).floor() as i64
}

/// binding.js bindNew(): a new message (sent now, scheduled or forwarded: always a new u). `at` is when it's sent
/// (ms, the server's clock as the app knows it), or for a scheduled message when it's due.
pub fn bind_new(reply_to: Option<&str>, thread_id: Option<&str>, at: f64, scheduled: bool) -> Binding {
    Binding {
        u: new_uid(),
        r: id_or(reply_to).map(str::to_owned),
        th: id_or(thread_id).map(str::to_owned),
        ts: js_round(at),
        v: 0,
        sch: scheduled,
    }
}

/// binding.js bindEdit(): the same message, place and time, one version later.
pub fn bind_edit(b: &Binding) -> Binding {
    Binding { v: MAX_V.min(b.v + 1), ..b.clone() }
}

/// binding.js bindScheduled(): a scheduled message re-encrypted just before it goes. `own` is the binding in the
/// sender's own copy (as stored, so possibly odd); a copy without a well-formed u gets none (None).
pub fn bind_scheduled(own: &Value, at: f64) -> Option<Binding> {
    let u = own.get("u").and_then(Value::as_str).filter(|u| is_uid(u))?;
    Some(Binding {
        u: u.to_owned(),
        r: own.get("r").and_then(id_value),
        th: own.get("th").and_then(id_value),
        ts: js_round(at),
        v: 0,
        sch: true,
    })
}

/// binding.js bindingOf(): what a decrypted payload says about where it belongs, or None when it carries no
/// well-formed u (a message from before this: nothing is checked).
pub fn binding_of(payload: &Value) -> Option<Binding> {
    let p = payload.as_object()?;
    let u = p.get("u")?.as_str().filter(|u| is_uid(u))?;
    let ts = p.get("ts").and_then(safe_integer).filter(|t| *t > 0).unwrap_or(0);
    let v = p.get("v").and_then(safe_integer).filter(|v| (0..=MAX_V).contains(v)).unwrap_or(0);
    Some(Binding {
        u: u.to_owned(),
        r: p.get("r").and_then(id_value),
        th: p.get("th").and_then(id_value),
        ts,
        v,
        sch: p.get("sch").and_then(Value::as_f64) == Some(1.0),
    })
}

/// attachments.js isUploadUrl(): `^/uploads/[a-z0-9]+(\.[a-z0-9]{1,8})?$`, case-insensitive.
pub fn is_upload_url(u: &str) -> bool {
    let Some(rest) = u.strip_prefix("/uploads/") else { return false };
    let ok = |s: &str| s.bytes().all(|b| b.is_ascii_alphanumeric());
    match rest.split_once('.') {
        None => !rest.is_empty() && ok(rest),
        Some((name, ext)) => !name.is_empty() && ok(name) && (1..=8).contains(&ext.len()) && ok(ext),
    }
}

/// Which photo of the replied-to message a comment is about (binding.js photoOf).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Photo {
    pub i: i64,
    pub u: String,
}

pub fn photo_of(payload: &Value) -> Option<Photo> {
    let ph = payload.as_object()?.get("ph")?.as_object()?;
    let i = ph.get("i").and_then(safe_integer).filter(|i| (0..=PHOTO_MAX).contains(i))?;
    // Number.isInteger: a safe integer here, since 0..=99.
    let u = ph.get("u")?.as_str().filter(|u| is_upload_url(u))?;
    Some(Photo { i, u: u.to_owned() })
}

/// What the server says about a message.
#[derive(Debug, Clone, Copy)]
pub struct ServerSays<'a> {
    pub reply_to: Option<&'a str>,
    pub thread_id: Option<&'a str>,
    /// JavaScript's Number(m.createdAt): NaN when missing or not a number.
    pub created_at: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Issue {
    Reply,
    Thread,
    Time,
    Repeated,
    Older,
}

impl Issue {
    pub fn as_str(self) -> &'static str {
        match self {
            Issue::Reply => "reply",
            Issue::Thread => "thread",
            Issue::Time => "time",
            Issue::Repeated => "repeated",
            Issue::Older => "older",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Note {
    /// It replied to a message that is gone: the server rightly leaves the reply out.
    ReplyGone,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Checked {
    pub issues: Vec<Issue>,
    pub notes: Vec<Note>,
}

/// binding.js checkBinding(): the server's word against the message's. `present(id)`: whether the message it replied
/// to is still there; `copies`: under how many ids this message (author and u) was seen; `top`: the highest edit
/// count seen for it (-1 for none).
pub fn check_binding(m: &ServerSays, b: &Binding, present: impl Fn(&str) -> bool, copies: usize, top: i64) -> Checked {
    let mut out = Checked::default();
    let reply_to = id_or(m.reply_to);
    if b.r.as_deref() != reply_to {
        match &b.r {
            Some(r) if reply_to.is_none() && !present(r) => out.notes.push(Note::ReplyGone),
            _ => out.issues.push(Issue::Reply),
        }
    }
    if b.th.as_deref() != id_or(m.thread_id) {
        out.issues.push(Issue::Thread);
    }
    let off = m.created_at - b.ts as f64;
    let late = if b.sch { SCHEDULED_LATE } else { 0.0 };
    if b.ts == 0 || !off.is_finite() || off < -SKEW || off > SKEW + late {
        out.issues.push(Issue::Time);
    }
    if copies > 1 {
        out.issues.push(Issue::Repeated);
    }
    if top > b.v {
        out.issues.push(Issue::Older);
    }
    out
}

/// binding.js trustedBinding(): only a channel message that verified as its author's, or a DM opened with the key
/// this device pins for them now (`key_note` None) or pinned back then ("pinned"), is checked and remembered.
pub fn is_trusted(dm: bool, verified: bool, key_note: Option<&str>) -> bool {
    if dm {
        matches!(key_note, None | Some("pinned"))
    } else {
        verified
    }
}

/// binding.js createVersions(): the highest edit count seen of each message (author and u), kept across restarts
/// (the app stores `entries()` and gives them back to `from_entries`), at most `max`. When full, the author with the
/// most entries loses their oldest.
#[derive(Debug, Clone)]
pub struct Versions {
    max: usize,
    /// Oldest first (insertion order, as the JS Map).
    entries: Vec<(String, i64)>,
}

impl Versions {
    pub fn new(max: usize) -> Self {
        Self { max, entries: vec![] }
    }
    /// From what was stored (as binding.js reads it: entries that are not [string, safe integer] are skipped).
    pub fn from_entries(max: usize, stored: &Value) -> Self {
        let mut v = Self::new(max);
        for e in stored.as_array().map(Vec::as_slice).unwrap_or_default() {
            let (Some(k), Some(n)) = (e.get(0).and_then(Value::as_str), e.get(1).and_then(safe_integer)) else {
                continue;
            };
            if !e.is_array() {
                continue;
            }
            match v.entries.iter_mut().find(|(x, _)| x == k) {
                Some(slot) => slot.1 = n, // a JS Map keeps the first position and takes the last value
                None => v.entries.push((k.to_owned(), n)),
            }
        }
        v
    }
    pub fn entries(&self) -> Value {
        Value::Array(self.entries.iter().map(|(k, n)| json!([k, n])).collect())
    }
    fn key(author_id: &str, u: &str) -> String {
        format!("{author_id}|{u}")
    }
    /// The highest version seen so far (-1: none above the original).
    pub fn top(&self, author_id: &str, u: &str) -> i64 {
        let k = Self::key(author_id, u);
        self.entries.iter().find(|(x, _)| *x == k).map_or(-1, |e| e.1)
    }
    /// Records a version just seen. Returns whether anything changed (then the app stores `entries()` again).
    pub fn see(&mut self, author_id: &str, u: &str, v: i64) -> bool {
        if v <= 0 {
            return false;
        }
        let k = Self::key(author_id, u);
        if let Some(pos) = self.entries.iter().position(|(x, _)| *x == k) {
            if self.entries[pos].1 >= v {
                return false;
            }
            self.entries.remove(pos);
        }
        self.entries.push((k, v));
        while self.entries.len() > self.max {
            let i = self.evictable();
            self.entries.remove(i);
        }
        true
    }
    fn evictable(&self) -> usize {
        let author = |k: &str| k[..k.rfind('|').unwrap_or(0)].to_owned();
        let mut count: HashMap<String, usize> = HashMap::new();
        let mut most = 0;
        for (k, _) in &self.entries {
            let n = count.entry(author(k)).or_default();
            *n += 1;
            most = most.max(*n);
        }
        self.entries.iter().position(|(k, _)| count[&author(k)] == most).unwrap_or(0)
    }
}

/// binding.js createCopies(): the server ids each message (author and u) showed up under in each conversation.
#[derive(Debug, Clone, Default)]
pub struct Copies {
    /// Insertion order kept, as the JS Map and Sets (drop returns ids in that order).
    seen: Vec<(String, Vec<String>)>,
}

impl Copies {
    fn key(conv: &str, author_id: &str, u: &str) -> String {
        format!("{conv}|{author_id}|{u}")
    }
    /// Notes it; returns every id it has had (this one included).
    pub fn add(&mut self, conv: &str, author_id: &str, u: &str, id: &str) -> Vec<String> {
        let k = Self::key(conv, author_id, u);
        let pos = match self.seen.iter().position(|(x, _)| *x == k) {
            Some(p) => p,
            None => {
                self.seen.push((k, vec![]));
                self.seen.len() - 1
            }
        };
        let ids = &mut self.seen[pos].1;
        if !ids.iter().any(|x| x == id) {
            ids.push(id.to_owned());
        }
        ids.clone()
    }
    pub fn count(&self, conv: &str, author_id: &str, u: &str) -> usize {
        let k = Self::key(conv, author_id, u);
        self.seen.iter().find(|(x, _)| *x == k).map_or(0, |e| e.1.len())
    }
    /// Messages deleted in that conversation: they no longer count. Returns the ids of the copies left behind.
    pub fn drop_ids(&mut self, conv: &str, gone: &[&str]) -> Vec<String> {
        let gone: HashSet<&str> = gone.iter().copied().collect();
        let prefix = format!("{conv}|");
        let mut out = vec![];
        self.seen.retain_mut(|(k, ids)| {
            if !k.starts_with(&prefix) {
                return true;
            }
            let before = ids.len();
            ids.retain(|id| !gone.contains(id.as_str()));
            if ids.is_empty() {
                return false;
            }
            if ids.len() != before {
                out.extend(ids.iter().cloned());
            }
            true
        });
        out
    }
    pub fn clear(&mut self) {
        self.seen.clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::vectors;

    /// JavaScript's Number(x) for what the vectors hold.
    fn js_number(v: &Value) -> f64 {
        match v {
            Value::Number(n) => n.as_f64().unwrap(),
            Value::Null => 0.0,
            Value::Bool(b) => *b as u8 as f64,
            Value::String(s) if s.trim().is_empty() => 0.0,
            Value::String(s) => s.trim().parse().unwrap_or(f64::NAN),
            _ => f64::NAN,
        }
    }

    fn binding_json(b: &Option<Binding>) -> Value {
        b.as_ref().map_or(Value::Null, |b| Value::Object(b.to_json()))
    }

    #[test]
    fn binding_of_matches_binding_js() {
        let v = vectors("binding.json");
        for c in v["bindingOf"].as_array().unwrap() {
            assert_eq!(binding_json(&binding_of(&c["payload"])), c["out"], "{}", c["payload"]);
        }
        for c in v["photoOf"].as_array().unwrap() {
            let got = photo_of(&c["payload"]).map_or(Value::Null, |p| json!({ "i": p.i, "u": p.u }));
            assert_eq!(got, c["out"], "{}", c["payload"]);
        }
    }

    #[test]
    fn check_binding_matches_binding_js() {
        let v = vectors("binding.json");
        for c in v["checkBinding"].as_array().unwrap() {
            let m = &c["m"];
            let b = binding_of(&c["payload"]).unwrap();
            let present: Vec<&str> = c["present"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
            let got = check_binding(
                &ServerSays {
                    reply_to: m["replyTo"].as_str(),
                    thread_id: m["threadId"].as_str(),
                    created_at: if m.get("createdAt").is_none() { f64::NAN } else { js_number(&m["createdAt"]) },
                },
                &b,
                |id| present.contains(&id),
                c["copies"].as_u64().unwrap() as usize,
                c["top"].as_i64().unwrap(),
            );
            let issues: Vec<&str> = got.issues.iter().map(|i| i.as_str()).collect();
            let notes: Vec<&str> = got.notes.iter().map(|_| "replyGone").collect();
            assert_eq!(json!({ "issues": issues, "notes": notes }), c["out"], "{}", c["name"]);
        }
    }

    #[test]
    fn bind_new_edit_scheduled_match_binding_js() {
        let v = vectors("binding.json");
        for c in v["bindNew"].as_array().unwrap() {
            let a = &c["args"];
            let b =
                bind_new(a["replyTo"].as_str(), a["threadId"].as_str(), js_number(&a["at"]), a["scheduled"] == true);
            assert!(is_uid(&b.u));
            let mut got = b.to_json();
            got.insert("u".into(), json!("x"));
            assert_eq!(Value::Object(got), c["out"], "{a}");
        }
        for c in v["bindEdit"].as_array().unwrap() {
            let b = binding_of(&c["in"]).unwrap();
            assert_eq!(Value::Object(bind_edit(&b).to_json()), c["out"]);
        }
        for c in v["bindScheduled"].as_array().unwrap() {
            let got = binding_json(&bind_scheduled(&c["own"], js_number(&c["at"])));
            let want = if c["out"] == json!({}) { Value::Null } else { c["out"].clone() };
            assert_eq!(got, want, "{}", c["own"]);
        }
    }

    #[test]
    fn versions_and_copies_match_binding_js() {
        let v = vectors("binding.json");
        for run in v["versions"].as_array().unwrap() {
            let mut vs = Versions::from_entries(run["max"].as_u64().unwrap() as usize, &run["stored"]);
            for step in run["steps"].as_array().unwrap() {
                let (a, u) = (step["author"].as_str().unwrap(), step["u"].as_str().unwrap());
                if step["op"] == "see" {
                    vs.see(a, u, step["v"].as_i64().unwrap());
                }
                assert_eq!(vs.top(a, u), step["top"].as_i64().unwrap(), "{step}");
                if !step["entries"].is_null() {
                    assert_eq!(vs.entries(), step["entries"], "{step}");
                }
            }
        }
        let mut cp = Copies::default();
        for step in v["copies"].as_array().unwrap() {
            let got = match step["op"].as_str().unwrap() {
                "add" => json!(cp.add(
                    step["conv"].as_str().unwrap(),
                    step["author"].as_str().unwrap(),
                    step["u"].as_str().unwrap(),
                    step["id"].as_str().unwrap()
                )),
                "count" => json!(cp.count(
                    step["conv"].as_str().unwrap(),
                    step["author"].as_str().unwrap(),
                    step["u"].as_str().unwrap()
                )),
                _ => {
                    let gone: Vec<&str> =
                        step["gone"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
                    json!(cp.drop_ids(step["conv"].as_str().unwrap(), &gone))
                }
            };
            assert_eq!(got, step["out"], "{step}");
        }
    }

    #[test]
    fn trusted_bindings() {
        assert!(is_trusted(true, false, None));
        assert!(is_trusted(true, false, Some("pinned")));
        assert!(!is_trusted(true, true, Some("new")));
        assert!(!is_trusted(true, true, Some("listed")));
        assert!(is_trusted(false, true, Some("pinned")));
        assert!(!is_trusted(false, false, None));
    }
}
