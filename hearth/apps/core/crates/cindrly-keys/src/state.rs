//! What the key manager keeps between runs (the app stores it in its encrypted database), and the server's key
//! state as the manager reads it.

use crate::dm::DmPq;
use crate::pins::PinStore;
use crate::records::{js_number, truthy};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};
use zeroize::Zeroizing;

/// The version of [`Persisted`]'s schema. Bump it with a migration in [`Persisted::from_json`] whenever a field's
/// meaning changes; adding a field with a default is not a schema change.
pub const SCHEMA_VERSION: u32 = 1;

/// How many (server, epoch) entries the record of deferred members keeps (e2ee.js noteDeferred: 200).
pub const MAX_DEFERRED: usize = 200;

/// A group key (32 bytes), wiped on drop; stored as base64.
#[derive(Clone, PartialEq, Eq)]
pub struct KeyBytes(pub Zeroizing<[u8; 32]>);

impl std::fmt::Debug for KeyBytes {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("KeyBytes(..)")
    }
}

impl Serialize for KeyBytes {
    fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        s.serialize_str(&STANDARD.encode(&self.0[..]))
    }
}

impl<'de> Deserialize<'de> for KeyBytes {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let text = Zeroizing::new(String::deserialize(d)?);
        let bytes = Zeroizing::new(STANDARD.decode(text.as_bytes()).map_err(serde::de::Error::custom)?);
        let mut out = Zeroizing::new([0u8; 32]);
        if bytes.len() != 32 {
            return Err(serde::de::Error::custom("a group key is 32 bytes"));
        }
        out.copy_from_slice(&bytes);
        Ok(KeyBytes(out))
    }
}

/// One server's (or group chat's) keys held on this device.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct ServerKeys {
    pub keys: BTreeMap<u64, KeyBytes>,
    /// Epochs only a key the server lists as the sharer's past key vouched for: read history with them, never write
    /// (secure.js `unverified`). Kept with the keys, so a restart never turns one into a key to write with.
    #[serde(default)]
    pub read_only: BTreeSet<u64>,
    /// Epochs accepted from someone else (or own w1 copies to upgrade) whose copy for yourself wasn't stored back yet
    /// (secure.js keepForMyself). secure.js keeps keys in memory, so it retries at the next start; the app keeps
    /// them, so they are retried from here.
    /// (epoch -> whether the copy accepted was a w1.)
    #[serde(default)]
    pub to_keep: BTreeMap<u64, bool>,
}

/// Everything the key manager keeps for one account on this device. The web client keeps the same records in
/// localStorage (pins, pinseen, pqself, dmpq, dmpeers, deferred) and the group keys in memory.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Persisted {
    pub schema: u32,
    pub my_id: String,
    #[serde(default)]
    pub pins: PinStore,
    /// O-5: your own post-quantum key's fingerprint, once this device saw it published by you (hearth.pqself).
    #[serde(default)]
    pub own_pq_pin: Option<String>,
    /// O-6: per DM, whether it went post-quantum here and since when (hearth.dmpq).
    #[serde(default)]
    pub dm_pq: BTreeMap<String, DmPq>,
    /// L-1: who each DM is with, as this device first saw it (hearth.dmpeers).
    #[serde(default)]
    pub dm_peers: BTreeMap<String, String>,
    /// O-9: whom this device's own rotations left out, per "server|epoch", oldest first (hearth.deferred).
    #[serde(default)]
    pub deferred: Vec<(String, Vec<String>)>,
    /// Group keys per server.
    #[serde(default)]
    pub servers: BTreeMap<String, ServerKeys>,
}

/// Why stored state can't be read back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StateError {
    /// Not JSON of this shape.
    Malformed(String),
    /// Written by a newer version of the app (a schema this one doesn't know).
    TooNew(u32),
    /// For another account.
    OtherAccount,
}

