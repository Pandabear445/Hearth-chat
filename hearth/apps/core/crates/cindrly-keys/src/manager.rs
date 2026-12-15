//! The key manager: secure.js's per-session state and decisions as a state machine. Each call takes an event (a
//! record from the server, a key state, an answer to a request this manager asked for) and returns what to do next
//! ([`Action`]s, or an answer). It does no I/O: the app fetches, posts and stores. Lookups secure.js makes in the
//! middle of a decision (GET /users/:id, GET /users/:id/pq-key) go through a [`Directory`] the app fills from what it
//! fetched; a lookup it can't answer counts as one that failed, exactly as in secure.js.
//!
//! Rule ids (A-1, F-5, ...) are those of POLICY.md, which cites the secure.js lines for each.

// Decisions take the event, the time and the app's lookups, so several take more than seven arguments.
#![allow(clippy::too_many_arguments)]

use crate::dm::{self, DmWrite, DmWriteRefused, MyPq};
use crate::own::{self, DeviceAccounts, OwnKeyError, PqInputs, PqNeed, PqPlan, ProveOutcome};
use crate::pins::{self, KeyContext, KeyRefusal, OfferedKey, PqKeyRecord, Trust, TrustedKey, Which};
use crate::records::{self, id_of, merge_user, str_of, truthy, Json, UserRecord};
use crate::state::{KeyBytes, Persisted, ServerKeyState, ServerKeys};
use cindrly_crypto::group::{self, PqKeyPair, PqPublicKey, Recipient, WrapFormat};
use cindrly_crypto::identity::owns_public_key;
use cindrly_crypto::sign::signs_for;
use cindrly_crypto::{channel, dm as cdm};
use p256::ecdsa::SigningKey;
use p256::SecretKey;
use serde::Serialize;
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};
use zeroize::Zeroizing;

/// secure.js LEAD_WAIT, SHARE_WAIT (ms): before stepping in for the member the server named.
pub const LEAD_WAIT_MS: f64 = 3000.0;
pub const SHARE_WAIT_MS: f64 = 1000.0;
/// secure.js holds: no rotation from here for a minute after the server said "not you, not now".
pub const HOLD_MS: f64 = 60_000.0;
/// secure.js WRAP_AT_ONCE: members wrapped for at once (only which warnings a failed batch still gives depends on it).
pub const WRAP_AT_ONCE: usize = 8;
/// Own copies per keys/self request (secure.js keepForMyself).
pub const KEEP_BATCH: usize = 100;
/// The news bot's account (secure.js NEWS_BOT_ID).
pub const NEWS_BOT_ID: &str = "newsbot00000000000001";
/// Errors after which secure.js stays quiet and waits (rotate_too_soon, rate_limited).
pub const LIMITED: [&str; 2] = ["rotate_too_soon", "rate_limited"];
/// app.js OWN_KEYS: your own keys, never taken from a record the server pushes (see [`KeyManager::own_update`]).
pub const OWN_KEYS: [&str; 4] = ["publicKey", "signPublicKey", "pqPublicKey", "pqSig"];

/// The app's answers to lookups secure.js makes while deciding (from what the app fetched). None: the lookup failed.
pub trait Directory {
    /// GET /users/:id: the server's record of that account.
    fn user(&mut self, id: &str) -> Option<Json>;
    /// The post-quantum key the server lists for that account. `batch`: asked while wrapping keys for several
    /// members, which secure.js asks of POST /users/pq-keys at once; the server's answer leaving someone out is an
    /// answer (give `Some(PqKeyRecord::default())`: they are left out of what is wrapped). Otherwise it is GET
    /// /users/:id/pq-key, where a 404 is a failed lookup. None: the lookup failed.
    fn pq_key(&mut self, id: &str, batch: bool) -> Option<PqKeyRecord>;
}

/// A directory with nothing in it: every lookup fails (for calls that don't look anything up).
pub struct NoLookups;
impl Directory for NoLookups {
    fn user(&mut self, _: &str) -> Option<Json> {
        None
    }
    fn pq_key(&mut self, _: &str, _: bool) -> Option<PqKeyRecord> {
        None
    }
}

/// A directory over maps the app filled, which also records what was asked for and wasn't there (to fetch, then
/// call again).
#[derive(Debug, Clone, Default)]
pub struct MapDirectory {
    pub users: BTreeMap<String, Json>,
    pub pq_keys: BTreeMap<String, PqKeyRecord>,
    pub missing_users: BTreeSet<String>,
    /// The batch request (POST /users/pq-keys) was answered: whoever isn't in `pq_keys` has no key listed.
    pub batch_answered: bool,
    pub missing_pq: BTreeSet<String>,
}
impl Directory for MapDirectory {
    fn user(&mut self, id: &str) -> Option<Json> {
        let r = self.users.get(id).cloned();
        if r.is_none() {
            self.missing_users.insert(id.to_owned());
        }
        r
    }
    fn pq_key(&mut self, id: &str, batch: bool) -> Option<PqKeyRecord> {
        let r = self.pq_keys.get(id).cloned().or_else(|| (batch && self.batch_answered).then(PqKeyRecord::default));
        if r.is_none() {
            self.missing_pq.insert(id.to_owned());
        }
        r
    }
}

/// A server or group chat as this device knows it (S.servers).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Server {
    pub id: String,
    pub member_ids: Vec<String>,
    /// Channel id -> whether it is a voice channel.
    pub channels: BTreeMap<String, bool>,
}

/// A DM as this device knows it (S.dms): its id and who the server says it is with.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Dm {
    pub id: String,
    pub user_id: Option<String>,
}

/// One server key wrapped for each member (POST /servers/:id/keys/rotate).
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct RotatePlan {
    pub epoch: u64,
    pub check: String,
    pub wraps: BTreeMap<String, String>,
    pub pubs: BTreeMap<String, String>,
    pub pqs: BTreeMap<String, Option<String>>,
    pub deferred: Vec<String>,
}

/// A key handed to members (POST /servers/:id/keys/share).
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct SharePlan {
    pub epoch: u64,
    pub wraps: BTreeMap<String, String>,
    pub pubs: BTreeMap<String, String>,
    pub pqs: BTreeMap<String, Option<String>>,
}

/// One request of a key job, in order. As JSON: the plan's fields and `"kind": "rotate" | "share"`.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub enum Step {
    /// Post the rotation; then call [`KeyManager::rotate_done`] or [`KeyManager::rotate_failed`] (and stop the job).
    Rotate(RotatePlan),
    /// Post the share; then call [`KeyManager::share_done`] (a failure stops the job).
    Share(SharePlan),
}

/// What the app should do, in order. As JSON: `{"type": "keyWarning", "userId": …}` and so on (camelCase).
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(tag = "type", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum Action {
    /// B-6: their keys changed and aren't accepted: warn once (secure.js onKeyWarning).
    KeyWarning { user_id: String },
    /// F-17: keys of this server arrived (`added`) or its held list changed (secure.js onKeysChanged).
    KeysChanged { server_id: String, added: bool, held_changed: bool },
    /// F-16: POST /servers/:id/keys/bad {epoch}.
    ReportBadKey { server_id: String, epoch: u64 },
    /// G-4: POST /servers/:id/keys/self {wraps}; on failure call [`KeyManager::keep_failed`].
    KeepForMyself { server_id: String, wraps: BTreeMap<u64, String> },
    /// H-8: run these requests one after the other (stop at the first failure), then call
    /// [`KeyManager::job_done`].
    Job { server_id: String, steps: Vec<Step> },
    /// H-6: call [`KeyManager::backup_fired`] after `delay_ms` plus a random part of `jitter_ms`.
    ScheduleBackup { server_id: String, delay_ms: f64, jitter_ms: f64 },
    /// I-8/I-10: call [`KeyManager::maintain`] again after `delay_ms`.
    ScheduleMaintain { server_id: String, delay_ms: f64 },
    /// I-8/I-10: fetch these records again (GET /users/:id) and give them to [`KeyManager::user_fetched`].
    RefreshUsers { ids: Vec<String> },
    /// D-5: the password is needed once for this reason (None: not any more).
    NeedPassword { why: Option<PqNeed> },
    /// D-6: the account just got its post-quantum key (secure.js onPqUpgraded).
    PqUpgraded,
    /// D-6: fetch this server's key state again (it waited for the seed).
    RefreshServer { server_id: String },
    /// D-6: DMs waiting for the seed can be opened now (secure.js onDmKeys(null)).
    DmKeysArrived,
    /// L-12: check and pin this person's listed post-quantum key soon (batched).
    CheckPqSoon { user_id: String },
}

/// Why someone's record couldn't be had (secure.js userWithKeys' failures).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LookupError {
    /// GET /users/:id failed.
    Failed,
    /// It answered with another account's record.
    WrongAccount,
}

impl LookupError {
    fn wrap_error(self) -> WrapError {
        match self {
            LookupError::Failed => WrapError::Lookup,
            LookupError::WrongAccount => WrapError::WrongAccount,
        }
    }
    fn dm_error(self) -> DmWriteRefused {
        match self {
            LookupError::Failed => DmWriteRefused::LookupFailed,
            LookupError::WrongAccount => DmWriteRefused::Untrusted,
        }
    }
}

/// Why a batch of wraps (rotation or share) wasn't made (secure.js wrapFor's errors, by `code`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WrapError {
    /// `untrusted`: the server answered a member's lookup with another account's record (secure.js wrongAccount).
    WrongAccount,
    /// A member's record couldn't be looked up.
    Lookup,
    /// A member has no identity key ("Missing encryption key for a member").
    MissingKey,
    /// `untrusted`: a member's key changed and isn't accepted.
    Untrusted(String),
    /// `own_key_mismatch`.
    OwnKeyMismatch,
    /// `need_password`.
    NeedPassword,
    /// Wrapping failed (a malformed key).
    Crypto,
}

