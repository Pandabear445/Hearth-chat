//! Milestone M2: the key manager (cindrly-keys) as the app sees it (flutter_rust_bridge: opaque handle, sync calls).
//! One [`KeyStore`] per signed-in account, held by Dart as an opaque handle. Everything crosses as plain data: records, key states and actions as JSON text (the
//! server's own shapes, so the app passes them through untouched), keys and seeds as bytes.
//!
//! The manager does no I/O. The app answers its lookups ahead of time ([`KeyStore::serve_user`],
//! [`KeyStore::serve_pq_key`]: what GET /users/:id and the post-quantum key lookups returned), and carries out the
//! actions it returns, in order (a JSON array; see `cindrly_keys::Action` for each `type`), reporting back with the
//! `*_done` / `*_failed` calls. It persists [`KeyStore::export_state`] (no secrets in it) and hands it back to
//! [`KeyStore::new`] on the next start.

use cindrly_crypto::safety::{self, PersonKeys};
use cindrly_keys::own::DeviceAccounts;
use cindrly_keys::pins::PqKeyRecord;
use cindrly_keys::records::{self, Json, UserRecord};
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

    // M4 (spec §8.3, §8.6): display queries and the KeyRunner's extra entry points. Package TRUST.

    /// The 12 groups of 5 digits of the safety number with `user_id`, from this device's proven own keys and their
    /// current record (yours with yourself). Err (the web's sentence) when own keys are not proven yet, when this
    /// device has no record of them, or when the server lists no key for them.
    #[frb(sync)]
    pub fn safety_number(&self, user_id: String) -> Result<Vec<String>, String> {
        let (e, s) = self.km.own_keys().ok_or_else(|| OWN_NOT_PROVEN.to_owned())?;
        let own = PersonKeys { public_key: e, sign_public_key: Some(s) };
        if user_id == self.km.my_id() {
            return Ok(safety::safety_number(&own, &own).to_vec());
        }
        let u = self.km.user(&user_id).ok_or_else(|| NO_RECORD.to_owned())?;
        if let Some(none) = no_safety_numbers_text(u, &user_id) {
            return Err(none);
        }
        let theirs = PersonKeys {
            public_key: str_of(u, "publicKey").unwrap_or_default(),
            sign_public_key: str_of(u, "signPublicKey"),
        };
        Ok(safety::safety_number(&own, &theirs).to_vec())
    }

    /// Everything the safety-number screen (S1) shows about `user_id`, decided here: the numbers, whether their key
    /// changed, whether you may vouch for them (app.js openSafetyNumber), and the notes it adds. Err as
    /// [`Self::safety_number`].
    #[frb(sync)]
    pub fn safety_view(&mut self, user_id: String, now_ms: f64) -> Result<SafetyView, String> {
        let groups = self.safety_number(user_id.clone())?;
        let me = self.km.my_id().to_owned();
        let me_awaiting = records::awaiting_verify(Some(self.km.me()));
        if user_id == me {
            let (public_key, sign_public_key) =
                self.km.own_keys().map(|(e, s)| (e.to_owned(), Some(s.to_owned()))).unwrap_or_default();
            return Ok(SafetyView {
                groups,
                changed: false,
                vouch: false,
                made_the_link: false,
                me_awaiting,
                public_key,
                sign_public_key,
            });
        }
        let u = self.km.user(&user_id).cloned().unwrap_or_default();
        let changed = self.km.key_changed(&u, now_ms);
        let awaiting = records::awaiting_verify(Some(&u));
        let made_the_link = awaiting && str_of(&u, "keysResetBy") == Some(me.as_str());
        let vouch = awaiting && !me_awaiting && !made_the_link;
        Ok(SafetyView {
            groups,
            changed,
            vouch,
            made_the_link,
            me_awaiting,
            public_key: str_of(&u, "publicKey").unwrap_or_default().to_owned(),
            sign_public_key: str_of(&u, "signPublicKey").map(str::to_owned),
        })
    }

    /// "Numbers match" for the keys the safety-number screen showed ([`SafetyView::public_key`] and
    /// [`SafetyView::sign_public_key`]), never for whatever record arrived while the person compared. Ok(false) when
    /// there was nothing to accept. Err([`KEYS_MOVED`]) when `user_id`'s record now lists other keys: nothing is
    /// accepted, and the screen shows the new numbers (with the key-changed warning) instead.
    #[frb(sync)]
    pub fn accept_shown(
        &mut self,
        user_id: String,
        public_key: String,
        sign_public_key: Option<String>,
        now_ms: f64,
    ) -> Result<bool, String> {
        let Some(u) = self.km.user(&user_id).cloned() else { return Ok(false) };
        if public_key.is_empty()
            || str_of(&u, "publicKey") != Some(public_key.as_str())
            || str_of(&u, "signPublicKey") != sign_public_key.as_deref().filter(|s| !s.is_empty())
        {
            return Err(KEYS_MOVED.to_owned());
        }
        Ok(self.km.accept_keys(&u, now_ms))
    }

    /// "Numbers match" on the safety-number screen for `user_id`'s current record (secure.js acceptKeys). False when
    /// there was nothing to accept. The servers you share with them should be maintained afterwards (app.js does).
    #[frb(sync)]
    pub fn accept_user(&mut self, user_id: String, now_ms: f64) -> bool {
        let Some(u) = self.km.user(&user_id).cloned() else { return false };
        self.km.accept_keys(&u, now_ms)
    }

    /// Their keys came from a reset without the recovery key and nobody vouched yet ("Not verified").
    #[frb(sync)]
    pub fn awaiting_verify(&self, user_id: String) -> bool {
        if user_id == self.km.my_id() {
            return records::awaiting_verify(Some(self.km.me()));
        }
        records::awaiting_verify(self.km.user(&user_id))
    }

    /// This device holds back the server key from `user_id` in `server_id` until they are verified.
    #[frb(sync)]
    pub fn held_back(&self, server_id: String, user_id: String) -> bool {
        self.km.held_back(&server_id, &user_id)
    }

    /// `user_id` is held (waiting for verification) in `server_id`.
    #[frb(sync)]
    pub fn is_held(&self, server_id: String, user_id: String) -> bool {
        self.km.is_held(&server_id, &user_id)
    }

    /// How this device stands with `user_id`'s keys (yourself: always Ok).
    #[frb(sync)]
    pub fn user_trust(&mut self, user_id: String, now_ms: f64) -> super::trust::UserTrust {
        use super::trust::UserTrust;
        if user_id == self.km.my_id() {
            return UserTrust::Ok;
        }
        let Some(u) = self.km.user(&user_id).cloned() else { return UserTrust::Unverified };
        if self.km.key_changed(&u, now_ms) {
            return UserTrust::KeyChanged;
        }
        if records::awaiting_verify(Some(&u)) {
            return UserTrust::AwaitingVerify;
        }
        match self.km.state.pins.pins.get(&user_id) {
            Some(p) if p.verified => UserTrust::Ok,
            _ => UserTrust::Unverified,
        }
    }

    /// Own safety (S10): whether this device proved your keys, your key fingerprint, how many people are pinned and
    /// who has a key change not accepted yet (among the people this session has records of).
    #[frb(sync)]
    pub fn trust_summary(&mut self, now_ms: f64) -> TrustSummary {
        let own = self.km.own_keys().map(|(e, s)| (e.to_owned(), s.to_owned()));
        let fingerprint =
            own.as_ref().map(|(e, s)| safety::key_fingerprint(&PersonKeys { public_key: e, sign_public_key: Some(s) }));
        let me = self.km.my_id().to_owned();
        let pins = &self.km.state.pins.pins;
        let pinned = pins.keys().filter(|id| **id != me).count() as u32;
        let verified = pins.iter().filter(|(id, p)| **id != me && p.verified).count() as u32;
        let ids: Vec<String> = pins.keys().filter(|id| **id != me).cloned().collect();
        let mut changed = vec![];
        for id in ids {
            let Some(u) = self.km.user(&id).cloned() else { continue };
            if self.km.key_changed(&u, now_ms) {
                changed.push(id);
            }
        }
        TrustSummary { own_proven: own.is_some(), fingerprint, pinned, verified, changed }
    }

    /// Takes this account's signing key (PKCS#8, as the secure store keeps it) for `me_json`, the start-up's record
    /// of you, after proving it here: your identity key must own the listed identity key and the signing key must sign
    /// for you (secure.js proveOwnKeys, C-9/C-10). Your record as it may be used (S.me) is set and returned.
    #[frb(sync)]
    pub fn adopt_signing_key(&mut self, me_json: String, sign_pkcs8: Vec<u8>) -> Result<String, String> {
        let me = object(&me_json)?;
        let key = cindrly_crypto::group::signing_key_from_pkcs8(&sign_pkcs8).map_err(|e| e.to_string())?;
        let spk = cindrly_crypto::group::sign_public_key_b64(&key);
        if str_of(&me, "signPublicKey").is_some_and(|s| s != spk) {
            return Err("own_key_mismatch".into());
        }
        let mut accounts = DeviceAccounts::default();
        let proven = self.km.adopt_new_signing_key(&me, &spk, key, &mut accounts).map_err(|e| match e {
            cindrly_keys::own::OwnKeyError::Mismatch => "own_key_mismatch".to_owned(),
            cindrly_keys::own::OwnKeyError::OtherAccount => "other_account".to_owned(),
        })?;
        self.km.set_me(proven.clone());
        Ok(Value::Object(proven).to_string())
    }

    /// The key for reading (and writing) what was written in `epoch` of `server_id`, if this device holds it. Group
    /// keys are session-only: never stored.
    #[frb(sync)]
    pub fn group_key(&self, server_id: String, epoch: u64) -> Option<Vec<u8>> {
        match self.km.group_key_for_reading(&server_id, epoch) {
            cindrly_keys::manager::Reading::Key(k) => Some(k.to_vec()),
            _ => None,
        }
    }

    /// The lookups the last calls needed and the app had not answered yet (GET /users/:id, the post-quantum key
    /// lookups), cleared by this call: fetch them, answer with [`Self::serve_user`] / [`Self::serve_pq_key`], then
    /// call again what needed them.
    #[frb(sync)]
    pub fn take_missing(&mut self) -> MissingLookups {
        MissingLookups {
            users: std::mem::take(&mut self.dir.missing_users).into_iter().collect(),
            pq: std::mem::take(&mut self.dir.missing_pq).into_iter().collect(),
        }
    }

    /// POST /users/pq-keys answered (`keys_json`: its `keys` object, by user id): whoever is not in it has no key
    /// listed.
    #[frb(sync)]
    pub fn serve_pq_batch(&mut self, keys_json: String) -> Result<(), String> {
        for (id, r) in object(&keys_json)? {
            if let Value::Object(_) = r {
                self.serve_pq_key(id, r.to_string())?;
            }
        }
        self.dir.batch_answered = true;
        Ok(())
    }

    /// A RefreshUsers action's answer (GET /users/:id): merged when it is the account asked for. False when the
    /// record answered for another account.
    #[frb(sync)]
    pub fn user_fetched(&mut self, user_id: String, user_json: String) -> Result<bool, String> {
        let u = object(&user_json)?;
        self.dir.users.insert(user_id.clone(), u.clone());
        Ok(self.km.user_fetched(&user_id, &u))
    }

    /// The servers whose member list includes `user_id` (to maintain after accepting their keys).
    #[frb(sync)]
    pub fn servers_with(&self, user_id: String) -> Vec<String> {
        self.km.servers_with(&user_id)
    }
}