impl Persisted {
    pub fn new(my_id: &str) -> Persisted {
        Persisted { schema: SCHEMA_VERSION, my_id: my_id.to_owned(), ..Default::default() }
    }
    pub fn to_json(&self) -> String {
        serde_json::to_string(self).expect("serializable")
    }
    /// Reads stored state back. Refuses a newer schema rather than guess (the app then starts from nothing for
    /// trust, as on a new device, and says so) and state stored for another account.
    pub fn from_json(text: &str, my_id: &str) -> Result<Persisted, StateError> {
        let v: Value = serde_json::from_str(text).map_err(|e| StateError::Malformed(e.to_string()))?;
        let schema = v.get("schema").and_then(Value::as_u64).unwrap_or(0) as u32;
        if schema > SCHEMA_VERSION {
            return Err(StateError::TooNew(schema));
        }
        // (schema 0 / 1: the same shape.)
        let mut p: Persisted = serde_json::from_value(v).map_err(|e| StateError::Malformed(e.to_string()))?;
        if p.my_id != my_id {
            return Err(StateError::OtherAccount);
        }
        p.schema = SCHEMA_VERSION;
        Ok(p)
    }

    /// e2ee.js noteDeferred().
    pub fn note_deferred(&mut self, server_id: &str, epoch: u64, ids: &[String]) {
        if ids.is_empty() {
            return;
        }
        let key = format!("{server_id}|{epoch}");
        match self.deferred.iter_mut().find(|(k, _)| *k == key) {
            Some((_, list)) => {
                for id in ids {
                    if !list.contains(id) {
                        list.push(id.clone());
                    }
                }
            }
            None => {
                let mut list: Vec<String> = vec![];
                for id in ids {
                    if !list.contains(id) {
                        list.push(id.clone());
                    }
                }
                self.deferred.push((key, list));
            }
        }
        let extra = self.deferred.len().saturating_sub(MAX_DEFERRED);
        self.deferred.drain(..extra);
    }
    /// e2ee.js deferredHere().
    pub fn deferred_here(&self, server_id: &str, epoch: u64, id: &str) -> bool {
        let key = format!("{server_id}|{epoch}");
        self.deferred.iter().any(|(k, list)| *k == key && list.iter().any(|x| x == id))
    }
    /// e2ee.js dmPqSeen().
    pub fn dm_pq_seen(&self, dm_id: &str) -> bool {
        self.dm_pq.get(dm_id).is_some_and(|d| d.pq)
    }
    /// e2ee.js noteDmPq().
    pub fn note_dm_pq(&mut self, dm_id: &str) {
        self.dm_pq.entry(dm_id.to_owned()).or_default().pq = true;
    }
    /// e2ee.js dmFirstAt().
    pub fn dm_first_at(&self, dm_id: &str) -> i64 {
        self.dm_pq.get(dm_id).map_or(0, |d| d.first.max(0))
    }
    /// e2ee.js noteDmFirst(): only ever moved earlier.
    pub fn note_dm_first(&mut self, dm_id: &str, t: i64) {
        if t <= 0 || t > 9_007_199_254_740_991 {
            return;
        }
        let cur = self.dm_first_at(dm_id);
        if cur != 0 && cur <= t {
            return;
        }
        let d = self.dm_pq.entry(dm_id.to_owned()).or_default();
        d.pq = true;
        d.first = t;
    }
    /// e2ee.js anyDmPq().
    pub fn any_dm_pq(&self) -> bool {
        self.dm_pq.values().any(|d| d.pq)
    }
}

/// One key the server offers this device (an entry of a key state's `keys`).
#[derive(Debug, Clone, PartialEq)]
pub struct OfferedKeyOwned {
    pub epoch: u64,
    pub wrapped: String,
    pub wrapper_id: String,
    pub check: String,
    /// Number(createdAt) || 0.
    pub created_at: f64,
}

