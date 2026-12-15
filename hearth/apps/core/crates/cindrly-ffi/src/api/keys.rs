//! Milestone M2: the key manager (cindrly-keys) as the app sees it (flutter_rust_bridge: opaque handle, sync calls).
//! One [`KeyStore`] per signed-in account, held by Dart as an opaque handle. Everything crosses as plain data: records, key states and actions as JSON text (the
//! server's own shapes, so the app passes them through untouched), keys and seeds as bytes.
//!
//! The manager does no I/O. The app answers its lookups ahead of time ([`KeyStore::serve_user`],
//! [`KeyStore::serve_pq_key`]: what GET /users/:id and the post-quantum key lookups returned), and carries out the
//! actions it returns, in order (a JSON array; see `cindrly_keys::Action` for each `type`), reporting back with the
//! `*_done` / `*_failed` calls. It persists [`KeyStore::export_state`] (no secrets in it) and hands it back to
//! [`KeyStore::new`] on the next start.

use cindrly_keys::own::DeviceAccounts;
use cindrly_keys::pins::PqKeyRecord;
use cindrly_keys::records::{Json, UserRecord};
use cindrly_keys::run::{ReadyRun, ReadyStep};
use cindrly_keys::state::ServerKeyState;
use cindrly_keys::{Action, Dm, KeyManager, MapDirectory, Persisted, Server};
use flutter_rust_bridge::frb;
use serde_json::Value;
use std::collections::BTreeMap;

/// One account's key manager and the lookups the app has answered for it.
#[frb(opaque)]
pub struct KeyStore {
    km: KeyManager,
    dir: MapDirectory,
    /// ready() runs in progress, per server (secure.js ready, J-1..J-4).
    readies: BTreeMap<String, ReadyRun>,
}

fn object(json: &str) -> Result<Json, String> {
    match serde_json::from_str::<Value>(json) {
        Ok(Value::Object(o)) => Ok(o),
        Ok(_) => Err("expected a JSON object".into()),
        Err(e) => Err(e.to_string()),
    }
}

fn value(json: &str) -> Result<Value, String> {
    serde_json::from_str(json).map_err(|e| e.to_string())
}

fn actions(out: &[Action]) -> String {
    serde_json::to_string(out).unwrap_or_else(|_| "[]".into())
}

impl KeyStore {
    /// Opens the key manager of `my_id` with its identity key (PKCS#8 DER) and the state this device stored for it
    /// (None the first time). A stored state of another account or an unknown schema is refused.
    #[frb(sync)]
    pub fn new(my_id: String, identity_pkcs8: Vec<u8>, stored_state: Option<String>) -> Result<KeyStore, String> {
        let identity = cindrly_crypto::identity::secret_from_pkcs8(&identity_pkcs8).map_err(|e| e.to_string())?;
        let stored = match stored_state {
            Some(text) => Some(Persisted::from_json(&text, &my_id).map_err(|e| format!("{e:?}"))?),
            None => None,
        };
        Ok(KeyStore {
            km: KeyManager::new(&my_id, identity, stored),
            dir: MapDirectory::default(),
            readies: BTreeMap::new(),
        })
    }

    /// secure.js proveOwnKeys(): proves the start-up's record of you (`me_json`) with its encSignPrivateKey, for the
    /// account signed in as `account`. `accounts_json` is the device-wide list of which identity key is which account
    /// (`[]` the first time). Returns your record as it may be used (S.me) and the list to store again, or an error:
    /// `own_key_mismatch`, `other_account`, or `needs_signing_key` (the record has no signing key yet).
    #[frb(sync)]
    pub fn prove_own_keys(
        &mut self,
        me_json: String,
        enc_sign_private_key: Option<String>,
        account: Option<String>,
        accounts_json: String,
    ) -> Result<ProvenMe, String> {
        let me = object(&me_json)?;
        let list: Vec<(String, String)> = serde_json::from_str(&accounts_json).map_err(|e| e.to_string())?;
        let mut accounts = DeviceAccounts { list };
        let proven = self
            .km
            .prove_own_keys(&me, enc_sign_private_key.as_deref(), account.as_deref(), &mut accounts)
            .map_err(|e| match e {
                cindrly_keys::own::OwnKeyError::Mismatch => "own_key_mismatch".to_owned(),
                cindrly_keys::own::OwnKeyError::OtherAccount => "other_account".to_owned(),
            })?
            .ok_or_else(|| "needs_signing_key".to_owned())?;
        self.km.set_me(proven.clone());
        Ok(ProvenMe {
            me_json: Value::Object(proven).to_string(),
            accounts_json: serde_json::to_string(&accounts.list).map_err(|e| e.to_string())?,
        })
    }