/// The web's sentences for S1's errors.
const OWN_NOT_PROVEN: &str = "Your own keys haven\u{2019}t been checked on this device yet, so there are no safety \
                              numbers to compare. Reload the page.";
const NO_RECORD: &str = "Couldn\u{2019}t load their keys. Try again in a moment.";
/// [`KeyStore::accept_shown`]: their keys changed while the numbers were on screen.
pub const KEYS_MOVED: &str = "{name}\u{2019}s keys changed while you were comparing. Nothing was trusted: compare \
                              the new numbers before you continue.";

fn str_of<'a>(u: &'a Json, k: &str) -> Option<&'a str> {
    u.get(k).and_then(Value::as_str).filter(|s| !s.is_empty())
}

/// secure.js noSafetyNumbersText(user, name), with the name filled in by the app ({name}).
fn no_safety_numbers_text(u: &Json, _id: &str) -> Option<String> {
    if str_of(u, "publicKey").is_some() {
        return None;
    }
    Some(if u.get("deleted").is_some_and(|d| d.as_bool() == Some(true)) {
        "This account was deleted, so there are no safety numbers to compare.".to_owned()
    } else {
        "The server lists no security key for {name}, so there are no safety numbers to compare. Calls with them \
         stay blocked until it lists their key again."
            .to_owned()
    })
}