/// A server's key state as the server sends it (GET /servers/:id/keys, the keys:state event, a rotation's answer).
#[derive(Debug, Clone, PartialEq, Default)]
pub struct ServerKeyState {
    pub server_id: String,
    /// The epoch everyone writes with now (0: none yet).
    pub key_epoch: u64,
    pub needs_rotation: bool,
    pub keys: Vec<OfferedKeyOwned>,
    /// The member the server names to do the work (keyLead), and its backups in order (keyBackups).
    pub key_lead: Option<String>,
    pub key_backups: Vec<String>,
    /// Members without the current key.
    pub missing: Vec<String>,
    /// crypto-2: members held back here until verified (None: the state has no list).
    pub held: Option<Vec<String>>,
    /// Older epochs owed to members a rotation left out (epoch -> ids), in the server's order.
    pub owed: Vec<(u64, Vec<String>)>,
    /// Where a newcomer's history starts (`since.epoch`), when the server keeps what came before from new members.
    pub since_epoch: Option<u64>,
}

fn epoch_of(v: Option<&Value>) -> u64 {
    let n = v.map_or(0.0, js_number);
    if n.is_finite() && n > 0.0 && n.fract() == 0.0 && n <= 9_007_199_254_740_991.0 {
        n as u64
    } else {
        0
    }
}

fn strings(v: Option<&Value>) -> Vec<String> {
    v.and_then(Value::as_array).map_or(vec![], |a| a.iter().filter_map(|x| x.as_str().map(str::to_owned)).collect())
}

impl ServerKeyState {
    /// From the server's JSON. Odd values read as secure.js reads them (a missing epoch is 0, falsy flags false).
    pub fn from_json(v: &Value) -> ServerKeyState {
        let keys = v
            .get("keys")
            .and_then(Value::as_array)
            .map(|a| {
                a.iter()
                    .map(|k| OfferedKeyOwned {
                        epoch: epoch_of(k.get("epoch")),
                        wrapped: k.get("wrapped").and_then(Value::as_str).unwrap_or_default().to_owned(),
                        wrapper_id: k.get("wrapperId").and_then(Value::as_str).unwrap_or_default().to_owned(),
                        check: k.get("check").and_then(Value::as_str).unwrap_or_default().to_owned(),
                        created_at: {
                            let t = k.get("createdAt").map_or(0.0, js_number);
                            if t.is_nan() {
                                0.0
                            } else {
                                t
                            }
                        },
                    })
                    .collect()
            })
            .unwrap_or_default();
        ServerKeyState {
            server_id: v.get("serverId").and_then(Value::as_str).unwrap_or_default().to_owned(),
            key_epoch: epoch_of(v.get("keyEpoch")),
            needs_rotation: truthy(v.get("needsRotation")),
            keys,
            key_lead: v.get("keyLead").and_then(Value::as_str).filter(|s| !s.is_empty()).map(str::to_owned),
            // (Positions matter: secure.js takes the first two entries, whatever they are.)
            key_backups: v
                .get("keyBackups")
                .and_then(Value::as_array)
                .map_or(vec![], |a| a.iter().map(|x| x.as_str().unwrap_or_default().to_owned()).collect()),
            missing: strings(v.get("missing")),
            held: v.get("held").and_then(Value::as_array).map(|_| strings(v.get("held"))),
            owed: v
                .get("owed")
                .and_then(Value::as_object)
                .map(|o| {
                    o.iter()
                        .filter_map(|(e, ids)| {
                            // Number(e): an entry whose epoch isn't a number names no key this device holds.
                            let n = js_number(&Value::String(e.clone()));
                            (n.is_finite() && n >= 0.0 && n.fract() == 0.0).then(|| (n as u64, strings(Some(ids))))
                        })
                        .collect::<Vec<_>>()
                })
                .map(|mut o| {
                    // Object.entries lists integer keys in ascending order.
                    o.sort_by_key(|(e, _)| *e);
                    o
                })
                .unwrap_or_default(),
            since_epoch: v.get("since").and_then(|s| s.get("epoch")).map(|e| epoch_of(Some(e))),
        }
    }

