//! What a reader keeps of a decrypted payload (secure.js decryptChannel / decryptDm: `t f p x l b ph`), and the
//! payload a new message or an edit carries (app.js sendOnce + binding.js bindNew, app.js editBox + bindEdit).
use cindrly_crypto::binding::{self, ServerSays};
use cindrly_crypto::files::clean_files;
use cindrly_crypto::jscompat::{self, slice_utf16, to_js_string, truthy};
use serde_json::{json, Map, Value};

/// disappear.js MAX_SECS and TIMERS.
pub const MAX_SECS: i64 = 28 * 86400;
pub const DEFAULT_TIMERS: [i64; 4] = [3600, 86400, 604800, 2419200];

/// disappear.js setChoices then cleanX: a whole number of seconds the server offers, or None.
pub fn clean_x(v: Option<&Value>, offered: &[i64]) -> Option<i64> {
    let ok: Vec<i64> = offered.iter().copied().filter(|v| (1..=MAX_SECS).contains(v)).collect();
    let set: &[i64] = if ok.is_empty() { &DEFAULT_TIMERS } else { &ok };
    let x = v?.as_f64()?;
    (x.fract() == 0.0 && x >= 1.0 && x <= MAX_SECS as f64 && set.contains(&(x as i64))).then_some(x as i64)
}

/// disappear.js deadline: the earlier of the server's expiresAt and createdAt + x (ms), or None for never.
pub fn deadline(expires_at: Option<f64>, created_at: f64, x: Option<i64>) -> Option<f64> {
    let server = expires_at.filter(|e| *e > 0.0);
    let own = x.filter(|_| created_at.is_finite()).map(|x| created_at + x as f64 * 1000.0);
    match (server, own) {
        (Some(a), Some(b)) => Some(a.min(b)),
        (a, b) => a.or(b),
    }
}

/// secure.js cleanPoll.
pub fn clean_poll(p: Option<&Value>) -> Option<Value> {
    let Some(Value::Object(p)) = p else { return None };
    let Some(Value::Array(o)) = p.get("o") else { return None };
    let text =
        |v: Option<&Value>, max| slice_utf16(&v.filter(|v| truthy(v)).map(to_js_string).unwrap_or_default(), max);
    let o: Vec<Value> =
        o.iter().map(|x| text(Some(x), 100)).filter(|s| !s.is_empty()).take(10).map(Value::String).collect();
    if o.len() < 2 {
        return None;
    }
    Some(json!({ "q": text(p.get("q"), 300), "o": o, "m": p.get("m").is_some_and(truthy) }))
}

/// What the reader knows about the message beside its payload.
pub struct Ctx<'a> {
    pub reply_to: Option<&'a str>,
    pub thread_id: Option<&'a str>,
    pub created_at_ms: f64,
    pub offered_timers: &'a [i64],
    pub trusted: bool,
    /// This server (links to it never get a preview); empty when unknown.
    pub origin: &'a str,
}

pub struct Cleaned {
    pub value: Value,
    pub newer_version: bool,
    pub binding_mismatch: bool,
}

/// The payload as secure.js keeps it. Err for a payload JavaScript could not read at all (null).
pub fn clean_payload(payload: &Value, ctx: &Ctx) -> Result<Cleaned, String> {
    if payload.is_null() {
        return Err("empty payload".into());
    }
    let get = |k: &str| payload.as_object().and_then(|o| o.get(k));
    let t = get("t").filter(|v| truthy(v)).map(to_js_string).unwrap_or_default();
    let mut out = Map::new();
    out.insert("t".into(), Value::String(t.clone()));
    out.insert("f".into(), Value::Array(clean_files(get("f").unwrap_or(&Value::Null))));
    if let Some(p) = clean_poll(get("p")) {
        out.insert("p".into(), p);
    }
    if let Some(x) = clean_x(get("x"), ctx.offered_timers) {
        out.insert("x".into(), json!(x));
    }
    if let Some(l) = get("l").and_then(|l| crate::link::clean_links(l, &t, ctx.origin)) {
        out.insert("l".into(), l);
    }
    let b = binding::binding_of(payload);
    if let Some(b) = &b {
        out.insert("b".into(), Value::Object(b.to_json()));
    }
    if let Some(ph) = binding::photo_of(payload) {
        out.insert("ph".into(), json!({ "i": ph.i, "u": ph.u }));
    }
    let binding_mismatch = ctx.trusted
        && b.as_ref().is_some_and(|b| {
            let m = ServerSays { reply_to: ctx.reply_to, thread_id: ctx.thread_id, created_at: ctx.created_at_ms };
            !binding::check_binding(&m, b, |_| false, 1, -1).issues.is_empty()
        });
    // No payload field declares a format version yet (the web client has none); `newer_version` is where one is
    // checked once it exists.
    Ok(Cleaned { value: Value::Object(out), newer_version: false, binding_mismatch })
}