impl WrapError {
    /// The error code secure.js throws with (None: a plain Error).
    pub fn code(&self) -> Option<&'static str> {
        match self {
            WrapError::Untrusted(_) | WrapError::WrongAccount => Some("untrusted"),
            WrapError::OwnKeyMismatch => Some("own_key_mismatch"),
            WrapError::NeedPassword => Some("need_password"),
            _ => None,
        }
    }
}

/// Why `ready` gives up (secure.js ready's error codes).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReadyError {
    /// J-1 `unverified`: held back here, and others are in the server.
    Unverified,
    /// J-3 `need_password`: the server key waits for this device's seed.
    NeedPassword,
    /// J-3 `rollback`.
    Rollback,
    /// J-3 `no-key`; `newcomer`: the key made for a newcomer is on its way.
    NoKey { newcomer: bool },
}

impl ReadyError {
    pub fn code(&self) -> &'static str {
        match self {
            ReadyError::Unverified => "unverified",
            ReadyError::NeedPassword => "need_password",
            ReadyError::Rollback => "rollback",
            ReadyError::NoKey { .. } => "no-key",
        }
    }
}

/// A group key for reading (K-1).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Reading<'a> {
    Key(&'a [u8; 32]),
    /// Not here: `pq` waits for this device's seed; `before`: older than a held key (it never arrives).
    Pending {
        pq: bool,
        before: bool,
    },
}

/// An opened channel message (secure.js openGroup's verdict; the payload filters are the renderer's).
#[derive(Debug, Clone, PartialEq)]
pub enum GroupOpened {
    Pending { pq: bool, before: bool },
    Error,
    Opened { payload: Value, verified: bool, key_note: Option<Trust> },
}

/// An opened DM (secure.js openDm's verdict).
#[derive(Debug, Clone, PartialEq)]
pub enum DmOpened {
    /// A d3 while this device has no seed.
    PendingPq,
    Error,
    Opened {
        payload: Value,
        legacy: bool,
        no_pq: bool,
        key_note: Option<Trust>,
    },
}

/// A new DM, encrypted (secure.js encryptDm).
#[derive(Debug, Clone, PartialEq)]
pub struct DmSealed {
    pub format: DmWrite,
    pub text: String,
}

/// M-5: why a call handshake is refused (secure.js checkSdp).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
pub enum SdpRefusal {
    NoKey,
    Deleted,
    KeyChanged,
    LookupFailed,
    BadSignature,
    NotInDm,
}

impl SdpRefusal {
    pub fn why(&self) -> &'static str {
        match self {
            SdpRefusal::NoKey => "no-key",
            SdpRefusal::Deleted => "deleted",
            SdpRefusal::KeyChanged => "key-changed",
            SdpRefusal::LookupFailed => "lookup-failed",
            SdpRefusal::BadSignature => "bad-signature",
            SdpRefusal::NotInDm => "not-in-dm",
        }
    }
}

/// M-2: a call this device knows.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CallRoom {
    Dm(String),
    Voice { server_id: String, channel_id: String },
}

/// The secrets this device holds for the account. Never serialized.
struct Secrets {
    identity: SecretKey,
    sign_key: Option<SigningKey>,
    /// Bumped whenever the signing key changes (secure.js compares the key object in ownKeysOk's cache).
    sign_gen: u64,
    pq_seed: Option<Zeroizing<[u8; 64]>>,
    pq: Option<PqKeyPair>,
}

/// A rotation posted and not answered yet.
struct Pending {
    epoch: u64,
    raw: Zeroizing<[u8; 32]>,
    deferred: Vec<String>,
}

/// What secure.js keeps in memory for a session (lost at sign-out: [`KeyManager::reset_session`]).
#[derive(Default)]
struct Session {
    me: Json,
    users: BTreeMap<String, Json>,
    servers: BTreeMap<String, Server>,
    dms: BTreeMap<String, Dm>,
    e2ee_since: f64,
    states: BTreeMap<String, ServerKeyState>,
    warned: BTreeSet<String>,
    reported: BTreeSet<(String, u64)>,
    rewrapped: BTreeSet<(String, u64)>,
    waiting_pq: BTreeSet<String>,
    busy: BTreeSet<String>,
    again: BTreeMap<String, bool>,
    backups: BTreeSet<String>,
    holds: BTreeMap<String, f64>,
    generation: BTreeMap<String, u64>,
    pending: BTreeMap<String, Pending>,
    /// ownKeysOk's cache: (listed e, listed s, signing key generation) -> proven or not.
    own_check: Option<(String, String, u64, bool)>,
    proven: Option<(String, String)>,
    pq_need: Option<PqNeed>,
    pq_evidence: bool,
    adopted: Option<String>,
    /// pqKeyOf's caches: (id, fp) -> the record fetched; (id, fp, identity key) -> the key that checked out.
    pq_fetched: BTreeMap<(String, String), PqKeyRecord>,
    pq_checked: BTreeMap<(String, String, String), String>,
}

/// The key manager for one signed-in account.
pub struct KeyManager {
    /// What is kept between runs (store [`Persisted::to_json`] after each call that changed it).
    pub state: Persisted,
    secrets: Secrets,
    s: Session,
}

fn obj(v: Value) -> Json {
    match v {
        Value::Object(o) => o,
        _ => Json::new(),
    }
}

impl KeyManager {
    /// A manager for `my_id`, with the identity key the password unlocked, and what was stored before (if any).
    pub fn new(my_id: &str, identity: SecretKey, stored: Option<Persisted>) -> KeyManager {
        let state = stored.filter(|p| p.my_id == my_id).unwrap_or_else(|| Persisted::new(my_id));
        let s = Session { me: obj(serde_json::json!({ "id": my_id })), ..Default::default() };
        KeyManager { state, secrets: Secrets { identity, sign_key: None, sign_gen: 0, pq_seed: None, pq: None }, s }
    }

    pub fn my_id(&self) -> &str {
        &self.state.my_id
    }

    /// N-1, secure.js reset(): forget the session (sign-out). Pins and the other stored records stay; group keys are
    /// session state in secure.js and go too.
    pub fn reset_session(&mut self) {
        let me = self.my_id().to_owned();
        self.s = Session::default();
        self.s.me = obj(serde_json::json!({ "id": me }));
        self.state.servers.clear();
        self.secrets.sign_key = None;
        self.secrets.sign_gen += 1;
    }

    // ---------------------------------------------------------------- what the app tells the manager

    /// S.me at start-up: your own record (only ever from proven keys for the key fields: see
    /// [`Self::prove_own_keys`]). Other fields (pqPublicKey, pqSig, hasRecovery, recoveryStale, keysReset) are taken
    /// as given. A record the server pushes later goes through [`Self::own_update`], never here.
    pub fn set_me(&mut self, me: Json) {
        self.s.me = me;
    }
    pub fn me(&self) -> &Json {
        &self.s.me
    }
    /// A-5, app.js setUser() for your own id: a record the server pushed about you (user:update, a member list). Your
    /// own keys are never taken from one: publicKey, signPublicKey, pqPublicKey and pqSig are dropped, the rest is
    /// merged into S.me (fields it leaves out stay, so the sticky marks hasRecovery, recoveryStale and keysReset
    /// are only changed by a push that names them), and your entry in S.users keeps the keys S.me has. A new
    /// post-quantum key of yours is taken only through a fetch checked with your proven signing key (ownPqChanged).
    pub fn own_update(&mut self, x: &Json) {
        let me = self.my_id().to_owned();
        if id_of(x) != me {
            return;
        }
        let mut rest = x.clone();
        for k in OWN_KEYS {
            rest.remove(k);
        }
        let mut for_users = rest.clone();
        for k in ["publicKey", "signPublicKey"] {
            for_users.insert(k.to_owned(), self.s.me.get(k).cloned().unwrap_or(Value::Null));
        }
        let merged = merge_user(self.s.users.get(&me), &for_users);
        self.s.users.insert(me, merged);
        self.s.me = merge_user(Some(&self.s.me), &rest);
    }
    /// A record of someone from a push or a list (app.js setUser/loadBootstrap): merged as secure.js mergeUser does.
    /// Your own record goes through [`Self::own_update`], as app.js setUser does.
    pub fn user_update(&mut self, x: &Json) {
        let id = id_of(x).to_owned();
        if id.is_empty() {
            return;
        }
        if id == self.my_id() {
            return self.own_update(x);
        }
        let merged = merge_user(self.s.users.get(&id), x);
        self.s.users.insert(id, merged);
    }
    /// A-4: the answer to GET /users/:id. Refused (false) when it is for another account.
    pub fn user_fetched(&mut self, id: &str, x: &Json) -> bool {
        if id_of(x) != id {
            return false;
        }
        let merged = merge_user(self.s.users.get(id), x);
        self.s.users.insert(id.to_owned(), merged);
        true
    }
    pub fn user(&self, id: &str) -> Option<&Json> {
        self.s.users.get(id)
    }
    /// The servers (and group chats) whose member list includes `id` (app.js maintains them after acceptKeys).
    pub fn servers_with(&self, id: &str) -> Vec<String> {
        self.s.servers.values().filter(|s| s.member_ids.iter().any(|m| m == id)).map(|s| s.id.clone()).collect()
    }
    pub fn set_servers(&mut self, servers: Vec<Server>) {
        self.s.servers = servers.into_iter().map(|s| (s.id.clone(), s)).collect();
    }
    pub fn set_dms(&mut self, dms: Vec<Dm>) {
        self.s.dms = dms.into_iter().map(|d| (d.id.clone(), d)).collect();
    }
    pub fn add_dm(&mut self, d: Dm) {
        self.s.dms.insert(d.id.clone(), d);
    }
    /// S.e2eeSince: when this device first heard the server switched on end-to-end encryption (K-3).
    pub fn set_e2ee_since(&mut self, t: f64) {
        self.s.e2ee_since = t;
    }
    /// S.pqSeed: the account's ML-KEM seed on this device (holdSeed; see [`Self::adopt_pq`] to take it up).
    pub fn hold_pq_seed(&mut self, seed: Option<[u8; 64]>) {
        self.secrets.pq = seed.as_ref().map(PqKeyPair::from_seed);
        self.secrets.pq_seed = seed.map(Zeroizing::new);
    }
    pub fn pq_seed(&self) -> Option<&[u8; 64]> {
        self.secrets.pq_seed.as_deref()
    }