/// [`KeyStore::safety_view`]'s answer.
pub struct SafetyView {
    /// The 12 groups of 5 digits.
    pub groups: Vec<String>,
    /// Their keys are not the ones pinned: "Security key changed", "Numbers match — trust new key".
    pub changed: bool,
    /// They wait to be verified and you may vouch: "Numbers match — verify and share keys" (then POST
    /// /users/:id/keys/verify).
    pub vouch: bool,
    /// Their keys came from a reset link you made: someone else has to verify them.
    pub made_the_link: bool,
    /// You wait to be verified yourself.
    pub me_awaiting: bool,
    /// The identity key the numbers were worked out from (theirs; yours on your own page). "Numbers match" accepts
    /// these with [`KeyStore::accept_shown`] and a vouch sends this one, never a record that arrived later.
    pub public_key: String,
    /// The signing key the numbers were worked out from, if listed.
    pub sign_public_key: Option<String>,
}

/// [`KeyStore::trust_summary`]'s answer.
pub struct TrustSummary {
    pub own_proven: bool,
    /// Your key fingerprint (10 groups of 4 hex digits) when proven.
    pub fingerprint: Option<String>,
    pub pinned: u32,
    pub verified: u32,
    /// People whose key changed and isn't accepted.
    pub changed: Vec<String>,
}