    /// Your record at start-up, with keys this device proved are yours (never a record the server pushed later:
    /// that is [`Self::own_update`]).
    #[frb(sync)]
    pub fn set_me(&mut self, me_json: String) -> Result<(), String> {
        self.km.set_me(object(&me_json)?);
        Ok(())
    }

    /// A record of you the server pushed (user:update for yourself, your entry in a member list), as app.js
    /// setUser takes it: your keys in it are ignored and the rest is merged into your record.
    #[frb(sync)]
    pub fn own_update(&mut self, me_json: String) -> Result<(), String> {
        self.km.own_update(&object(&me_json)?);
        Ok(())
    }

    /// This device's post-quantum seed (64 bytes) once the password unlocked it; None to drop it.
    #[frb(sync)]
    pub fn hold_pq_seed(&mut self, seed: Option<Vec<u8>>) -> Result<(), String> {
        let seed = match seed {
            Some(s) => Some(<[u8; 64]>::try_from(s.as_slice()).map_err(|_| "a seed is 64 bytes".to_owned())?),
            None => None,
        };
        self.km.hold_pq_seed(seed);
        Ok(())
    }

    /// A record pushed by the server (user:update, a member list): merged, then checked against the pin (actions).
    #[frb(sync)]
    pub fn user_update(&mut self, user_json: String, now_ms: f64) -> Result<String, String> {
        let u = object(&user_json)?;
        self.km.user_update(&u);
        let mut out = vec![];
        self.km.trust(&u, now_ms, &mut out);
        Ok(actions(&out))
    }

    /// What GET /users/:id answered for `user_id` (used when the manager needs a record it doesn't have).
    #[frb(sync)]
    pub fn serve_user(&mut self, user_id: String, user_json: String) -> Result<(), String> {
        self.dir.users.insert(user_id, object(&user_json)?);
        Ok(())
    }

    /// What the post-quantum key lookup answered for `user_id` ({publicKey, pqPublicKey, pqSig}).
    #[frb(sync)]
    pub fn serve_pq_key(&mut self, user_id: String, record_json: String) -> Result<(), String> {
        let r = object(&record_json)?;
        let s = |k: &str| r.get(k).and_then(Value::as_str).map(str::to_owned);
        self.dir.pq_keys.insert(
            user_id,
            PqKeyRecord { public_key: s("publicKey"), pq_public_key: s("pqPublicKey"), pq_sig: s("pqSig") },
        );
        Ok(())
    }

    /// The servers and group chats this account is in: `[{id, memberIds, channels: [{id, type}]}]`.
    #[frb(sync)]
    pub fn set_servers(&mut self, servers_json: String) -> Result<(), String> {
        let v = value(&servers_json)?;
        let list = v.as_array().ok_or("expected a JSON array")?;
        let servers = list
            .iter()
            .map(|s| Server {
                id: s["id"].as_str().unwrap_or_default().to_owned(),
                member_ids: s["memberIds"]
                    .as_array()
                    .map_or(vec![], |a| a.iter().filter_map(|x| x.as_str().map(str::to_owned)).collect()),
                channels: s["channels"].as_array().map_or(BTreeMap::new(), |a| {
                    a.iter()
                        .filter_map(|c| Some((c["id"].as_str()?.to_owned(), c["type"].as_str() == Some("voice"))))
                        .collect()
                }),
            })
            .collect();
        self.km.set_servers(servers);
        Ok(())
    }

    /// This account's DMs: `[{id, userId}]`.
    #[frb(sync)]
    pub fn set_dms(&mut self, dms_json: String) -> Result<(), String> {
        let v = value(&dms_json)?;
        let list = v.as_array().ok_or("expected a JSON array")?;
        self.km.set_dms(
            list.iter()
                .map(|d| Dm {
                    id: d["id"].as_str().unwrap_or_default().to_owned(),
                    user_id: d["userId"].as_str().map(str::to_owned),
                })
                .collect(),
        );
        Ok(())
    }