    // ---------------------------------------------------------------- C: your own keys

    /// C-5..C-10, secure.js proveOwnKeys(): proves a start-up's record of you. On success the signing key is taken,
    /// the account remembered in `accounts`, and your record (with exactly the proven keys) returned for S.me.
    pub fn prove_own_keys(
        &mut self,
        me: &Json,
        enc_sign_private_key: Option<&str>,
        account: Option<&str>,
        accounts: &mut DeviceAccounts,
    ) -> Result<Option<Json>, OwnKeyError> {
        match own::prove_own_keys(me, enc_sign_private_key, account, &self.secrets.identity, accounts)? {
            ProveOutcome::NeedsSigningKey { .. } => Ok(None),
            ProveOutcome::Proven { e, s, sign_key } => Ok(Some(self.take_proven(me, e, s, sign_key, accounts))),
        }
    }

    /// C-9/C-10: after making and uploading a signing key for a record that had none.
    pub fn adopt_new_signing_key(
        &mut self,
        me: &Json,
        sign_public_key: &str,
        sign_key: SigningKey,
        accounts: &mut DeviceAccounts,
    ) -> Result<Json, OwnKeyError> {
        let e = me.get("publicKey").and_then(Value::as_str).unwrap_or_default().to_owned();
        if !owns_public_key(&self.secrets.identity, &e) {
            return Err(OwnKeyError::Mismatch);
        }
        match own::adopt_new_signing_key(id_of(me), &e, sign_public_key, sign_key)? {
            ProveOutcome::Proven { e, s, sign_key } => Ok(self.take_proven(me, e, s, sign_key, accounts)),
            ProveOutcome::NeedsSigningKey { .. } => Err(OwnKeyError::Mismatch),
        }
    }

    fn take_proven(&mut self, me: &Json, e: String, s: String, key: SigningKey, accounts: &mut DeviceAccounts) -> Json {
        self.secrets.sign_key = Some(key);
        self.secrets.sign_gen += 1;
        self.s.own_check = Some((e.clone(), s.clone(), self.secrets.sign_gen, true));
        self.s.proven = Some((e.clone(), s.clone()));
        accounts.remember(&e, id_of(me));
        let mut out = me.clone();
        out.insert("publicKey".into(), Value::String(e));
        out.insert("signPublicKey".into(), Value::String(s));
        out
    }

    /// C-2, secure.js ownKeysOk(): the keys your record lists are yours (proved again whenever they change).
    pub fn own_keys_ok(&mut self) -> bool {
        let e = str_of(&self.s.me, "publicKey").unwrap_or_default().to_owned();
        let s = str_of(&self.s.me, "signPublicKey").unwrap_or_default().to_owned();
        let sign_gen = self.secrets.sign_gen;
        if let Some((ce, cs, cg, ok)) = &self.s.own_check
            && *ce == e
            && *cs == s
            && *cg == sign_gen
        {
            return *ok;
        }
        let ok = match &self.secrets.sign_key {
            Some(k) if !e.is_empty() && !s.is_empty() => {
                owns_public_key(&self.secrets.identity, &e) && signs_for(&s, k, self.my_id())
            }
            _ => false,
        };
        if ok {
            self.s.proven = Some((e.clone(), s.clone()));
        }
        self.s.own_check = Some((e, s, sign_gen, ok));
        ok
    }

    /// C-3, secure.js ownKeys(): your keys as last proven (identity, signing).
    pub fn own_keys(&self) -> Option<(&str, &str)> {
        self.s.proven.as_ref().map(|(e, s)| (e.as_str(), s.as_str()))
    }

    // ---------------------------------------------------------------- B: people and trust

    fn proven_pair(&self) -> Option<(String, String)> {
        self.s.proven.clone()
    }

    /// B-1/B-2, secure.js userWithKeys(): your own record with the proven keys; someone else's from the cache when it
    /// lists a key or says deleted, else looked up (None: the lookup failed or answered for another account).
    pub fn user_with_keys(&mut self, id: &str, dir: &mut dyn Directory) -> Option<Json> {
        self.lookup_user(id, dir).ok()
    }

    /// [`Self::user_with_keys`], telling a failed lookup from an answer for another account (secure.js throws
    /// wrongAccount, code `untrusted`, for that).
    pub fn lookup_user(&mut self, id: &str, dir: &mut dyn Directory) -> Result<Json, LookupError> {
        if id == self.my_id() {
            let mut u = self.s.users.get(id).cloned().unwrap_or_default();
            for (k, v) in &self.s.me {
                u.insert(k.clone(), v.clone());
            }
            if let Some((e, s)) = &self.s.proven {
                u.insert("publicKey".into(), Value::String(e.clone()));
                u.insert("signPublicKey".into(), Value::String(s.clone()));
            }
            return Ok(u);
        }
        if let Some(u) = self.s.users.get(id)
            && (truthy(u.get("publicKey")) || truthy(u.get("deleted")))
        {
            return Ok(u.clone());
        }
        let x = dir.user(id).ok_or(LookupError::Failed)?;
        if !self.user_fetched(id, &x) {
            return Err(LookupError::WrongAccount);
        }
        self.s.users.get(id).cloned().ok_or(LookupError::Failed)
    }

    /// B-4, secure.js isHeld().
    pub fn is_held(&self, server_id: &str, id: &str) -> bool {
        if let Some(st) = self.s.states.get(server_id)
            && let Some(h) = &st.held
        {
            return h.iter().any(|x| x == id);
        }
        let u = if id == self.my_id() { Some(&self.s.me) } else { self.s.users.get(id) };
        records::awaiting_verify(u)
    }
    /// B-5, secure.js heldBack().
    pub fn held_back(&self, server_id: &str, id: &str) -> bool {
        id != self.my_id() && self.is_held(server_id, id)
    }
    /// H-10, secure.js mayMakeKey().
    pub fn may_make_key(&self, server: &Server) -> bool {
        let me = self.my_id();
        !self.is_held(&server.id, me) || server.member_ids.iter().all(|id| id == me)
    }

    /// B-6, secure.js trust(): whether someone's keys are the ones pinned (pinning them on first sight). A change
    /// warns once per person (pushed onto `out`).
    pub fn trust(&mut self, user: &Json, now: f64, out: &mut Vec<Action>) -> bool {
        let id = id_of(user).to_owned();
        if id == self.my_id() {
            return true;
        }
        let rec = UserRecord::from_json(user);
        let me = self.my_id().to_owned();
        let ok = !self.state.pins.check_pin(&me, &rec, now);
        if !ok && self.s.warned.insert(id.clone()) {
            out.push(Action::KeyWarning { user_id: id });
        }
        if ok {
            self.state.pins.note_pq_listed(&me, &rec);
        }
        ok
    }
    /// B-7, secure.js keyChanged().
    pub fn key_changed(&mut self, user: &Json, now: f64) -> bool {
        let me = self.my_id().to_owned();
        self.state.pins.key_changed(&me, &UserRecord::from_json(user), now)
    }
    /// B-8, secure.js keysChanged(): checkPins over a member list.
    pub fn keys_changed(&mut self, users: &[Json], now: f64) -> BTreeSet<String> {
        let me = self.my_id().to_owned();
        let recs: Vec<UserRecord> = users.iter().map(UserRecord::from_json).collect();
        self.state.pins.check_pins(&me, &recs, now)
    }
    /// B-9, secure.js acceptKeys(): after comparing safety numbers.
    pub fn accept_keys(&mut self, user: &Json, now: f64) -> bool {
        let ok = self.state.pins.accept_pin(&UserRecord::from_json(user), now);
        if ok {
            self.s.warned.remove(id_of(user));
            self.s.pq_checked.clear();
        }
        ok
    }
    /// B-10, secure.js keysOf().
    pub fn keys_of(&mut self, user: &Json, which: Which, at: f64, now: f64) -> Vec<TrustedKey> {
        let me = self.my_id().to_owned();
        let proven = self.proven_pair();
        self.state.pins.keys_of(
            &me,
            &UserRecord::from_json(user),
            which,
            at,
            now,
            proven.as_ref().map(|(e, s)| (e.as_str(), s.as_str())),
        )
    }

    // ---------------------------------------------------------------- D: your post-quantum key

    fn listed_pq_is_mine(&mut self) -> bool {
        let pq = str_of(&self.s.me, "pqPublicKey").map(str::to_owned);
        if pq.is_none() || !self.own_keys_ok() {
            return false;
        }
        let sig = self.s.me.get("pqSig").and_then(Value::as_str).map(str::to_owned);
        let proven = self.proven_pair();
        own::listed_pq_is_mine(
            proven.as_ref().map(|(e, s)| (e.as_str(), s.as_str())),
            self.my_id(),
            pq.as_deref(),
            sig.as_deref(),
        )
    }

    /// D-2, secure.js accountHasPq().
    pub fn account_has_pq(&self) -> bool {
        let me = self.my_id();
        self.s.pq_evidence
            || self.secrets.pq.is_some()
            || self.state.own_pq_pin.is_some()
            || truthy(self.s.me.get("pqPublicKey"))
            || self.s.users.get(me).is_some_and(|u| str_of(u, "pq").is_some())
            || self.state.any_dm_pq()
    }

    /// D-3, secure.js notePqEvidence().
    pub fn note_pq_evidence(&mut self, out: &mut Vec<Action>) {
        self.s.pq_evidence = true;
        if self.s.pq_need == Some(PqNeed::Upgrade) {
            self.need_password(Some(PqNeed::Seed), out);
        }
    }