    /// The `held` list as secure.js compares it (sorted, joined), for "the shields changed".
    pub(crate) fn held_key(&self) -> String {
        let mut h = self.held.clone().unwrap_or_default();
        h.sort();
        h.join(",")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn o9_deferred_record_is_bounded_and_merged() {
        let mut p = Persisted::new("me");
        p.note_deferred("s", 1, &["a".into(), "b".into()]);
        p.note_deferred("s", 1, &["b".into(), "c".into()]);
        assert!(p.deferred_here("s", 1, "c") && !p.deferred_here("s", 2, "a"));
        p.note_deferred("s", 9, &[]);
        assert_eq!(p.deferred.len(), 1, "nothing noted for nobody");
        for e in 2..=MAX_DEFERRED as u64 + 5 {
            p.note_deferred("s", e, &["x".into()]);
        }
        assert_eq!(p.deferred.len(), MAX_DEFERRED);
        assert!(!p.deferred_here("s", 1, "a"), "the oldest entries go");
    }

    #[test]
    fn o6_dm_first_only_moves_earlier() {
        let mut p = Persisted::new("me");
        assert!(!p.dm_pq_seen("d") && !p.any_dm_pq());
        p.note_dm_first("d", 0);
        assert!(!p.dm_pq_seen("d"), "an undated message dates nothing");
        p.note_dm_first("d", 100);
        p.note_dm_first("d", 200);
        assert_eq!(p.dm_first_at("d"), 100);
        p.note_dm_first("d", 50);
        assert_eq!(p.dm_first_at("d"), 50);
        p.note_dm_pq("e");
        assert!(p.dm_pq_seen("e") && p.dm_first_at("e") == 0 && p.any_dm_pq());
    }

    #[test]
    fn schema_round_trip_and_refusals() {
        let mut p = Persisted::new("me");
        p.servers.entry("s".into()).or_default().keys.insert(3, KeyBytes(Zeroizing::new([7; 32])));
        p.note_deferred("s", 3, &["a".into()]);
        let text = p.to_json();
        assert!(text.contains("\"schema\":1"));
        assert_eq!(Persisted::from_json(&text, "me").unwrap(), p);
        assert_eq!(Persisted::from_json(&text, "you").unwrap_err(), StateError::OtherAccount);
        let newer = text.replace("\"schema\":1", "\"schema\":2");
        assert_eq!(Persisted::from_json(&newer, "me").unwrap_err(), StateError::TooNew(2));
        assert!(matches!(Persisted::from_json("[]", "me"), Err(StateError::Malformed(_))));
        let bad_key = r#"{"schema":1,"my_id":"me","servers":{"s":{"keys":{"1":"AAAA"}}}}"#;
        assert!(matches!(Persisted::from_json(bad_key, "me"), Err(StateError::Malformed(_))));
    }

    #[test]
    fn key_state_reads_like_secure_js() {
        let st = ServerKeyState::from_json(&json!({
            "serverId": "s", "keyEpoch": "3", "needsRotation": 1, "keyLead": "", "keyBackups": ["a", 5, "b"],
            "held": [], "owed": { "2": ["x"], "x": ["y"] }, "since": { "epoch": 4 },
            "keys": [{ "epoch": 2, "wrapped": "w1:..", "wrapperId": "a", "check": "c", "createdAt": "nope" }]
        }));
        assert_eq!(st.key_epoch, 3);
        assert!(st.needs_rotation);
        assert_eq!(st.key_lead, None, "an empty lead names nobody");
        assert_eq!(st.key_backups, vec!["a", "", "b"]);
        assert_eq!(st.held, Some(vec![]));
        assert_eq!(st.owed, vec![(2, vec!["x".to_string()])]);
        assert_eq!(st.since_epoch, Some(4));
        assert_eq!(st.keys[0].created_at, 0.0);
        assert_eq!(ServerKeyState::from_json(&json!({ "serverId": "s" })).held, None);
    }
}