    /// A server's key state (GET /servers/:id/keys, keys:state): the keys it hands this device are checked and
    /// taken or refused. Returns the actions.
    #[frb(sync)]
    pub fn apply_state(&mut self, state_json: String, now_ms: f64) -> Result<String, String> {
        let st = ServerKeyState::from_json(&value(&state_json)?);
        Ok(actions(&self.km.apply_state(st, now_ms, &mut self.dir)))
    }

    /// secure.js maintain(): make or hand out keys if this device should (`late`: a backup stepping in).
    #[frb(sync)]
    pub fn maintain(&mut self, server_id: String, late: bool, now_ms: f64) -> String {
        actions(&self.km.maintain(&server_id, late, now_ms, &mut self.dir))
    }

    /// A ScheduleBackup timer fired.
    #[frb(sync)]
    pub fn backup_fired(&mut self, server_id: String, now_ms: f64) -> String {
        actions(&self.km.backup_fired(&server_id, now_ms, &mut self.dir))
    }

    /// A rotation was stored; `state_json` is the state the server answered with.
    #[frb(sync)]
    pub fn rotate_done(
        &mut self,
        server_id: String,
        state_json: Option<String>,
        now_ms: f64,
    ) -> Result<String, String> {
        let st = match state_json {
            Some(t) => Some(ServerKeyState::from_json(&value(&t)?)),
            None => None,
        };
        Ok(actions(&self.km.rotate_done(&server_id, st, now_ms, &mut self.dir)))
    }

    /// A rotation was refused, with the server's error code if it gave one.
    #[frb(sync)]
    pub fn rotate_failed(&mut self, server_id: String, code: Option<String>, now_ms: f64) -> String {
        actions(&self.km.rotate_failed(&server_id, code.as_deref(), now_ms))
    }

    /// A share was stored; `stale` are the members the server said it refused a copy for.
    #[frb(sync)]
    pub fn share_done(&mut self, server_id: String, stale: Vec<String>) -> String {
        actions(&self.km.share_done(&server_id, &stale))
    }

    /// A Job ended (after its last request, or the first that failed).
    #[frb(sync)]
    pub fn job_done(&mut self, server_id: String, now_ms: f64) -> String {
        actions(&self.km.job_done(&server_id, now_ms, &mut self.dir))
    }

    /// A KeepForMyself request was stored (or not).
    #[frb(sync)]
    pub fn keep_done(&mut self, server_id: String, epochs: Vec<u64>, ok: bool) {
        if ok {
            self.km.keep_done(&server_id, &epochs);
        } else {
            self.km.keep_failed(&server_id, &epochs);
        }
    }

    /// secure.js ready(server_id), the next step: `{"actions": [...], "step": {...}}` (see `cindrly_keys::run`). Run
    /// the actions first, then do the step: `done` (write with `epoch`), `failed` (`code`), `rotate` (post the plan,
    /// then [`Self::ready_rotated`]), `refresh` (GET the key state, [`Self::apply_state`] it, wait up to 1.5 s for a
    /// keys:state when [`Self::ready_wait_for_state`] says so) or `continue`; then call this again. The first call
    /// starts a run; a run ends at `done` or `failed`.
    #[frb(sync)]
    pub fn ready_next(&mut self, server_id: String, now_ms: f64) -> String {
        let run = self.readies.entry(server_id.clone()).or_insert_with(|| ReadyRun::new(&server_id));
        let (out, step) = run.next(&mut self.km, now_ms, &mut self.dir);
        if matches!(step, ReadyStep::Done { .. } | ReadyStep::Failed { .. }) {
            self.readies.remove(&server_id);
        }
        serde_json::json!({ "actions": out, "step": step }).to_string()
    }

    /// The answer to ready()'s rotation: `state_json` when the server took it, else its error `code` (None: no
    /// code, e.g. the network). Returns the actions; then call [`Self::ready_next`].
    #[frb(sync)]
    pub fn ready_rotated(
        &mut self,
        server_id: String,
        ok: bool,
        state_json: Option<String>,
        code: Option<String>,
        now_ms: f64,
    ) -> Result<String, String> {
        let answer = if ok {
            Ok(match state_json {
                Some(t) => Some(ServerKeyState::from_json(&value(&t)?)),
                None => None,
            })
        } else {
            Err(code)
        };
        let run = self.readies.get_mut(&server_id).ok_or("no ready() run for this server")?;
        Ok(actions(&run.rotated(&mut self.km, answer, now_ms, &mut self.dir)))
    }