    /// D-5, secure.js needPassword() (None: not needed any more).
    pub fn need_password(&mut self, why: Option<PqNeed>, out: &mut Vec<Action>) {
        if self.s.pq_need == why {
            return;
        }
        self.s.pq_need = why;
        out.push(Action::NeedPassword { why });
    }
    pub fn needed_password(&self) -> Option<PqNeed> {
        self.s.pq_need
    }

    /// D-4, secure.js myPqForWriting(): Ok(Some(your PQ key)), Ok(None) for a P-256-only account, or why nothing
    /// may be written for you.
    pub fn my_pq_for_writing(&mut self) -> Result<Option<String>, DmWriteRefused> {
        if !self.own_keys_ok() {
            return Err(DmWriteRefused::OwnKeyMismatch);
        }
        let listed = if self.listed_pq_is_mine() { str_of(&self.s.me, "pqPublicKey").map(str::to_owned) } else { None };
        let mine = self.secrets.pq.as_ref().map(|p| p.public_key().to_b64());
        if let (Some(l), Some(m)) = (&listed, &mine)
            && l == m
        {
            let fp = PqPublicKey::from_b64(l).map(|k| k.fingerprint()).ok();
            if fp.is_some() {
                self.state.own_pq_pin = fp;
            }
            return Ok(Some(l.clone()));
        }
        if !self.account_has_pq() {
            return Ok(None);
        }
        Err(DmWriteRefused::NeedPassword)
    }

    /// D-6, secure.js adoptPq(): take up a seed whose public key is published (signed by you).
    pub fn adopt_pq(&mut self, seed: [u8; 64], fresh: bool) -> Vec<Action> {
        let mut out = vec![];
        let pair = PqKeyPair::from_seed(&seed);
        let mine = pair.public_key().to_b64();
        let changed = self.s.adopted.as_deref() != Some(mine.as_str());
        self.s.adopted = Some(mine);
        self.state.own_pq_pin = Some(pair.public_key().fingerprint());
        self.hold_pq_seed(Some(seed));
        if self.s.pq_need.is_some() {
            self.s.pq_need = None;
            out.push(Action::NeedPassword { why: None });
        }
        if fresh {
            out.push(Action::PqUpgraded);
        }
        if !changed {
            return out;
        }
        for sid in std::mem::take(&mut self.s.waiting_pq) {
            out.push(Action::RefreshServer { server_id: sid });
        }
        out.push(Action::DmKeysArrived);
        out
    }

    /// D-7, secure.js ensurePqKey()'s decision. `password`: Some(the envelope's seed) when the password was just
    /// entered. `stored`: a seed stored on this device by another session.
    pub fn ensure_pq_plan(&mut self, password: Option<Option<&[u8; 64]>>, stored: Option<&[u8; 64]>) -> PqPlan {
        let ready = self.secrets.sign_key.is_some() && self.own_keys_ok();
        let listed_mine =
            if ready && self.listed_pq_is_mine() { str_of(&self.s.me, "pqPublicKey").map(str::to_owned) } else { None };
        let listed_any = truthy(self.s.me.get("pqPublicKey"));
        let device = self.secrets.pq_seed.as_deref().copied();
        let has = self.account_has_pq();
        own::ensure_pq_plan(&PqInputs {
            ready,
            listed_mine: listed_mine.as_deref(),
            listed_any,
            password,
            device: device.as_ref(),
            stored,
            account_has_pq: has,
        })
    }

    // ---------------------------------------------------------------- E: others' post-quantum keys

    /// E-1..E-4, secure.js pqKeyOf(): the checked post-quantum key to write to someone with, None for P-256, or why
    /// nothing may be written to them.
    pub fn pq_key_of(
        &mut self,
        user: &Json,
        now: f64,
        dir: &mut dyn Directory,
        batch: bool,
    ) -> Result<Option<String>, WrapError> {
        let id = id_of(user).to_owned();
        if id == self.my_id() {
            return self.my_pq_for_writing().map_err(|e| match e {
                DmWriteRefused::OwnKeyMismatch => WrapError::OwnKeyMismatch,
                _ => WrapError::NeedPassword,
            });
        }
        let rec = UserRecord::from_json(user);
        let Some(fp) = rec.pq.clone().filter(|f| !f.is_empty()) else {
            if self.state.pins.pinned_pq(&rec) {
                return Err(WrapError::Untrusted(id));
            }
            return Ok(None);
        };
        let k = (id.clone(), fp.clone());
        if !self.s.pq_fetched.contains_key(&k) {
            let r = dir.pq_key(&id, batch).ok_or(WrapError::Lookup)?;
            self.s.pq_fetched.insert(k.clone(), r);
        }
        let ck = (id.clone(), fp.clone(), rec.public_key.raw().unwrap_or_default().to_owned());
        let checked = match self.s.pq_checked.get(&ck) {
            Some(pq) => Some(pq.clone()),
            None => {
                let r = self.s.pq_fetched.get(&k).cloned().unwrap_or_default();
                let me = self.my_id().to_owned();
                let got = pins::check_pq_key(&mut self.state.pins, &me, &rec, &fp, &r, now).map(|p| p.to_b64());
                if let Some(pq) = &got {
                    self.s.pq_checked.insert(ck.clone(), pq.clone());
                }
                got
            }
        };
        let Some(pq) = checked else {
            self.s.pq_checked.remove(&ck);
            self.s.pq_fetched.remove(&k);
            return Err(WrapError::Untrusted(id));
        };
        let me = self.my_id().to_owned();
        self.state.pins.pin_pq(&me, &rec, &fp);
        Ok(Some(pq))
    }

    // ---------------------------------------------------------------- F: group keys

    fn keys_for(&self, server_id: &str) -> Option<&ServerKeys> {
        self.state.servers.get(server_id)
    }
    fn held_set(&self, server_id: &str) -> BTreeSet<u64> {
        self.keys_for(server_id).map_or(BTreeSet::new(), |k| k.keys.keys().copied().collect())
    }
    /// The epochs held for a server (secure.js heldEpochs).
    pub fn held_epochs(&self, server_id: &str) -> Vec<u64> {
        self.held_set(server_id).into_iter().collect()
    }
    pub fn state_of(&self, server_id: &str) -> Option<&ServerKeyState> {
        self.s.states.get(server_id)
    }
    fn read_only(&self, server_id: &str) -> BTreeSet<u64> {
        self.keys_for(server_id).map_or(BTreeSet::new(), |k| k.read_only.clone())
    }
    /// F-1, secure.js rolledBack().
    pub fn rolled_back(&self, server_id: &str) -> bool {
        let Some(st) = self.s.states.get(server_id) else { return false };
        if let Some(bad) = st.key_epoch_bad {
            // (secure.js compares the raw value: -1 or 2.5 below an epoch held is a rollback.)
            return self.held_set(server_id).last().is_some_and(|m| bad < *m as f64);
        }
        pins::rolled_back(
            &pins::KeyState { key_epoch: st.key_epoch, needs_rotation: st.needs_rotation },
            &self.held_set(server_id),
        )
    }
    /// F-2, secure.js currentKey(): the epoch and key to write with.
    pub fn current_key(&self, server_id: &str) -> Option<(u64, &[u8; 32])> {
        let st = self.s.states.get(server_id)?;
        if st.key_epoch_bad.is_some() {
            return None;
        }
        let e = pins::current_epoch(
            &pins::KeyState { key_epoch: st.key_epoch, needs_rotation: st.needs_rotation },
            &self.held_set(server_id),
            &self.read_only(server_id),
        )?;
        self.keys_for(server_id).and_then(|k| k.keys.get(&e)).map(|k| (e, &*k.0))
    }
    /// K-4: bumps whenever keys of this server arrive (retry a decrypt that raced one).
    pub fn generation(&self, server_id: &str) -> u64 {
        self.s.generation.get(server_id).copied().unwrap_or(0)
    }
    /// Whether this server's key waits for this device's seed (secure.js waitingForPq).
    pub fn waiting_for_pq(&self, server_id: &str) -> bool {
        self.s.waiting_pq.contains(server_id)
    }