/// [`KeyStore::take_missing`]'s answer.
pub struct MissingLookups {
    pub users: Vec<String>,
    pub pq: Vec<String>,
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

    fn person() -> (SecretKey, p256::ecdsa::SigningKey) {
        (SecretKey::random(&mut OsRng), p256::ecdsa::SigningKey::random(&mut OsRng))
    }

    fn record(id: &str, p: &(SecretKey, p256::ecdsa::SigningKey)) -> Value {
        serde_json::json!({ "id": id, "username": id, "publicKey": public_key_b64(&p.0.public_key()),
                            "signPublicKey": sign_public_key_b64(&p.1) })
    }

    #[test]
    fn safety_numbers_need_proven_own_keys_and_follow_key_changes() {
        use p256::pkcs8::EncodePrivateKey;
        let me = person();
        let der = cindrly_crypto::identity::pkcs8_der(&me.0);
        let mut ks = KeyStore::new("ua".into(), der.to_vec(), None).unwrap();
        let bob = person();
        ks.user_update(record("ub", &bob).to_string(), 1.0).unwrap();
        assert_eq!(ks.safety_number("ub".into()).unwrap_err(), OWN_NOT_PROVEN, "own keys not proven yet");
        assert!(!ks.trust_summary(1.0).own_proven);
        // A signing key that isn't the one listed is refused; the right one is proven here.
        let wrong = p256::ecdsa::SigningKey::random(&mut OsRng);
        let wrong_der = wrong.to_pkcs8_der().unwrap().as_bytes().to_vec();
        assert!(ks.adopt_signing_key(record("ua", &me).to_string(), wrong_der).is_err());
        let sign_der = me.1.to_pkcs8_der().unwrap().as_bytes().to_vec();
        ks.adopt_signing_key(record("ua", &me).to_string(), sign_der).unwrap();
        let groups = ks.safety_number("ub".into()).unwrap();
        assert_eq!(groups.len(), 12);
        assert!(groups.iter().all(|g| g.len() == 5 && g.chars().all(|c| c.is_ascii_digit())));
        // Bob's side gives the same numbers.
        let own = record("ua", &me);
        let theirs = record("ub", &bob);
        let k =
            |v: &Value| (v["publicKey"].as_str().unwrap().to_owned(), v["signPublicKey"].as_str().unwrap().to_owned());
        let (a, b) = (k(&own), k(&theirs));
        let want = safety::safety_number(
            &PersonKeys { public_key: &b.0, sign_public_key: Some(&b.1) },
            &PersonKeys { public_key: &a.0, sign_public_key: Some(&a.1) },
        );
        assert_eq!(groups, want.to_vec());
        let v = ks.safety_view("ub".into(), 1.0).unwrap();
        assert!(!v.changed && !v.vouch && !v.me_awaiting);
        assert_eq!(ks.user_trust("ub".into(), 1.0), crate::api::trust::UserTrust::Unverified);
        // Accepting pins them as verified.
        assert!(ks.accept_user("ub".into(), 2.0));
        assert_eq!(ks.user_trust("ub".into(), 2.0), crate::api::trust::UserTrust::Ok);
        // Their key changes: warned once, "Key changed" until accepted again.
        let mallory = person();
        let acts = ks.user_update(record("ub", &mallory).to_string(), 3.0).unwrap();
        assert!(acts.contains("keyWarning"), "{acts}");
        assert_eq!(ks.user_trust("ub".into(), 3.0), crate::api::trust::UserTrust::KeyChanged);
        assert!(ks.safety_view("ub".into(), 3.0).unwrap().changed);
        assert_eq!(ks.trust_summary(3.0).changed, vec!["ub".to_owned()]);
        assert!(ks.accept_user("ub".into(), 4.0));
        assert_eq!(ks.user_trust("ub".into(), 4.0), crate::api::trust::UserTrust::Ok);
        let sum = ks.trust_summary(4.0);
        assert!(sum.own_proven && sum.fingerprint.is_some() && sum.changed.is_empty());
        assert_eq!((sum.pinned, sum.verified), (1, 1));
        // Your own number, and someone this device has no record of.
        assert_eq!(ks.safety_number("ua".into()).unwrap().len(), 12);
        assert_eq!(ks.safety_number("uz".into()).unwrap_err(), NO_RECORD);
        assert_eq!(ks.user_trust("ua".into(), 4.0), crate::api::trust::UserTrust::Ok);
    }