    /// After ready()'s refresh: whether to wait for a keys:state before the next try.
    #[frb(sync)]
    pub fn ready_wait_for_state(&self, server_id: String) -> bool {
        self.readies.get(&server_id).is_some_and(|r| r.wait_for_state(&self.km))
    }

    /// The epoch to write with now, if this device holds a key it may write with.
    #[frb(sync)]
    pub fn current_epoch(&self, server_id: String) -> Option<u64> {
        self.km.current_key(&server_id).map(|(e, _)| e)
    }

    /// The epochs of this server whose keys this device holds.
    #[frb(sync)]
    pub fn held_epochs(&self, server_id: String) -> Vec<u64> {
        self.km.held_epochs(&server_id)
    }

    /// Whether someone's keys are not the ones pinned for them (until accepted).
    #[frb(sync)]
    pub fn key_changed(&mut self, user_json: String, now_ms: f64) -> Result<bool, String> {
        Ok(self.km.key_changed(&object(&user_json)?, now_ms))
    }

    /// "Numbers match": pin their current keys as verified. False when there is nothing to accept.
    #[frb(sync)]
    pub fn accept_keys(&mut self, user_json: String, now_ms: f64) -> Result<bool, String> {
        Ok(self.km.accept_keys(&object(&user_json)?, now_ms))
    }

    /// secure.js checkSdp(): None when a call handshake really comes from that person, else why not
    /// (`no-key`, `deleted`, `key-changed`, `lookup-failed`, `bad-signature`, `not-in-dm`).
    #[frb(sync)]
    pub fn check_sdp(
        &mut self,
        room: String,
        from_user_id: String,
        kind: String,
        sdp: String,
        sig: String,
        now_ms: f64,
    ) -> Option<String> {
        self.km
            .check_sdp(&room, &from_user_id, &kind, Some(&sdp), &sig, now_ms, &mut self.dir)
            .err()
            .map(|e| e.why().to_owned())
    }

    /// The keys pinned for `user_id` (what this device believes their identity and signing keys are), if any.
    #[frb(sync)]
    pub fn pinned_keys(&self, user_id: String) -> Option<PinnedPair> {
        let mut u = Json::new();
        u.insert("id".into(), Value::String(user_id));
        let p = self.km.state.pins.pinned_keys(&UserRecord::from_json(&u), 0.0, 0.0);
        p.e.map(|public_key| PinnedPair { public_key, sign_public_key: p.s })
    }

    /// The state to store (pins, who each DM is with, deferred members, held keys' epochs…; no secrets).
    #[frb(sync)]
    pub fn export_state(&self) -> String {
        self.km.export_state()
    }

    // M4 display queries (spec §8.3). SHELL phase A: final signatures with stub bodies; package TRUST fills them.

    /// The 12 groups of 5 digits of the safety number with `user_id`, from this device's proven own keys and their
    /// pinned keys. Err (the web's sentence) when own keys are not proven yet or nothing is pinned for them.
    #[frb(sync)]
    pub fn safety_number(&self, user_id: String) -> Result<Vec<String>, String> {
        let _ = user_id;
        Err("not built yet".into())
    }

    /// Their keys came from a reset without the recovery key and nobody vouched yet ("Not verified").
    #[frb(sync)]
    pub fn awaiting_verify(&self, user_id: String) -> bool {
        let _ = user_id;
        false
    }

    /// This device holds back the server key from `user_id` in `server_id` until they are verified.
    #[frb(sync)]
    pub fn held_back(&self, server_id: String, user_id: String) -> bool {
        let _ = (server_id, user_id);
        false
    }

    /// `user_id` is held (waiting for verification) in `server_id`.
    #[frb(sync)]
    pub fn is_held(&self, server_id: String, user_id: String) -> bool {
        let _ = (server_id, user_id);
        false
    }

    /// How this device stands with `user_id`'s keys.
    #[frb(sync)]
    pub fn user_trust(&self, user_id: String) -> super::trust::UserTrust {
        let _ = user_id;
        super::trust::UserTrust::Unverified
    }
}