    /// F-3..F-17, secure.js applyState(): a server's key state from the server.
    pub fn apply_state(&mut self, st: ServerKeyState, now: f64, dir: &mut dyn Directory) -> Vec<Action> {
        let mut out = vec![];
        let sid = st.server_id.clone();
        let held_changed = self.s.states.get(&sid).map_or(String::new(), |o| o.held_key()) != st.held_key();
        self.s.states.insert(sid.clone(), st.clone());
        self.state.servers.entry(sid.clone()).or_default();
        let member_ids = self.s.servers.get(&sid).map(|s| s.member_ids.clone());
        let mut added = false;
        let mut fresh: Vec<(u64, bool)> = vec![];
        // canWriteForMyself, and the key copies are locked with.
        let can_keep = self.my_pq_for_writing().is_ok();
        let lock_pq = if can_keep { self.my_pq_for_writing().ok().flatten() } else { None };
        let stale = truthy(self.s.me.get("hasRecovery")) && truthy(self.s.me.get("recoveryStale"));
        let me = self.my_id().to_owned();
        let ks = pins::KeyState { key_epoch: st.key_epoch, needs_rotation: st.needs_rotation };
        for k in &st.keys {
            let current = k.epoch == st.key_epoch;
            let tag = (sid.clone(), k.epoch);
            let held = self.keys_for(&sid).is_some_and(|x| x.keys.contains_key(&k.epoch));
            let ro = self.read_only(&sid).contains(&k.epoch);
            if held && !(current && ro) {
                continue;
            }
            match self.accept_one(&sid, &ks, k, member_ids.as_deref(), now, dir, &mut out) {
                Ok(acc) => {
                    let w1 = acc.key.format == WrapFormat::W1;
                    let own = k.wrapper_id == me;
                    let entry = self.state.servers.entry(sid.clone()).or_default();
                    entry.keys.insert(k.epoch, KeyBytes(acc.key.raw.clone()));
                    if acc.read_only {
                        entry.read_only.insert(k.epoch);
                    } else {
                        entry.read_only.remove(&k.epoch);
                    }
                    added = true;
                    *self.s.generation.entry(sid.clone()).or_default() += 1;
                    if !w1 {
                        self.note_pq_evidence(&mut out);
                    }
                    if pins::keep_for_myself(&acc, own, can_keep, lock_pq.is_some(), stale) {
                        fresh.push((k.epoch, w1));
                    }
                }
                Err(KeyRefusal::NoPq) => {
                    self.s.waiting_pq.insert(sid.clone());
                    self.note_pq_evidence(&mut out);
                }
                Err(refusal) => {
                    let offered = OfferedKey {
                        epoch: k.epoch,
                        wrapped: &k.wrapped,
                        wrapper_id: &k.wrapper_id,
                        check: &k.check,
                        created_at: k.created_at,
                    };
                    if refusal.report_bad(&offered, &ks) && self.s.reported.insert(tag) {
                        out.push(Action::ReportBadKey { server_id: sid.clone(), epoch: k.epoch });
                    }
                }
            }
        }
        if !fresh.is_empty() {
            let entry = self.state.servers.entry(sid.clone()).or_default();
            entry.to_keep.extend(fresh.iter().copied());
        }
        // Copies still to store back (this time's, and any a failed or interrupted earlier attempt left).
        let todo: Vec<u64> = self.keys_for(&sid).map_or(vec![], |k| k.to_keep.keys().copied().collect());
        if !todo.is_empty() {
            out.extend(self.keep_for_myself(&sid, &todo));
        }
        out.push(Action::KeysChanged { server_id: sid.clone(), added, held_changed });
        out.extend(self.maintain(&sid, false, now, dir));
        out
    }

    fn accept_one(
        &mut self,
        sid: &str,
        ks: &pins::KeyState,
        k: &crate::state::OfferedKeyOwned,
        member_ids: Option<&[String]>,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<pins::AcceptedKey, KeyRefusal> {
        let me = self.my_id().to_owned();
        let current = k.epoch == ks.key_epoch;
        // F-5..F-7 before any lookup, in secure.js's order.
        if k.epoch > ks.key_epoch {
            return Err(KeyRefusal::UntrustedSharer);
        }
        let own = k.wrapper_id == me;
        if current
            && !ks.needs_rotation
            && !own
            && let Some(m) = member_ids
            && !m.contains(&k.wrapper_id)
        {
            return Err(KeyRefusal::UntrustedSharer);
        }
        let own_ok = own && self.own_keys_ok();
        if own && !own_ok {
            return Err(KeyRefusal::UntrustedSharer);
        }
        // F-8: the wrapper's record (your own: S.me).
        let wrapper = if own {
            self.s.me.clone()
        } else {
            match self.user_with_keys(&k.wrapper_id, dir) {
                Some(u) => u,
                None => return Err(KeyRefusal::Failed(cindrly_crypto::Error::Invalid("lookup failed"))),
            }
        };
        if !own {
            self.trust(&wrapper, now, out);
        }
        let proven = self.proven_pair();
        let my_pub = proven
            .as_ref()
            .map(|(e, _)| e.clone())
            .or_else(|| self.s.me.get("publicKey").and_then(Value::as_str).map(str::to_owned))
            .unwrap_or_default();
        let cx = KeyContext {
            server_id: sid,
            my_id: &me,
            state: ks,
            member_ids,
            own_keys_ok: own_ok || !own,
            proven: proven.as_ref().map(|(e, s)| (e.as_str(), s.as_str())),
            now,
        };
        let offered = OfferedKey {
            epoch: k.epoch,
            wrapped: &k.wrapped,
            wrapper_id: &k.wrapper_id,
            check: &k.check,
            created_at: k.created_at,
        };
        let recipient = Recipient {
            id: &me,
            secret: &self.secrets.identity,
            public_key_b64: &my_pub,
            pq: self.secrets.pq.as_ref(),
        };
        let wrapper_rec = UserRecord::from_json(&wrapper);
        pins::accept_group_key(&mut self.state.pins, &cx, &offered, &wrapper_rec, |pubs| {
            group::unwrap_group_key(&k.wrapped, sid, k.epoch, &recipient, &k.wrapper_id, pubs)
        })
    }

    /// G-1..G-4, secure.js keepForMyself(): copies of keys someone else handed over, wrapped again to yourself.
    fn keep_for_myself(&mut self, sid: &str, epochs: &[u64]) -> Vec<Action> {
        let todo: Vec<u64> =
            epochs.iter().copied().filter(|e| !self.s.rewrapped.contains(&(sid.to_owned(), *e))).collect();
        if todo.is_empty() || self.secrets.sign_key.is_none() || !truthy(self.s.me.get("publicKey")) {
            return vec![];
        }
        for e in &todo {
            self.s.rewrapped.insert((sid.to_owned(), *e));
        }
        let fail = |m: &mut Self| {
            for e in &todo {
                m.s.rewrapped.remove(&(sid.to_owned(), *e));
            }
            vec![]
        };
        if !self.own_keys_ok() {
            return fail(self);
        }
        let Some((pub_, _)) = self.proven_pair() else { return fail(self) };
        let recipient_pq = match self.my_pq_for_writing() {
            Ok(p) => p,
            Err(_) => return fail(self),
        };
        let stale = truthy(self.s.me.get("hasRecovery")) && truthy(self.s.me.get("recoveryStale"));
        let pq_key = recipient_pq.as_deref().and_then(|p| PqPublicKey::from_b64(p).ok());
        let me = self.my_id().to_owned();
        let mut out = vec![];
        let mut keep = vec![];
        for e in &todo {
            let Some(kb) = self.keys_for(sid).and_then(|k| k.keys.get(e)) else { continue };
            let w1 = self.keys_for(sid).and_then(|k| k.to_keep.get(e)).copied().unwrap_or(false);
            if w1 && recipient_pq.is_some() && stale {
                continue;
            }
            keep.push((*e, kb.clone()));
        }
        for batch in keep.chunks(KEEP_BATCH) {
            let mut wraps = BTreeMap::new();
            for (e, kb) in batch {
                let w = group::Wrap {
                    raw: &kb.0,
                    server_id: sid,
                    epoch: *e,
                    recipient_id: &me,
                    recipient_pub: &pub_,
                    recipient_pq: pq_key.as_ref(),
                    wrapper_id: &me,
                    sign_key: self.secrets.sign_key.as_ref().expect("checked above"),
                };
                match group::wrap_group_key(&w) {
                    Ok(x) => {
                        wraps.insert(*e, x);
                    }
                    Err(_) => return fail(self),
                }
            }
            if self.s.me.get("publicKey").and_then(Value::as_str) != Some(pub_.as_str()) {
                return fail(self);
            }
            out.push(Action::KeepForMyself { server_id: sid.to_owned(), wraps });
        }
        out
    }

    /// G-4: the copies were stored (POST keys/self answered).
    pub fn keep_done(&mut self, server_id: &str, epochs: &[u64]) {
        if let Some(k) = self.state.servers.get_mut(server_id) {
            for e in epochs {
                k.to_keep.remove(e);
            }
        }
    }
    /// G-5: storing them failed: tried again at the next key state.
    pub fn keep_failed(&mut self, server_id: &str, epochs: &[u64]) {
        for e in epochs {
            self.s.rewrapped.remove(&(server_id.to_owned(), *e));
        }
    }

    // ---------------------------------------------------------------- H/I: maintain, rotate, share

    fn holding(&self, sid: &str, now: f64) -> bool {
        self.s.holds.get(sid).is_some_and(|t| *t > now)
    }

    /// H-1..H-11, secure.js maintain(): rotate if needed, hand the current key (and owed older ones) out.
    pub fn maintain(&mut self, sid: &str, late: bool, now: f64, dir: &mut dyn Directory) -> Vec<Action> {
        let mut out = vec![];
        let Some(st) = self.s.states.get(sid).cloned() else { return out };
        if self.s.busy.contains(sid) {
            let prev = self.s.again.get(sid).copied().unwrap_or(false);
            self.s.again.insert(sid.to_owned(), late || prev);
            return out;
        }
        let Some(server) = self.s.servers.get(sid).cloned() else { return out };
        let me = self.my_id().to_owned();
        let wait_for_lead = !late && st.key_lead.as_deref().is_some_and(|l| l != me);
        let rotate_due = Self::rotation_asked(&st) && !self.holding(sid, now) && self.may_make_key(&server);
        let share_with: Vec<String> =
            st.missing.iter().filter(|id| **id != me && !self.held_back(sid, id)).cloned().collect();
        let share_due =
            !rotate_due && !self.is_held(sid, &me) && !share_with.is_empty() && self.current_key(sid).is_some();
        if wait_for_lead && (rotate_due || share_due) {
            out.extend(self.back_up(sid, if rotate_due { LEAD_WAIT_MS } else { SHARE_WAIT_MS }));
        }
        let needs_rotate = rotate_due && !wait_for_lead;
        let needs_share = share_due && !wait_for_lead;
        let ro = self.read_only(sid);
        let owed: Vec<(u64, Vec<String>)> = if self.is_held(sid, &me) {
            vec![]
        } else {
            st.owed
                .iter()
                .map(|(e, ids)| {
                    let ids: Vec<String> = ids
                        .iter()
                        .filter(|id| **id != me && !self.held_back(sid, id) && self.state.deferred_here(sid, *e, id))
                        .cloned()
                        .collect();
                    (*e, ids)
                })
                .filter(|(e, ids)| {
                    self.keys_for(sid).is_some_and(|k| k.keys.contains_key(e)) && !ids.is_empty() && !ro.contains(e)
                })
                .collect()
        };
        if !needs_rotate && !needs_share && owed.is_empty() {
            return out;
        }
        self.s.busy.insert(sid.to_owned());
        let mut steps = vec![];
        let ok = 'job: {
            if needs_rotate {
                match self.rotate_plan(sid, now, dir, &mut out) {
                    Ok(Some(p)) => steps.push(Step::Rotate(p)),
                    Ok(None) => {}
                    Err(_) => break 'job false,
                }
            } else if needs_share {
                let ck = self.current_key(sid).map(|(e, k)| (e, *k));
                match self.share_plan(sid, &share_with, ck, now, dir, &mut out) {
                    Ok(Some(p)) => steps.push(Step::Share(p)),
                    Ok(None) => {}
                    Err(_) => break 'job false,
                }
            }
            for (e, ids) in &owed {
                let raw = self.keys_for(sid).and_then(|k| k.keys.get(e)).map(|k| *k.0);
                match self.share_plan(sid, ids, raw.map(|r| (*e, r)), now, dir, &mut out) {
                    Ok(Some(p)) => steps.push(Step::Share(p)),
                    Ok(None) => {}
                    Err(_) => break 'job false,
                }
            }
            true
        };
        let _ = ok;
        if steps.is_empty() {
            // Nothing to send (or the first step failed): done at once.
            out.extend(self.job_done(sid, now, dir));
            return out;
        }
        out.push(Action::Job { server_id: sid.to_owned(), steps });
        out
    }

