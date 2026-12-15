//! A small world for the ported tests: people with real keys, the records a server sends about them, group keys
//! wrapped by them, key states, and a device (a [`KeyManager`]) for one of them.
#![allow(dead_code)]

use super::fixtures;
use cindrly_crypto::channel;
use cindrly_crypto::group::{self, public_key_b64, PqKeyPair, PqPublicKey, Wrap};
use cindrly_crypto::sign::{sign, sign_pq_key, sign_public_key_b64};
use cindrly_keys::own::DeviceAccounts;
use cindrly_keys::pins::{PqKeyRecord, Which};
use cindrly_keys::records::{Json, UserRecord};
use cindrly_keys::state::ServerKeyState;
use cindrly_keys::{Action, KeyManager, MapDirectory, Server};
use p256::ecdsa::SigningKey;
use p256::SecretKey;
use rand_core::OsRng;
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub const NOW: f64 = 1_800_000_000_000.0;
pub const MIN: f64 = 60_000.0;
pub const HOUR: f64 = 3_600_000.0;

#[derive(Clone)]
pub struct P {
    pub id: String,
    pub secret: SecretKey,
    pub public_key: String,
    pub sign_key: SigningKey,
    pub sign_public_key: String,
    /// The post-quantum seed, if they have a post-quantum key.
    pub pq: Option<[u8; 64]>,
}

impl P {
    /// Someone with fresh keys (no post-quantum key).
    pub fn new(id: &str) -> P {
        let secret = SecretKey::random(&mut OsRng);
        let sign_key = SigningKey::random(&mut OsRng);
        P {
            id: id.into(),
            public_key: public_key_b64(&secret.public_key()),
            sign_public_key: sign_public_key_b64(&sign_key),
            secret,
            sign_key,
            pq: None,
        }
    }
    /// Someone with fresh keys and a post-quantum key.
    pub fn with_pq(id: &str) -> P {
        let mut seed = [0u8; 64];
        rand_core::RngCore::fill_bytes(&mut OsRng, &mut seed);
        P { pq: Some(seed), ..P::new(id) }
    }
    /// A fixture person of the vector files (bob, alice, carol: with post-quantum keys).
    pub fn fixture(name: &str) -> P {
        let f = fixtures::person(&fixtures::vectors("group.json")["people"][name]);
        P {
            id: f.id,
            secret: f.secret,
            public_key: f.public_key,
            sign_key: f.sign_key,
            sign_public_key: f.sign_public_key,
            pq: Some(f.pq_seed),
        }
    }
    /// The same account after a password reset without the recovery key: new keys.
    pub fn reset(&self) -> P {
        let n = if self.pq.is_some() { P::with_pq(&self.id) } else { P::new(&self.id) };
        P { id: self.id.clone(), ..n }
    }
    pub fn pq_pub(&self) -> Option<PqPublicKey> {
        self.pq.as_ref().map(|s| PqKeyPair::from_seed(s).public_key().clone())
    }
    pub fn fp(&self) -> Option<String> {
        self.pq_pub().map(|k| k.fingerprint())
    }
    /// The server's whole record of them (server/index.js publicUser).
    pub fn rec(&self) -> Json {
        let mut r = json!({ "id": self.id, "username": self.id, "publicKey": self.public_key, "signPublicKey": self.sign_public_key });
        if let Some(fp) = self.fp() {
            r["pq"] = json!(fp);
        }
        r.as_object().cloned().unwrap()
    }
    pub fn rec_with(&self, extra: Value) -> Json {
        let mut r = self.rec();
        for (k, v) in extra.as_object().unwrap() {
            if v.is_null() && k != "publicKey" && k != "signPublicKey" {
                r.remove(k);
            } else {
                r.insert(k.clone(), v.clone());
            }
        }
        r
    }
    /// Their own record as their app holds it: with the post-quantum key they published, signed by them.
    pub fn me(&self) -> Json {
        let mut r = self.rec();
        if let Some(pk) = self.pq_pub() {
            let pq = pk.to_b64();
            r.insert("pqSig".into(), json!(sign_pq_key(&self.sign_key, &self.id, &self.public_key, &pq)));
            r.insert("pqPublicKey".into(), json!(pq));
        }
        r
    }
    pub fn pq_record(&self) -> Option<PqKeyRecord> {
        let pq = self.pq_pub()?.to_b64();
        Some(PqKeyRecord {
            public_key: Some(self.public_key.clone()),
            pq_sig: Some(sign_pq_key(&self.sign_key, &self.id, &self.public_key, &pq)),
            pq_public_key: Some(pq),
        })
    }
    /// A group key wrapped by this person for `to` (w2 when `to` has a post-quantum key and `pq`).
    pub fn wrap_for(&self, raw: &[u8; 32], sid: &str, epoch: u64, to: &P, pq: bool) -> String {
        self.wrap_signed(raw, sid, epoch, to, pq, &self.sign_key)
    }
    pub fn wrap_signed(
        &self,
        raw: &[u8; 32],
        sid: &str,
        epoch: u64,
        to: &P,
        pq: bool,
        sign_key: &SigningKey,
    ) -> String {
        let to_pq = if pq { to.pq_pub() } else { None };
        group::wrap_group_key(&Wrap {
            raw,
            server_id: sid,
            epoch,
            recipient_id: &to.id,
            recipient_pub: &to.public_key,
            recipient_pq: to_pq.as_ref(),
            wrapper_id: &self.id,
            sign_key,
        })
        .unwrap()
    }
    /// An offered key in a key state: this person's wrap for `to`.
    pub fn key(&self, raw: &[u8; 32], sid: &str, epoch: u64, to: &P, at: f64) -> Value {
        json!({ "epoch": epoch, "wrapped": self.wrap_for(raw, sid, epoch, to, true), "wrapperId": self.id,
                "check": group::key_check(&raw[..], sid, epoch), "createdAt": at })
    }
    /// A channel message written by this person (signed with `sign_key`).
    pub fn post(&self, raw: &[u8; 32], channel: &str, epoch: u64, t: &str, sign_key: &SigningKey) -> String {
        channel::encrypt_group(raw, channel, epoch, &self.id, sign_key, &json!({ "t": t }).to_string()).unwrap()
    }
    /// A call handshake signed for `to` in `room`.
    pub fn sdp_sig(&self, room: &str, from: &str, to: &str, kind: &str, sdp: &str) -> String {
        sign(&self.sign_key, &channel::voice_sdp_text(room, from, to, kind, sdp))
    }
}

