//! The server's records of people, as secure.js takes them in (secure.js cleanKeys, mergeUser, awaitingVerify).
//!
//! The app keeps each record as the JSON object the server sent (merged as the web client merges it), and the trust
//! rules read a [`UserRecord`] made from it. Keeping the JSON keeps JavaScript's "is this field there at all"
//! distinction, which several rules depend on (e2ee.js judgePin, secure.js mergeUser).

use cindrly_crypto::group::canonical_key;
use serde_json::{Map, Value};

/// A record as the server sent it (a JSON object).
pub type Json = Map<String, Value>;

/// A key field as the server's record of someone gives it: left out entirely, or given (None: null, not a string).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub enum KeyField {
    #[default]
    Absent,
    Given(Option<String>),
}

impl KeyField {
    /// The field as written (JavaScript `user.publicKey`): None when absent, null or not a string.
    pub fn raw(&self) -> Option<&str> {
        match self {
            KeyField::Given(Some(s)) => Some(s),
            _ => None,
        }
    }
    /// e2ee.js keyIn(): the key when it is spelled the one way a key is, else None.
    pub fn key(&self) -> Option<&str> {
        self.raw().filter(|k| canonical_key(k))
    }
    pub(crate) fn present(&self) -> bool {
        matches!(self, KeyField::Given(_))
    }
}

/// A key the server lists as someone's before a password reset (user.pastKeys).
#[derive(Debug, Clone, PartialEq)]
pub struct PastKey {
    pub public_key: Option<String>,
    pub sign_public_key: Option<String>,
    /// JavaScript's Number(retiredAt) (NaN when not a number).
    pub retired_at: f64,
}

/// What the server says about someone (the fields the trust rules read).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct UserRecord {
    pub id: String,
    pub public_key: KeyField,
    pub sign_public_key: KeyField,
    pub deleted: bool,
    /// The post-quantum key's fingerprint the server lists (user.pq), when it is a string.
    pub pq: Option<String>,
    pub past_keys: Vec<PastKey>,
    /// crypto-2: keys replaced by a reset without the recovery key, not verified yet (user.keysReset).
    pub keys_reset: bool,
}

/// JavaScript truthiness of a JSON value.
pub fn truthy(v: Option<&Value>) -> bool {
    match v {
        None | Some(Value::Null) => false,
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_f64().is_some_and(|f| f != 0.0 && !f.is_nan()),
        Some(Value::String(s)) => !s.is_empty(),
        Some(_) => true,
    }
}

/// JavaScript's Number(x) for a JSON value.
pub fn js_number(v: &Value) -> f64 {
    match v {
        Value::Number(n) => n.as_f64().unwrap_or(f64::NAN),
        Value::Null => 0.0,
        Value::String(s) if s.trim().is_empty() => 0.0,
        Value::String(s) => s.trim().parse().unwrap_or(f64::NAN),
        Value::Bool(b) => f64::from(u8::from(*b)),
        _ => f64::NAN,
    }
}

fn field(u: &Json, k: &str) -> KeyField {
    match u.get(k) {
        None => KeyField::Absent,
        Some(v) => KeyField::Given(v.as_str().map(str::to_owned)),
    }
}

impl UserRecord {
    /// The record the trust rules read, from the server's JSON object (not cleaned: see [`clean_keys`]).
    pub fn from_json(u: &Json) -> UserRecord {
        UserRecord {
            id: u.get("id").and_then(Value::as_str).unwrap_or_default().to_owned(),
            public_key: field(u, "publicKey"),
            sign_public_key: field(u, "signPublicKey"),
            deleted: truthy(u.get("deleted")),
            pq: u.get("pq").and_then(Value::as_str).map(str::to_owned),
            past_keys: u
                .get("pastKeys")
                .and_then(Value::as_array)
                .map(|a| {
                    a.iter()
                        .map(|k| PastKey {
                            public_key: k.get("publicKey").and_then(Value::as_str).map(str::to_owned),
                            sign_public_key: k.get("signPublicKey").and_then(Value::as_str).map(str::to_owned),
                            retired_at: k.get("retiredAt").map_or(f64::NAN, js_number),
                        })
                        .collect()
                })
                .unwrap_or_default(),
            keys_reset: truthy(u.get("keysReset")),
        }
    }