    /// secure.js `st.needsRotation || !st.keyEpoch`, except that a keyEpoch that isn't a valid epoch never asks for
    /// one (secure.js would rotate to keyEpoch + 1 = 0 for -1; F-1: it reads as a rollback or "no key" instead).
    fn rotation_asked(st: &ServerKeyState) -> bool {
        st.key_epoch_bad.is_none() && (st.needs_rotation || st.key_epoch == 0)
    }

    /// H-6, secure.js backUp().
    fn back_up(&mut self, sid: &str, wait: f64) -> Vec<Action> {
        if self.s.backups.contains(sid) {
            return vec![];
        }
        let named: Vec<String> =
            self.s.states.get(sid).map_or(vec![], |st| st.key_backups.iter().take(2).cloned().collect());
        let rank = named.iter().position(|x| x == self.my_id()).map_or(0, |p| p + 1);
        let (delay_ms, jitter_ms) =
            if rank > 0 { (wait * rank as f64, 0.0) } else { (wait * (named.len() + 1) as f64, 2000.0) };
        self.s.backups.insert(sid.to_owned());
        vec![Action::ScheduleBackup { server_id: sid.to_owned(), delay_ms, jitter_ms }]
    }

    /// H-6: the backup timer fired.
    pub fn backup_fired(&mut self, sid: &str, now: f64, dir: &mut dyn Directory) -> Vec<Action> {
        self.s.backups.remove(sid);
        self.maintain(sid, true, now, dir)
    }

    /// H-1: a job (or ready's rotation) is over: look again if a state came in meanwhile.
    pub fn job_done(&mut self, sid: &str, now: f64, dir: &mut dyn Directory) -> Vec<Action> {
        self.s.busy.remove(sid);
        self.s.pending.remove(sid);
        match self.s.again.remove(sid) {
            Some(late) => self.maintain(sid, late, now, dir),
            None => vec![],
        }
    }