pub fn raw() -> [u8; 32] {
    *group::new_group_key()
}

pub fn st(v: Value) -> ServerKeyState {
    ServerKeyState::from_json(&v)
}

pub fn obj(v: Value) -> Json {
    v.as_object().cloned().unwrap()
}

/// One person's device: a signed-in key manager (keys proven, the seed held when they have one), the server's
/// answers to its lookups, and the warnings it gave.
pub struct Device {
    pub km: KeyManager,
    pub dir: MapDirectory,
    pub me: P,
    pub warnings: Vec<String>,
    pub actions: Vec<Action>,
    pub now: f64,
    /// The app's server list (it stays across a reload: app.js loads it again).
    pub server_list: Vec<Server>,
}

impl Device {
    pub fn new(me: &P) -> Device {
        Device::with_record(me, me.me())
    }
    /// A device whose record of its own account says `me_rec` (its keys proven as they are).
    pub fn with_record(me: &P, me_rec: Json) -> Device {
        let mut km = KeyManager::new(&me.id, me.secret.clone(), None);
        km.adopt_new_signing_key(&me.rec(), &me.sign_public_key, me.sign_key.clone(), &mut DeviceAccounts::default())
            .expect("own keys");
        km.set_me(me_rec);
        if let Some(seed) = &me.pq {
            km.hold_pq_seed(Some(*seed));
        }
        Device {
            km,
            dir: MapDirectory { batch_answered: true, ..Default::default() },
            me: me.clone(),
            warnings: vec![],
            actions: vec![],
            now: NOW,
            server_list: vec![],
        }
    }
    /// The same device after a reload: the stored state stays, the session (and its user cache) doesn't.
    pub fn reload(&self) -> Device {
        let stored = cindrly_keys::Persisted::from_json(&self.km.state.to_json(), &self.me.id).unwrap();
        let mut d = Device::with_record(&self.me, self.km.me().clone());
        d.km.state = stored;
        d.now = self.now;
        d.dir = self.dir.clone();
        d.server_list = self.server_list.clone();
        d.km.set_servers(d.server_list.clone());
        d
    }
    /// The server answers GET /users/:id (and the post-quantum key lookups) with these people.
    pub fn serve(&mut self, people: &[&P]) {
        for p in people {
            self.dir.users.insert(p.id.clone(), p.rec());
            if let Some(r) = p.pq_record() {
                self.dir.pq_keys.insert(p.id.clone(), r);
            }
        }
    }
    /// A user:update (app.js setUser: merged, then trust()).
    pub fn update(&mut self, rec: &Json) {
        self.km.user_update(rec);
        // What GET /users/:id answers from now on (the JS test's `served`).
        let merged = self.km.user(rec["id"].as_str().unwrap_or_default()).cloned();
        if let Some(u) = merged {
            self.dir.users.insert(u["id"].as_str().unwrap_or_default().to_owned(), u);
        }
        let mut out = vec![];
        self.km.trust(rec, self.now, &mut out);
        self.take(out);
    }
    pub fn user(&self, id: &str) -> Json {
        self.km.user(id).cloned().unwrap_or_else(|| obj(json!({ "id": id })))
    }
    pub fn take(&mut self, out: Vec<Action>) {
        for a in &out {
            if let Action::KeyWarning { user_id } = a {
                self.warnings.push(user_id.clone());
            }
        }
        self.actions.extend(out);
    }
    pub fn servers(&mut self, list: &[(&str, &[&P])]) {
        self.server_list = list
            .iter()
            .map(|(id, members)| Server {
                id: (*id).into(),
                member_ids: members.iter().map(|p| p.id.clone()).collect(),
                channels: BTreeMap::from([
                    ("room-1".to_owned(), true),
                    ("room-2".to_owned(), true),
                    ("t1".to_owned(), false),
                ]),
            })
            .collect();
        self.km.set_servers(self.server_list.clone());
    }
    pub fn apply(&mut self, v: Value) -> Vec<Action> {
        let out = self.km.apply_state(st(v), self.now, &mut self.dir);
        self.take(out.clone());
        out
    }
    /// The pin this device holds for someone: (identity key, signing key, verified).
    pub fn pin(&self, id: &str) -> Option<(String, Option<String>, bool)> {
        self.km.state.pins.pins.get(id).map(|p| (p.e.clone(), p.s.clone(), p.verified))
    }
    /// secure.js signKeysFor().
    pub fn sign_keys_for(&mut self, u: &Json, past: bool, at: f64) -> Vec<String> {
        let me = self.me.id.clone();
        if u.get("id").and_then(Value::as_str) == Some(me.as_str()) {
            return self.km.keys_of(u, Which::S, at, self.now).into_iter().map(|k| k.key).collect();
        }
        self.km.state.pins.sign_keys_for(&me, &UserRecord::from_json(u), past, at, self.now)
    }
    pub fn check_sdp(&mut self, room: &str, from: &str, kind: &str, sdp: &str, sig: &str) -> Result<(), &'static str> {
        self.km.check_sdp(room, from, kind, Some(sdp), sig, self.now, &mut self.dir).map_err(|e| e.why())
    }
    pub fn requests(&self) -> Vec<&Action> {
        self.actions
            .iter()
            .filter(|a| matches!(a, Action::Job { .. } | Action::ReportBadKey { .. } | Action::KeepForMyself { .. }))
            .collect()
    }
}