    #[test]
    fn numbers_match_accepts_only_the_keys_that_were_shown() {
        use p256::pkcs8::EncodePrivateKey;
        let me = person();
        let der = cindrly_crypto::identity::pkcs8_der(&me.0);
        let mut ks = KeyStore::new("ua".into(), der.to_vec(), None).unwrap();
        ks.adopt_signing_key(record("ua", &me).to_string(), me.1.to_pkcs8_der().unwrap().as_bytes().to_vec()).unwrap();
        let bob = record("ub", &person());
        ks.user_update(bob.to_string(), 1.0).unwrap();
        let shown = ks.safety_view("ub".into(), 1.0).unwrap();
        assert_eq!(shown.public_key, bob["publicKey"].as_str().unwrap());
        assert_eq!(shown.sign_public_key.as_deref(), bob["signPublicKey"].as_str());
        let own = ks.safety_view("ua".into(), 1.0).unwrap();
        assert_eq!(own.public_key, record("ua", &me)["publicKey"].as_str().unwrap());
        // While the numbers are read out, the server swaps in another key.
        let mallory = record("ub", &person());
        ks.user_update(mallory.to_string(), 2.0).unwrap();
        let err = ks.accept_shown("ub".into(), shown.public_key.clone(), shown.sign_public_key.clone(), 3.0);
        assert_eq!(err.unwrap_err(), KEYS_MOVED);
        assert_ne!(ks.user_trust("ub".into(), 3.0), crate::api::trust::UserTrust::Ok, "nothing was accepted");
        // A signing key alone moving is refused too.
        let mut half = bob.clone();
        half["signPublicKey"] = mallory["signPublicKey"].clone();
        ks.user_update(half.to_string(), 4.0).unwrap();
        assert!(ks.accept_shown("ub".into(), shown.public_key.clone(), shown.sign_public_key.clone(), 4.0).is_err());
        // The new numbers, once shown, can be accepted.
        let again = ks.safety_view("ub".into(), 5.0).unwrap();
        assert!(ks.accept_shown("ub".into(), again.public_key, again.sign_public_key, 5.0).unwrap());
        assert_eq!(ks.user_trust("ub".into(), 5.0), crate::api::trust::UserTrust::Ok);
        assert_eq!(ks.accept_shown("uz".into(), "k".into(), None, 5.0), Ok(false), "no record");
        assert!(ks.accept_shown("ub".into(), String::new(), None, 5.0).is_err());
    }