/// What the composer hands over.
pub struct Input<'a> {
    pub text: &'a str,
    pub files: Option<Value>,
    pub reply_to: Option<&'a str>,
    pub thread_id: Option<&'a str>,
    pub expires_in: Option<i64>,
    pub links: Option<Value>,
    /// The message being edited, as clean_payload kept it (or as it was sent).
    pub edit_of: Option<Value>,
    pub now_ms: f64,
}

/// A payload as JSON: a new message (app.js sendOnce: `{t, f, x, l, ...bindNew}`) or an edit (app.js editBox: the
/// files, poll, timer, previews still linked and photo stay; `...bindEdit(b)` when the original had one).
pub fn build_payload(i: &Input) -> Result<Value, String> {
    let mut m = Map::new();
    m.insert("t".into(), json!(i.text));
    if let Some(orig) = &i.edit_of {
        let o = orig.as_object().ok_or("the message to edit is not an object")?;
        m.insert("f".into(), Value::Array(clean_files(o.get("f").unwrap_or(&Value::Null))));
        for k in ["p", "x"] {
            if let Some(v) = o.get(k).filter(|v| truthy(v)) {
                m.insert(k.into(), v.clone());
            }
        }
        let still = crate::markdown::linked_urls(i.text, true);
        if let Some(Value::Array(l)) = o.get("l") {
            let kept: Vec<Value> = l
                .iter()
                .filter(|x| x.get("url").and_then(Value::as_str).is_some_and(|u| still.iter().any(|s| s == u)))
                .cloned()
                .collect();
            if !kept.is_empty() {
                m.insert("l".into(), Value::Array(kept));
            }
        }
        if let Some(ph) = o.get("ph").filter(|v| truthy(v)) {
            m.insert("ph".into(), ph.clone());
        }
        // The binding: a cleaned payload keeps it under `b`, a sent one at the top.
        let b = o.get("b").and_then(binding::binding_of).or_else(|| binding::binding_of(orig));
        if let Some(b) = b {
            m.extend(binding::bind_edit(&b).to_json());
        }
        return Ok(Value::Object(m));
    }
    if let Some(f) = &i.files {
        let Value::Array(list) = f else { return Err("files must be a list".into()) };
        if !list.is_empty() {
            m.insert("f".into(), f.clone());
        }
    }
    if let Some(x) = i.expires_in.filter(|x| (1..=MAX_SECS).contains(x)) {
        m.insert("x".into(), json!(x));
    }
    if let Some(l) = &i.links {
        if !l.is_array() {
            return Err("links must be a list".into());
        }
        m.insert("l".into(), l.clone());
    }
    m.extend(binding::bind_new(i.reply_to, i.thread_id, i.now_ms, false).to_json());
    Ok(Value::Object(m))
}

/// JSON text as JavaScript's JSON.parse reads it.
pub fn parse(s: &str) -> Result<Value, String> {
    jscompat::json_parse(s).map_err(|e| format!("{e:?}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ctx() -> Ctx<'static> {
        Ctx { reply_to: None, thread_id: None, created_at_ms: 1.8e12, offered_timers: &[], trusted: true, origin: "" }
    }

    #[test]
    fn edit_keeps_binding() {
        let new = build_payload(&Input {
            text: "hi https://a.org/x",
            files: None,
            reply_to: Some("r1"),
            thread_id: None,
            expires_in: Some(3600),
            links: None,
            edit_of: None,
            now_ms: 1.8e12,
        })
        .unwrap();
        assert_eq!(new["r"], "r1");
        assert_eq!(new["v"], 0);
        assert_eq!(new["x"], 3600);
        let clean = clean_payload(&new, &Ctx { reply_to: Some("r1"), ..ctx() }).unwrap();
        assert!(!clean.binding_mismatch);
        let edited = build_payload(&Input {
            text: "changed",
            files: None,
            reply_to: None,
            thread_id: None,
            expires_in: None,
            links: None,
            edit_of: Some(clean.value),
            now_ms: 0.0,
        })
        .unwrap();
        assert_eq!(edited["u"], new["u"]);
        assert_eq!(edited["v"], 1);
        assert_eq!(edited["x"], 3600);
        assert_eq!(edited["r"], "r1");
    }

    #[test]
    fn moved_reply_is_flagged() {
        let p = build_payload(&Input {
            text: "x",
            files: None,
            reply_to: None,
            thread_id: None,
            expires_in: None,
            links: None,
            edit_of: None,
            now_ms: 1.8e12,
        })
        .unwrap();
        assert!(clean_payload(&p, &Ctx { reply_to: Some("other"), ..ctx() }).unwrap().binding_mismatch);
        assert!(
            !clean_payload(&p, &Ctx { reply_to: Some("other"), trusted: false, ..ctx() }).unwrap().binding_mismatch
        );
    }

    #[test]
    fn timers() {
        assert_eq!(clean_x(Some(&json!(3600)), &[]), Some(3600));
        assert_eq!(clean_x(Some(&json!(5)), &[]), None);
        assert_eq!(clean_x(Some(&json!(5)), &[5]), Some(5));
        assert_eq!(deadline(Some(5000.0), 1000.0, Some(1)), Some(2000.0));
        assert_eq!(deadline(None, 1000.0, None), None);
    }
}