    /// secure.js cleanKeys(): a key not spelled the one way a key is counts as none listed (null). Every record goes
    /// through this as it comes in, before any rule here looks at it.
    pub fn clean_keys(mut self) -> Self {
        for f in [&mut self.public_key, &mut self.sign_public_key] {
            if let KeyField::Given(Some(k)) = f
                && !k.is_empty()
                && !canonical_key(k)
            {
                *f = KeyField::Given(None);
            }
        }
        self
    }
}

/// A-1, secure.js cleanKeys() on the JSON object: a key field that is truthy but not a canonical key becomes null.
pub fn clean_keys(x: &Json) -> Json {
    let mut out = x.clone();
    for f in ["publicKey", "signPublicKey"] {
        if truthy(x.get(f)) && !x.get(f).and_then(Value::as_str).is_some_and(canonical_key) {
            out.insert(f.to_owned(), Value::Null);
        }
    }
    out
}

/// Marks the server sends only while they're set (secure.js ONLY_WHILE_SET).
const ONLY_WHILE_SET: [&str; 3] = ["keysReset", "deleted", "bot"];

/// A-2/A-3, secure.js mergeUser(): a record from the server on top of the one held. A record for another id is never
/// taken (the held one is kept); a whole record (it has a `publicKey` field) that leaves a mark out clears it.
pub fn merge_user(old: Option<&Json>, x: &Json) -> Json {
    if let Some(old) = old
        && truthy(old.get("id"))
        && x.contains_key("id")
        && x.get("id") != old.get("id")
    {
        return old.clone();
    }
    let mut u = old.cloned().unwrap_or_default();
    for (k, v) in clean_keys(x) {
        u.insert(k, v);
    }
    if x.contains_key("publicKey") {
        for k in ONLY_WHILE_SET {
            if !x.contains_key(k) {
                u.remove(k);
            }
        }
    }
    u
}

/// B-3, secure.js awaitingVerify(): held account-wide while the keysReset mark is set.
pub fn awaiting_verify(user: Option<&Json>) -> bool {
    user.is_some_and(|u| truthy(u.get("keysReset")))
}

/// The id of a JSON record ("" when it has none).
pub fn id_of(u: &Json) -> &str {
    u.get("id").and_then(Value::as_str).unwrap_or_default()
}

/// A string field of a JSON record, when it is a non-empty string (JavaScript `typeof x === 'string' && x`).
pub fn str_of<'a>(u: &'a Json, k: &str) -> Option<&'a str> {
    u.get(k).and_then(Value::as_str).filter(|s| !s.is_empty())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn obj(v: Value) -> Json {
        v.as_object().unwrap().clone()
    }

    #[test]
    fn a2_record_for_another_id_is_ignored() {
        let old = obj(json!({ "id": "a", "publicKey": null }));
        let got = merge_user(Some(&old), &obj(json!({ "id": "b", "publicKey": null, "username": "x" })));
        assert_eq!(got, old);
        // A record without an id field is merged (a presence update).
        let got = merge_user(Some(&old), &obj(json!({ "status": "away" })));
        assert_eq!(got["status"], "away");
    }

    #[test]
    fn a3_marks_only_while_set() {
        let old = obj(json!({ "id": "a", "publicKey": null, "deleted": true, "keysReset": true, "bot": true }));
        // A partial record keeps the marks.
        let got = merge_user(Some(&old), &obj(json!({ "id": "a", "status": "online" })));
        assert!(awaiting_verify(Some(&got)) && truthy(got.get("deleted")));
        // A whole record that leaves them out clears them.
        let got = merge_user(Some(&old), &obj(json!({ "id": "a", "publicKey": null })));
        assert!(!got.contains_key("deleted") && !got.contains_key("keysReset") && !got.contains_key("bot"));
        let got = merge_user(Some(&old), &obj(json!({ "id": "a", "publicKey": null, "keysReset": true })));
        assert!(awaiting_verify(Some(&got)) && !got.contains_key("deleted"));
    }

    #[test]
    fn a1_odd_keys_count_as_none() {
        let got = clean_keys(&obj(json!({ "id": "a", "publicKey": "abc", "signPublicKey": "" })));
        assert_eq!(got["publicKey"], Value::Null);
        assert_eq!(got["signPublicKey"], "", "a falsy key is left as it is");
    }
}