    #[test]
    fn reset_keys_are_awaiting_verify_and_vouchable() {
        let me = person();
        let der = cindrly_crypto::identity::pkcs8_der(&me.0);
        let mut ks = KeyStore::new("ua".into(), der.to_vec(), None).unwrap();
        use p256::pkcs8::EncodePrivateKey;
        ks.adopt_signing_key(record("ua", &me).to_string(), me.1.to_pkcs8_der().unwrap().as_bytes().to_vec()).unwrap();
        let mut bob = record("ub", &person());
        bob["keysReset"] = Value::Bool(true);
        ks.user_update(bob.to_string(), 1.0).unwrap();
        assert!(ks.awaiting_verify("ub".into()));
        assert_eq!(ks.user_trust("ub".into(), 1.0), crate::api::trust::UserTrust::AwaitingVerify);
        assert!(ks.safety_view("ub".into(), 1.0).unwrap().vouch);
        ks.set_servers(r#"[{"id":"s1","memberIds":["ua","ub"],"channels":[]}]"#.into()).unwrap();
        assert!(ks.is_held("s1".into(), "ub".into()) && ks.held_back("s1".into(), "ub".into()));
        assert!(!ks.held_back("s1".into(), "ua".into()));
        assert_eq!(ks.servers_with("ub".into()), vec!["s1".to_owned()]);
        // A reset link this account made: someone else vouches.
        bob["keysResetBy"] = Value::String("ua".into());
        ks.user_update(bob.to_string(), 1.0).unwrap();
        let v = ks.safety_view("ub".into(), 1.0).unwrap();
        assert!(v.made_the_link && !v.vouch);
        // No key listed at all.
        ks.user_update(r#"{"id":"uc","publicKey":null}"#.into(), 1.0).unwrap();
        assert!(ks.safety_number("uc".into()).unwrap_err().contains("{name}"));
        ks.user_update(r#"{"id":"ud","publicKey":null,"deleted":true}"#.into(), 1.0).unwrap();
        assert!(ks.safety_number("ud".into()).unwrap_err().contains("deleted"));
        // Lookups: nothing asked yet; a batch answer marks the rest as having no key.
        let m = ks.take_missing();
        assert!(m.users.is_empty() && m.pq.is_empty());
        ks.serve_pq_batch("{}".into()).unwrap();
        assert!(ks.group_key("s1".into(), 1).is_none());
        assert!(ks.user_fetched("ue".into(), r#"{"id":"ue","username":"e"}"#.into()).unwrap());
    }
}