    /// I-1..I-6, secure.js wrapFor(): a key wrapped for each of `user_ids` (yourself included when listed).
    #[allow(clippy::type_complexity)]
    fn wrap_for(
        &mut self,
        sid: &str,
        epoch: u64,
        raw: &[u8; 32],
        user_ids: &[String],
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<
        (BTreeMap<String, String>, BTreeMap<String, String>, BTreeMap<String, Option<String>>, Vec<String>),
        WrapError,
    > {
        let me = self.my_id().to_owned();
        // Every record first (a failed lookup fails the batch).
        let mut users = vec![];
        for uid in user_ids {
            let u = if *uid == me { Ok(self.s.me.clone()) } else { self.lookup_user(uid, dir) };
            users.push(u.map_err(LookupError::wrap_error)?);
        }
        let mut first_err: Option<WrapError> = None;
        let mut wraps = BTreeMap::new();
        let mut pubs = BTreeMap::new();
        let mut pqs = BTreeMap::new();
        let mut deferred = vec![];
        for (i, u) in users.iter().enumerate() {
            // (After a failure secure.js starts no more members, but the first WRAP_AT_ONCE start together.)
            if first_err.is_some() && i >= WRAP_AT_ONCE {
                break;
            }
            let r = self.wrap_one(sid, epoch, raw, u, now, dir, out);
            match r {
                Ok(Some((uid, w, pub_, pq))) => {
                    if uid != me {
                        pqs.insert(uid.clone(), pq);
                    }
                    wraps.insert(uid.clone(), w);
                    pubs.insert(uid, pub_);
                }
                Ok(None) => deferred.push(id_of(u).to_owned()),
                Err(e) => {
                    if first_err.is_none() {
                        first_err = Some(e);
                    }
                }
            }
        }
        if let Some(e) = first_err {
            return Err(e);
        }
        if let Some(p) = pubs.get(&me)
            && self.s.me.get("publicKey").and_then(Value::as_str) != Some(p.as_str())
        {
            return Err(WrapError::OwnKeyMismatch);
        }
        Ok((wraps, pubs, pqs, deferred))
    }

    /// One member of wrapFor: Ok(None) when they are deferred (their PQ key doesn't check out).
    #[allow(clippy::type_complexity)]
    fn wrap_one(
        &mut self,
        sid: &str,
        epoch: u64,
        raw: &[u8; 32],
        u: &Json,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<Option<(String, String, String, Option<String>)>, WrapError> {
        let me = self.my_id().to_owned();
        let uid = id_of(u).to_owned();
        if !truthy(u.get("publicKey")) {
            return Err(WrapError::MissingKey);
        }
        if !self.trust(u, now, out) {
            return Err(WrapError::Untrusted(uid));
        }
        let own = uid == me;
        if own && !self.own_keys_ok() {
            return Err(WrapError::OwnKeyMismatch);
        }
        let recipient_pub = if own {
            self.proven_pair().map(|(e, _)| e).ok_or(WrapError::OwnKeyMismatch)?
        } else {
            u.get("publicKey").and_then(Value::as_str).unwrap_or_default().to_owned()
        };
        let pq = match self.pq_key_of(u, now, dir, true) {
            Ok(p) => p,
            Err(WrapError::Untrusted(_)) if !own => return Ok(None),
            Err(e) => return Err(e),
        };
        let pq_key = match &pq {
            Some(p) => Some(PqPublicKey::from_b64(p).map_err(|_| WrapError::Crypto)?),
            None => None,
        };
        let sign_key = self.secrets.sign_key.as_ref().ok_or(WrapError::OwnKeyMismatch)?;
        let w = group::wrap_group_key(&group::Wrap {
            raw,
            server_id: sid,
            epoch,
            recipient_id: &uid,
            recipient_pub: &recipient_pub,
            recipient_pq: pq_key.as_ref(),
            wrapper_id: &me,
            sign_key,
        })
        .map_err(|_| WrapError::Crypto)?;
        let fp = if pq.is_some() { str_of(u, "pq").map(str::to_owned) } else { None };
        Ok(Some((uid, w, recipient_pub, fp)))
    }

    /// I-7, secure.js rotate() up to the request: a new key for epoch + 1, wrapped for every member not held back.
    /// Ok(None) when the server or its state isn't known.
    fn rotate_plan(
        &mut self,
        sid: &str,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<Option<RotatePlan>, WrapError> {
        let (Some(server), Some(st)) = (self.s.servers.get(sid).cloned(), self.s.states.get(sid).cloned()) else {
            return Ok(None);
        };
        let epoch = st.key_epoch + 1;
        let raw = group::new_group_key();
        let ids: Vec<String> = server.member_ids.iter().filter(|id| !self.held_back(sid, id)).cloned().collect();
        let (wraps, pubs, pqs, deferred) = self.wrap_for(sid, epoch, &raw, &ids, now, dir, out)?;
        let check = group::key_check(&raw[..], sid, epoch);
        self.s.pending.insert(sid.to_owned(), Pending { epoch, raw, deferred: deferred.clone() });
        Ok(Some(RotatePlan { epoch, check, wraps, pubs, pqs, deferred }))
    }

    /// I-10, secure.js share() up to the request. Ok(None): nothing to send.
    fn share_plan(
        &mut self,
        sid: &str,
        user_ids: &[String],
        ck: Option<(u64, [u8; 32])>,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<Option<SharePlan>, WrapError> {
        let Some(server) = self.s.servers.get(sid).cloned() else { return Ok(None) };
        let Some((epoch, raw)) = ck else { return Ok(None) };
        if user_ids.is_empty() {
            return Ok(None);
        }
        let ids: Vec<String> =
            user_ids.iter().filter(|id| server.member_ids.contains(id) && !self.held_back(sid, id)).cloned().collect();
        if ids.is_empty() {
            return Ok(None);
        }
        let raw = Zeroizing::new(raw);
        let (wraps, pubs, pqs, _) = self.wrap_for(sid, epoch, &raw, &ids, now, dir, out)?;
        if wraps.is_empty() {
            return Ok(None);
        }
        Ok(Some(SharePlan { epoch, wraps, pubs, pqs }))
    }

    /// I-9: the server took the rotation and answered with the new key state.
    pub fn rotate_done(
        &mut self,
        sid: &str,
        next: Option<ServerKeyState>,
        now: f64,
        dir: &mut dyn Directory,
    ) -> Vec<Action> {
        if let Some(p) = self.s.pending.remove(sid) {
            let keys = &mut self.state.servers.entry(sid.to_owned()).or_default().keys;
            // An epoch already held is never replaced (a server that took a rotation to an epoch it had handed out
            // before is rolling back): the key held stays, and the state that follows says what is current.
            if let std::collections::btree_map::Entry::Vacant(e) = keys.entry(p.epoch) {
                e.insert(KeyBytes(p.raw));
                self.state.note_deferred(sid, p.epoch, &p.deferred);
            }
        }
        match next {
            Some(st) => self.apply_state(st, now, dir),
            None => vec![],
        }
    }

    /// I-8: the server refused the rotation with this error code.
    pub fn rotate_failed(&mut self, sid: &str, code: Option<&str>, now: f64) -> Vec<Action> {
        self.s.pending.remove(sid);
        let mut out = vec![];
        if code == Some("stale_keys") {
            let me = self.my_id().to_owned();
            let ids: Vec<String> = self
                .s
                .servers
                .get(sid)
                .map_or(vec![], |s| s.member_ids.iter().filter(|id| **id != me).cloned().collect());
            out.push(Action::RefreshUsers { ids });
            out.push(Action::ScheduleMaintain { server_id: sid.to_owned(), delay_ms: 500.0 });
        }
        if code.is_some_and(|c| LIMITED.contains(&c)) {
            self.s.holds.insert(sid.to_owned(), now + HOLD_MS);
        }
        out
    }

    /// I-10: the server took a share; `stale`: members whose keys it says changed.
    pub fn share_done(&mut self, sid: &str, stale: &[String]) -> Vec<Action> {
        if stale.is_empty() {
            return vec![];
        }
        vec![
            Action::RefreshUsers { ids: stale.to_vec() },
            Action::ScheduleMaintain { server_id: sid.to_owned(), delay_ms: 500.0 },
        ]
    }

    // ---------------------------------------------------------------- J: ready

    /// J-1: whether ready() refuses at once (`unverified`).
    pub fn ready_blocked(&self, sid: &str) -> Option<ReadyError> {
        let server = self.s.servers.get(sid)?;
        (self.current_key(sid).is_none() && !self.may_make_key(server)).then_some(ReadyError::Unverified)
    }
    /// J-2: whether ready() makes the key itself now.
    pub fn ready_rotate_due(&self, sid: &str, now: f64) -> bool {
        let Some(st) = self.s.states.get(sid) else { return false };
        Self::rotation_asked(st)
            && !self.s.busy.contains(sid)
            && !self.holding(sid, now)
            && self.s.servers.get(sid).is_none_or(|s| self.may_make_key(s))
    }
    /// J-2/J-4: start a rotation now (ready, forceRotate). Post it, then call rotate_done/rotate_failed, then
    /// [`Self::job_done`] in every case (also after an Err or Ok(None)).
    pub fn begin_rotate(
        &mut self,
        sid: &str,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<Option<RotatePlan>, WrapError> {
        self.s.busy.insert(sid.to_owned());
        self.rotate_plan(sid, now, dir, out)
    }
    /// J-3: why ready() gave up after its tries.
    pub fn ready_error(&self, sid: &str) -> ReadyError {
        if self.s.waiting_pq.contains(sid) {
            return ReadyError::NeedPassword;
        }
        if self.rolled_back(sid) {
            return ReadyError::Rollback;
        }
        let st = self.s.states.get(sid);
        ReadyError::NoKey { newcomer: st.is_some_and(|st| st.since_epoch.is_some_and(|e| e > st.key_epoch)) }
    }

    // ---------------------------------------------------------------- K: reading channel messages

    /// K-1: the key for reading something written in `epoch`.
    pub fn group_key_for_reading(&self, sid: &str, epoch: u64) -> Reading<'_> {
        if let Some(k) = self.keys_for(sid).and_then(|k| k.keys.get(&epoch)) {
            return Reading::Key(&k.0);
        }
        if self.s.waiting_pq.contains(sid) {
            return Reading::Pending { pq: true, before: false };
        }
        let held = self.held_set(sid);
        Reading::Pending { pq: false, before: held.last().is_some_and(|m| epoch < *m) }
    }

    /// K-1/K-2, secure.js openGroup(): a c2 message.
    pub fn open_group(
        &mut self,
        sid: &str,
        channel_id: &str,
        author_id: &str,
        text: &str,
        at: f64,
        now: f64,
        dir: &mut dyn Directory,
    ) -> GroupOpened {
        let epoch = channel::group_epoch(text);
        let raw = match epoch.map(|e| self.group_key_for_reading(sid, e)) {
            Some(Reading::Key(k)) => *k,
            Some(Reading::Pending { pq, before }) => return GroupOpened::Pending { pq, before },
            None => {
                // parseInt gives NaN: no key held under it, never "before" anything.
                if self.s.waiting_pq.contains(sid) {
                    return GroupOpened::Pending { pq: true, before: false };
                }
                return GroupOpened::Pending { pq: false, before: false };
            }
        };
        let Some(author) = self.user_with_keys(author_id, dir) else { return GroupOpened::Error };
        if author_id == self.my_id() {
            self.own_keys_ok();
        }
        let keys = self.keys_of(&author, Which::S, at, now);
        let pubs: Vec<&str> = keys.iter().map(|k| k.key.as_str()).collect();
        match channel::decrypt_group(&raw, channel_id, author_id, &pubs, text) {
            Ok(m) => {
                let how = m.signed_by.map(|i| keys[i].trust);
                GroupOpened::Opened {
                    payload: m.payload,
                    verified: matches!(how, Some(Trust::Now | Trust::Pinned)),
                    key_note: how.filter(|h| *h != Trust::Now),
                }
            }
            Err(_) => GroupOpened::Error,
        }
    }

    /// K-3, secure.js loadBotAuthor() + openLegacy(): whether a plaintext channel message (or the plaintext message
    /// a reply quotes) may be shown (never as verified). A post marked as a bot's whose author this device hasn't
    /// loaded (a channel webhook's account, a bot removed since) has the author looked up first (K-7), so it is
    /// judged as a bot's instead of being hidden as one only the server could have written.
    pub fn legacy_allowed(&mut self, author_id: &str, bot: bool, created_at: f64, dir: &mut dyn Directory) -> bool {
        if bot && !author_id.is_empty() && !self.s.users.contains_key(author_id) {
            // (A failed lookup leaves the author unknown.)
            let _ = self.user_with_keys(author_id, dir);
        }
        let author_bot = self.s.users.get(author_id).is_some_and(|u| truthy(u.get("bot")));
        let is_bot = bot && (author_id == NEWS_BOT_ID || author_bot);
        is_bot || !(self.s.e2ee_since != 0.0 && created_at > self.s.e2ee_since)
    }

    // ---------------------------------------------------------------- L: DMs

    /// L-1, secure.js boundPeerId(): who this DM is with, recorded on first sight.
    pub fn bound_peer(&mut self, dm_id: &str, server_user_id: Option<&str>) -> Result<String, DmWriteRefused> {
        if let Some(peer) = self.state.dm_peers.get(dm_id) {
            return if Some(peer.as_str()) == server_user_id {
                Ok(peer.clone())
            } else {
                Err(DmWriteRefused::Untrusted)
            };
        }
        let Some(uid) = server_user_id.filter(|u| !u.is_empty() && *u != self.my_id()) else {
            return Err(DmWriteRefused::Untrusted);
        };
        self.state.dm_peers.insert(dm_id.to_owned(), uid.to_owned());
        Ok(uid.to_owned())
    }

    /// L-2, secure.js dmWith(): the conversation the server answered "Message <user_id>" with.
    pub fn dm_with(&mut self, d: &Dm, user_id: &str) -> Result<(), DmWriteRefused> {
        let known = self.s.dms.get(&d.id);
        if d.id.is_empty()
            || user_id.is_empty()
            || user_id == self.my_id()
            || d.user_id.as_deref() != Some(user_id)
            || known.is_some_and(|k| k.user_id.as_deref() != Some(user_id))
        {
            return Err(DmWriteRefused::Untrusted);
        }
        self.bound_peer(&d.id, Some(user_id)).map(|_| ())
    }

    /// L-3, secure.js dmPeer().
    fn dm_peer(&mut self, dm_id: &str, dir: &mut dyn Directory) -> Result<Json, DmWriteRefused> {
        let d = self.s.dms.get(dm_id).cloned().ok_or(DmWriteRefused::MissingKey)?;
        let peer = self.bound_peer(&d.id, d.user_id.as_deref())?;
        let u = self.lookup_user(&peer, dir).map_err(LookupError::dm_error)?;
        if !truthy(u.get("publicKey")) {
            return Err(DmWriteRefused::MissingKey);
        }
        Ok(u)
    }

    /// L-4, secure.js writablePeer().
    pub fn writable_peer(
        &mut self,
        dm_id: &str,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<Json, DmWriteRefused> {
        let peer = self.dm_peer(dm_id, dir)?;
        if truthy(peer.get("deleted")) {
            return Err(DmWriteRefused::Deleted);
        }
        if self.key_changed(&peer, now) {
            return Err(DmWriteRefused::Untrusted);
        }
        self.trust(&peer, now, out);
        Ok(peer)
    }

    /// L-5/L-6, secure.js encryptDm(): a new DM (or an edit: `payload_json` with `v`), encrypted in the format the
    /// policy allows, with the DM's post-quantum record updated.
    pub fn encrypt_dm(
        &mut self,
        dm_id: &str,
        payload_json: &str,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<DmSealed, DmWriteRefused> {
        let peer = self.writable_peer(dm_id, now, dir, out)?;
        let peer_pq = self.pq_key_of(&peer, now, dir, false).map_err(|e| match e {
            WrapError::Untrusted(_) | WrapError::WrongAccount => DmWriteRefused::Untrusted,
            WrapError::OwnKeyMismatch => DmWriteRefused::OwnKeyMismatch,
            WrapError::NeedPassword => DmWriteRefused::NeedPassword,
            _ => DmWriteRefused::LookupFailed,
        })?;
        let pq_dm = self.state.dm_pq_seen(dm_id);
        let mut mine: Option<String> = None;
        let format = dm::dm_write_format(
            peer_pq.is_some(),
            || match self.my_pq_for_writing() {
                Ok(Some(k)) => {
                    mine = Some(k);
                    MyPq::Key
                }
                Ok(None) => MyPq::None,
                Err(e) => MyPq::Refused(e),
            },
            pq_dm,
        )?;
        let me = self.my_id().to_owned();
        let peer_pub = peer.get("publicKey").and_then(Value::as_str).unwrap_or_default().to_owned();
        let text = match format {
            DmWrite::D2 => cdm::encrypt_d2(&self.secrets.identity, &peer_pub, dm_id, &me, payload_json)
                .map_err(|_| DmWriteRefused::MissingKey)?,
            DmWrite::D3 => {
                if !self.own_keys_ok() {
                    return Err(DmWriteRefused::OwnKeyMismatch);
                }
                let (e, _) = self.proven_pair().ok_or(DmWriteRefused::OwnKeyMismatch)?;
                let text = cdm::encrypt_d3(&cdm::D3Write {
                    dm_id,
                    author_id: &me,
                    my_secret: &self.secrets.identity,
                    my_pub_b64: &e,
                    my_pq_b64: mine.as_deref().unwrap_or_default(),
                    peer_id: id_of(&peer),
                    peer_pub_b64: &peer_pub,
                    peer_pq_b64: peer_pq.as_deref().unwrap_or_default(),
                    payload_json,
                })
                .map_err(|_| DmWriteRefused::MissingKey)?;
                let payload: Value = serde_json::from_str(payload_json).unwrap_or(Value::Null);
                let v = payload.get("v").map_or(0.0, records::js_number);
                if v > 0.0 {
                    self.state.note_dm_pq(dm_id);
                } else {
                    let t = dm::written_at(&payload);
                    self.state.note_dm_first(dm_id, if t != 0 { t } else { now as i64 });
                }
                text
            }
        };
        Ok(DmSealed { format, text })
    }

    /// L-10, secure.js dmKeys(): the peer's identity keys a DM written at `at` may be locked with.
    pub fn dm_keys(
        &mut self,
        dm_id: &str,
        at: f64,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> Result<Vec<TrustedKey>, DmWriteRefused> {
        let d = self.s.dms.get(dm_id).cloned().ok_or(DmWriteRefused::MissingKey)?;
        let peer_id = self.bound_peer(&d.id, d.user_id.as_deref())?;
        let peer = self.lookup_user(&peer_id, dir).map_err(LookupError::dm_error)?;
        if truthy(peer.get("publicKey")) {
            self.trust(&peer, now, out);
        }
        Ok(self.keys_of(&peer, Which::E, at, now))
    }

    /// L-7..L-11, secure.js openDm(): a DM message (d3, d2 or v1).
    pub fn open_dm(
        &mut self,
        dm_id: &str,
        author_id: &str,
        text: &str,
        at: f64,
        now: f64,
        dir: &mut dyn Directory,
        out: &mut Vec<Action>,
    ) -> DmOpened {
        let me = self.my_id().to_owned();
        if cdm::is_d3(text) {
            // openDm3.
            self.state.note_dm_pq(dm_id);
            let Some(pair) = self.secrets.pq.as_ref().map(|p| p.public_key().to_b64()) else {
                return DmOpened::PendingPq;
            };
            let _ = pair;
            if !self.own_keys_ok() {
                return DmOpened::Error;
            }
            let Some((my_e, _)) = self.proven_pair() else { return DmOpened::Error };
            let keys = if author_id == me {
                vec![TrustedKey { key: my_e.clone(), trust: Trust::Now }]
            } else {
                match self.dm_keys(dm_id, at, now, dir, out) {
                    Ok(k) => k,
                    Err(_) => return DmOpened::Error,
                }
            };
            if keys.is_empty() {
                return DmOpened::Error;
            }
            let pubs: Vec<&str> = keys.iter().map(|k| k.key.as_str()).collect();
            let pq = self.secrets.pq.as_ref().expect("checked");
            let r = cdm::decrypt_d3(&cdm::D3Read {
                text,
                dm_id,
                author_id,
                my_id: &me,
                my_secret: &self.secrets.identity,
                my_pub_b64: &my_e,
                my_pq: pq,
                author_pubs: &pubs,
            });
            let Ok(r) = r else { return DmOpened::Error };
            let Ok(payload) = serde_json::from_str::<Value>(&r.json) else { return DmOpened::Error };
            let how = keys[r.index].trust;
            if matches!(how, Trust::Now | Trust::Pinned) {
                self.state.note_dm_first(dm_id, dm::written_at(&payload));
            }
            if how == Trust::Now && author_id != me {
                self.pin_soon(dm_id, out);
            }
            return DmOpened::Opened {
                payload,
                legacy: false,
                no_pq: false,
                key_note: (how != Trust::Now).then_some(how),
            };
        }
        let keys = match self.dm_keys(dm_id, at, now, dir, out) {
            Ok(k) => k,
            Err(_) => return DmOpened::Error,
        };
        for k in keys {
            if let Ok(o) = cdm::decrypt_dm(&self.secrets.identity, &k.key, dm_id, author_id, text) {
                let Ok(payload) = serde_json::from_str::<Value>(&o.json) else { return DmOpened::Error };
                let no_pq = author_id != me && dm::d2_after_pq(self.state.dm_first_at(dm_id), dm::ts_of(&payload));
                return DmOpened::Opened {
                    payload,
                    legacy: o.legacy,
                    no_pq,
                    key_note: (k.trust != Trust::Now).then_some(k.trust),
                };
            }
        }
        DmOpened::Error
    }

    /// L-12, secure.js pinSoon(): after a d3 from them with their current key.
    fn pin_soon(&mut self, dm_id: &str, out: &mut Vec<Action>) {
        let Some(d) = self.s.dms.get(dm_id).cloned() else { return };
        let Ok(id) = self.bound_peer(&d.id, d.user_id.as_deref()) else { return };
        let Some(u) = self.s.users.get(&id) else { return };
        let rec = UserRecord::from_json(u);
        if rec.pq.as_deref().is_none_or(str::is_empty) || self.state.pins.pinned_pq(&rec) {
            return;
        }
        out.push(Action::CheckPqSoon { user_id: id });
    }

    // ---------------------------------------------------------------- M: calls

    /// M-2, secure.js callRoom().
    pub fn call_room(&self, room: &str) -> Option<CallRoom> {
        if room.is_empty() {
            return None;
        }
        if let Some(dm_id) = room.strip_prefix("dm:") {
            return self.s.dms.contains_key(dm_id).then(|| CallRoom::Dm(dm_id.to_owned()));
        }
        for server in self.s.servers.values() {
            if let Some(voice) = server.channels.get(room) {
                return voice.then(|| CallRoom::Voice { server_id: server.id.clone(), channel_id: room.to_owned() });
            }
        }
        None
    }
    /// M-1, secure.js callPeer().
    pub fn call_peer(&mut self, room: &str) -> Option<String> {
        let dm_id = room.strip_prefix("dm:")?;
        let d = self.s.dms.get(dm_id).cloned()?;
        self.bound_peer(&d.id, d.user_id.as_deref()).ok()
    }
    /// M-4, secure.js mayCall().
    pub fn may_call(&mut self, room: &str, user_id: &str) -> bool {
        self.call_room(room).is_some()
            && (!room.starts_with("dm:") || (!user_id.is_empty() && self.call_peer(room).as_deref() == Some(user_id)))
    }
    /// M-3, secure.js dmForCall().
    pub fn dm_for_call(&mut self, room: &str, from: &str, d: &Dm) -> Result<(), DmWriteRefused> {
        if room.strip_prefix("dm:") != Some(d.id.as_str()) {
            return Err(DmWriteRefused::Untrusted);
        }
        self.dm_with(d, from)
    }

    /// M-5, secure.js checkSdp(): whether an offer or answer comes from that person.
    pub fn check_sdp(
        &mut self,
        room: &str,
        from: &str,
        kind: &str,
        sdp: Option<&str>,
        sig: &str,
        now: f64,
        dir: &mut dyn Directory,
    ) -> Result<(), SdpRefusal> {
        let me = self.my_id().to_owned();
        let Some(sdp) = sdp else { return Err(SdpRefusal::BadSignature) };
        if from.is_empty() || from == me || sig.is_empty() {
            return Err(SdpRefusal::BadSignature);
        }
        if !self.may_call(room, from) {
            return Err(SdpRefusal::NotInDm);
        }
        let Some(u) = self.user_with_keys(from, dir) else { return Err(SdpRefusal::LookupFailed) };
        if !truthy(u.get("publicKey")) {
            return Err(if truthy(u.get("deleted")) && !self.key_changed(&u, now) {
                SdpRefusal::Deleted
            } else {
                SdpRefusal::NoKey
            });
        }
        if self.key_changed(&u, now) {
            return Err(SdpRefusal::KeyChanged);
        }
        if truthy(u.get("deleted")) {
            return Err(SdpRefusal::Deleted);
        }
        let rec = UserRecord::from_json(&u);
        let Some(sign_key) = self.state.pins.pinned_keys(&rec, 0.0, now).s else { return Err(SdpRefusal::NoKey) };
        let text = channel::voice_sdp_text(room, from, &me, kind, sdp);
        if cindrly_crypto::sign::verify(&sign_key, &text, sig) {
            Ok(())
        } else {
            Err(SdpRefusal::BadSignature)
        }
    }

    // ---------------------------------------------------------------- persistence

    /// The stored state as JSON (no secrets in it).
    pub fn export_state(&self) -> String {
        self.state.to_json()
    }
}