/// [`KeyStore::pinned_keys`]'s answer: base64 SPKI keys.
pub struct PinnedPair {
    pub public_key: String,
    pub sign_public_key: Option<String>,
}

/// [`KeyStore::prove_own_keys`]'s answer.
pub struct ProvenMe {
    /// Your record as it may be used (S.me): exactly the proven keys.
    pub me_json: String,
    /// The device-wide list of accounts by identity key, to store again.
    pub accounts_json: String,
}

#[cfg(test)]
mod tests {
    use super::*;
    use cindrly_crypto::group::{public_key_b64, sign_public_key_b64};
    use p256::SecretKey;
    use rand_core::OsRng;

    #[test]
    fn a_store_opens_takes_a_state_and_round_trips_its_export() {
        let secret = SecretKey::random(&mut OsRng);
        let der = cindrly_crypto::identity::pkcs8_der(&secret);
        let mut ks = KeyStore::new("ua".into(), der.to_vec(), None).unwrap();
        let sign = p256::ecdsa::SigningKey::random(&mut OsRng);
        let me = serde_json::json!({ "id": "ua", "username": "ua", "publicKey": public_key_b64(&secret.public_key()),
                                     "signPublicKey": sign_public_key_b64(&sign) });
        ks.set_me(me.to_string()).unwrap();
        ks.set_servers(r#"[{"id":"s1","memberIds":["ua"],"channels":[{"id":"v","type":"voice"}]}]"#.into()).unwrap();
        let out: Value =
            serde_json::from_str(&ks.apply_state(r#"{"serverId":"s1","keyEpoch":0,"keys":[]}"#.into(), 1.0).unwrap())
                .unwrap();
        assert!(out.is_array());
        assert_eq!(ks.current_epoch("s1".into()), None);
        assert_eq!(
            ks.check_sdp("v".into(), "ub".into(), "offer".into(), "v=0".into(), "x".into(), 1.0).as_deref(),
            Some("lookup-failed")
        );
        let saved = ks.export_state();
        let again = KeyStore::new("ua".into(), der.to_vec(), Some(saved.clone())).unwrap();
        assert_eq!(again.export_state(), saved);
        assert!(KeyStore::new("ub".into(), der.to_vec(), Some(saved)).is_err(), "another account's state is refused");
        assert!(ks.hold_pq_seed(Some(vec![0; 3])).is_err());
        // ready(): driven to its end (no signing key here: the rotation can't be made, so it gives up).
        let mut kinds = vec![];
        for _ in 0..30 {
            let v: Value = serde_json::from_str(&ks.ready_next("s1".into(), 2.0)).unwrap();
            let k = v["step"]["kind"].as_str().unwrap().to_owned();
            if k == "rotate" {
                ks.ready_rotated("s1".into(), false, None, Some("rate_limited".into()), 2.0).unwrap();
            }
            kinds.push(k.clone());
            if k == "failed" || k == "done" {
                break;
            }
        }
        assert_eq!(kinds.last().map(String::as_str), Some("failed"), "{kinds:?}");
        assert!(ks.ready_rotated("s1".into(), true, None, None, 2.0).is_err(), "the run is over");
    }

    #[test]
    fn a_push_about_yourself_never_sets_your_keys() {
        let secret = SecretKey::random(&mut OsRng);
        let der = cindrly_crypto::identity::pkcs8_der(&secret);
        let mut ks = KeyStore::new("ua".into(), der.to_vec(), None).unwrap();
        let sign = p256::ecdsa::SigningKey::random(&mut OsRng);
        let pk = public_key_b64(&secret.public_key());
        let me = serde_json::json!({ "id": "ua", "publicKey": pk, "signPublicKey": sign_public_key_b64(&sign),
                                     "hasRecovery": true });
        ks.set_me(me.to_string()).unwrap();
        let other = SecretKey::random(&mut OsRng);
        let push =
            serde_json::json!({ "id": "ua", "username": "new", "publicKey": public_key_b64(&other.public_key()) });
        ks.own_update(push.to_string()).unwrap();
        assert_eq!(ks.km.me()["publicKey"], serde_json::json!(pk));
        assert_eq!(ks.km.me()["hasRecovery"], serde_json::json!(true));
        assert_eq!(ks.km.me()["username"], serde_json::json!("new"));
    }
}
