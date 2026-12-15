//! The protocol client: sign-up, sign-in (Argon2id, the PBKDF2 upgrade, the robot check, two-factor), step-up, the
//! account's own keys (signing key, post-quantum key), d3 DMs, server keys and c2 channel messages, as the web client
//! (public/js/app.js, secure.js) does them. Every cryptographic step is a cindrly-ffi bridge function, the same ones
//! the Dart app calls.
//!
//! Trust is the simplest the web allows: trust on first use. The first identity and signing keys seen for a person
//! are pinned; a different key later is refused (the web warns and asks). The full policy is cindrly-keys (M2).

use crate::rest::{ApiError, Rest};
use crate::sio::{Options, SioEvent, Socket};
use crate::totp;
use cindrly_ffi::api::proto as p;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

pub type Res<T> = Result<T, Failure>;

/// Why a command failed: a code the driver can test, and a message.
#[derive(Debug)]
pub struct Failure {
    pub code: String,
    pub message: String,
    pub status: u16,
    /// Seconds to wait (a 429's Retry-After).
    pub retry_after: Option<u64>,
    /// The two-factor code or step-up ticket sent was used up (ask for a new one, never resend it).
    pub code_used: bool,
}

impl From<ApiError> for Failure {
    fn from(e: ApiError) -> Failure {
        Failure {
            code: e.code.clone().unwrap_or_else(|| "http".into()),
            message: e.message,
            status: e.status,
            retry_after: e.retry_after,
            code_used: e.code_used,
        }
    }
}

fn failure(code: &str, message: impl Into<String>) -> Failure {
    Failure { code: code.into(), message: message.into(), status: 0, retry_after: None, code_used: false }
}

pub fn fail<T>(code: &str, message: impl Into<String>) -> Res<T> {
    Err(failure(code, message))
}

fn crypto<T>(r: Result<T, String>) -> Res<T> {
    r.map_err(|m| failure("crypto", m))
}

fn now_ms() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as f64).unwrap_or(0.0)
}

/// This account's keys on this device.
struct Me {
    id: String,
    public_key: String,
    identity: Vec<u8>,
    pq_seed: Option<Vec<u8>>,
    sign_public_key: String,
    sign: Vec<u8>,
}

/// What the password unlocked at sign-in, for secure.js ensurePqKey's password branch (used once, then dropped).
struct PwCtx {
    auth_key: String,
    wrap_key: Vec<u8>,
    enc_private_key: String,
}

pub struct Client {
    pub rest: Rest,
    token: Arc<Mutex<String>>,
    me: Option<Me>,
    username: String,
    device_notes: HashMap<String, String>,
    /// Pinned keys per person: (identity key, signing key).
    pins: HashMap<String, (String, Option<String>)>,
    users: HashMap<String, Value>,
    servers: HashMap<String, Value>,
    /// Current epoch per server, from keyStates.
    epochs: HashMap<String, u64>,
    group_keys: HashMap<(String, u64), Vec<u8>>,
    /// Peers' post-quantum keys, verified with their pinned signing key.
    peer_pq: HashMap<String, String>,
    dms: HashMap<String, Value>,
    dm_seen_pq: HashSet<String>,
    /// Two-factor secrets set up here, and the steps whose code was used (a code works once).
    totp_secret: HashMap<String, String>,
    last_step: HashMap<String, u64>,
    socket: Option<Socket>,
    inbox: VecDeque<(String, Value)>,
    /// Socket connects and drops seen (the reconnect tests read them).
    connects: u32,
    drops: Vec<String>,
    pub log: Vec<String>,
    server_offset: f64,
}

impl Client {
    pub fn new(base: &str) -> Client {
        Client {
            rest: Rest::new(base),
            token: Arc::new(Mutex::new(String::new())),
            me: None,
            username: String::new(),
            device_notes: HashMap::new(),
            pins: HashMap::new(),
            users: HashMap::new(),
            servers: HashMap::new(),
            epochs: HashMap::new(),
            group_keys: HashMap::new(),
            peer_pq: HashMap::new(),
            dms: HashMap::new(),
            dm_seen_pq: HashSet::new(),
            totp_secret: HashMap::new(),
            last_step: HashMap::new(),
            socket: None,
            inbox: VecDeque::new(),
            connects: 0,
            drops: Vec::new(),
            log: Vec::new(),
            server_offset: 0.0,
        }
    }

    fn set_token(&mut self, t: &str) {
        self.rest.token = Some(t.to_string());
        if let Ok(mut g) = self.token.lock() {
            *g = t.to_string();
        }
    }

    pub fn user_id(&self) -> Option<String> {
        self.me.as_ref().map(|m| m.id.clone())
    }

    fn me(&self) -> Res<&Me> {
        self.me.as_ref().ok_or(failure("signed_out", "not signed in"))
    }

    // ------------------------------------------------------------------------------------------- robot check

    /// GET /captcha and solve it, or None when the server has the check off.
    fn captcha(&self, purpose: &str) -> Res<Option<Value>> {
        let c = self.rest.get(&format!("/captcha?purpose={purpose}"))?;
        if c["required"] != Value::Bool(true) {
            return Ok(None);
        }
        let salt = c["salt"].as_str().unwrap_or_default().to_string();
        let d = c["difficulty"].as_u64().unwrap_or(0) as u32;
        let t = Instant::now();
        let nonce = crypto(p::solve_captcha(salt.clone(), d))?;
        self.note(format!("captcha {purpose}: difficulty {d} solved in {} ms", t.elapsed().as_millis()));
        Ok(Some(
            json!({ "salt": salt, "difficulty": c["difficulty"], "expires": c["expires"], "sig": c["sig"], "nonce": nonce }),
        ))
    }

    fn note(&self, _s: String) {}

    /// app.js harderOnce: a request with a solved check, once more with a new one if the server asks for a harder one.
    fn with_captcha(&self, purpose: &str, path: &str, body: &Value) -> Res<Value> {
        let mut last = None;
        for _ in 0..2 {
            let mut b = body.clone();
            if let Some(c) = self.captcha(purpose)? {
                b["captcha"] = c;
            }
            match self.rest.post(path, &b) {
                Ok(v) => return Ok(v),
                Err(e) if e.code.as_deref() == Some("captcha_harder") => last = Some(e),
                Err(e) => return Err(e.into()),
            }
        }
        Err(last.map(Failure::from).unwrap_or(failure("captcha", "captcha")))
    }

    // ---------------------------------------------------------------------------------------- sign-up, sign-in

    /// app.js regForm.onsubmit: Argon2id keys, a new identity, the robot check, then the keys' set-up (finishLogin).
    pub fn register(&mut self, username: &str, password: &str) -> Res<Value> {
        let salt = p::new_kdf_salt();
        let keys = crypto(p::account_keys(username.into(), password.into(), "argon2id".into(), Some(salt.clone())))?;
        let id = crypto(p::create_identity(keys.wrap_key.clone()))?;
        let config = self.rest.get("/config")?;
        let body = json!({
            "username": username, "authKey": keys.auth_key, "kdfSalt": salt, "publicKey": id.public_key,
            "encPrivateKey": id.enc_private_key, "code": "", "acceptTos": config["termsVersion"].as_u64().filter(|v| *v > 0).unwrap_or(1),
        });
        let res = self.with_captcha("register", "/auth/register", &body)?;
        let ctx = PwCtx {
            auth_key: keys.auth_key.clone(),
            wrap_key: keys.wrap_key.clone(),
            enc_private_key: id.enc_private_key,
        };
        self.finish(username, &res, &id.identity_pkcs8, Some(id.pq_seed.clone()), ctx)?;
        Ok(json!({ "userId": self.user_id() }))
    }

    /// An account as made before Argon2id and before the post-quantum key (PBKDF2 keys salted with the username, an
    /// envelope with no ML-KEM seed), for the upgrade test: signed up with those keys and left without its own keys
    /// set up. With `two_factor`, two-factor is turned on first (so the upgrade runs with the sign-in's step-up
    /// ticket). The test then marks it `kdf = 'pbkdf2'` in the database, which is all an old account differs by.
    pub fn register_legacy(&mut self, username: &str, password: &str, two_factor: bool) -> Res<Value> {
        let keys = crypto(p::account_keys(username.into(), password.into(), "pbkdf2".into(), None))?;
        let id = crypto(p::create_legacy_identity(keys.wrap_key.clone()))?;
        let body = json!({
            "username": username, "authKey": keys.auth_key, "kdfSalt": p::new_kdf_salt(), "publicKey": id.public_key,
            "encPrivateKey": id.enc_private_key, "code": "", "acceptTos": 1,
        });
        let res = self.with_captcha("register", "/auth/register", &body)?;
        self.rest.token = res["token"].as_str().map(str::to_string);
        let mut out = json!({ "userId": res["user"]["id"] });
        if two_factor {
            let username = username.to_string();
            out["secret"] = json!(self.turn_on_2fa(&username, &keys.auth_key)?);
        }
        let _ = self.rest.post("/auth/logout", &json!({}));
        self.rest.token = None;
        Ok(out)
    }

    /// app.js loginForm.onsubmit. `totp`: a code, or "auto" for this bot's own secret (a fresh step each time).
    pub fn login(&mut self, username: &str, password: &str, totp_code: Option<&str>) -> Res<Value> {
        let params = self.rest.get(&format!("/auth/params?username={username}"))?;
        let kdf = params["kdf"].as_str().unwrap_or("argon2id").to_string();
        let keys = crypto(p::account_keys(
            username.into(),
            password.into(),
            kdf.clone(),
            params["salt"].as_str().map(str::to_string),
        ))?;
        let mut body = json!({ "username": username, "authKey": keys.auth_key });
        if let Some(n) = self.device_notes.get(&username.to_lowercase()) {
            body["device"] = json!(n);
        }
        if let Some(code) = totp_code {
            body["totp"] = json!(self.totp_code(username, code));
        }
        let mut res = self.with_captcha("login", "/auth/login", &body)?;
        let enc = res["encPrivateKey"].as_str().unwrap_or_default().to_string();
        let opened = crypto(p::open_identity(keys.wrap_key.clone(), enc.clone()))?;
        let mut ctx =
            PwCtx { auth_key: keys.auth_key.clone(), wrap_key: keys.wrap_key.clone(), enc_private_key: enc.clone() };
        let mut upgraded = false;
        if kdf != "argon2id" {
            // The one-time upgrade to Argon2id: same password, same keys, re-saved (POST /me/password, keepSessions).
            self.set_token(res["token"].as_str().unwrap_or_default());
            let salt = p::new_kdf_salt();
            let next =
                crypto(p::account_keys(username.into(), password.into(), "argon2id".into(), Some(salt.clone())))?;
            let enc2 = crypto(p::rewrap_private_key(keys.wrap_key.clone(), next.wrap_key.clone(), enc.clone()))?;
            let mut b = json!({ "oldAuthKey": keys.auth_key, "newAuthKey": next.auth_key, "encPrivateKey": enc2, "salt": salt,
                "keepSessions": true, "fromEnvelope": p::envelope_hash(enc.clone()) });
            if let Some(t) = res["stepUpTicket"].as_str() {
                b["stepUpTicket"] = json!(t);
            }
            let up = self.rest.post("/me/password", &b)?;
            if let Some(t) = up["token"].as_str() {
                res["token"] = json!(t);
            }
            ctx = PwCtx { auth_key: next.auth_key, wrap_key: next.wrap_key, enc_private_key: enc2 };
            upgraded = true;
        }
        self.finish(username, &res, &opened.identity_pkcs8, opened.pq_seed.clone(), ctx)?;
        Ok(json!({ "userId": self.user_id(), "kdf": kdf, "upgraded": upgraded }))
    }

    fn totp_code(&mut self, username: &str, given: &str) -> String {
        if given != "auto" {
            return given.to_string();
        }
        let secret = self.totp_secret.get(&username.to_lowercase()).cloned().unwrap_or_default();
        // A code works once, and the server takes the codes of the steps just before and after this one (accounts.js
        // totpOk): use the next step not used yet, waiting only when the one after this is used up too.
        loop {
            let now = totp::step_now();
            let last = self.last_step.get(&secret).copied().unwrap_or(0);
            let step = (now - 1).max(last + 1);
            if step <= now + 1 {
                self.last_step.insert(secret.clone(), step);
                return totp::code_at_step(&secret, step);
            }
            std::thread::sleep(Duration::from_millis(500));
        }
    }

    /// app.js finishLogin + secure.js proveOwnKeys + ensurePqKey (with the password, as right after signing in).
    fn finish(
        &mut self,
        username: &str,
        res: &Value,
        identity: &[u8],
        pq_seed: Option<Vec<u8>>,
        ctx: PwCtx,
    ) -> Res<()> {
        self.set_token(res["token"].as_str().unwrap_or_default());
        self.username = username.to_string();
        if let Some(n) = res["device"].as_str() {
            self.device_notes.insert(username.to_lowercase(), n.to_string());
        }
        let boot = self.rest.get("/bootstrap")?;
        let me = &boot["me"];
        let uid = me["id"].as_str().unwrap_or_default().to_string();
        let public_key = me["publicKey"].as_str().unwrap_or_default().to_string();
        if !p::canonical_key(public_key.clone()) || !p::owns_public_key(identity.to_vec(), public_key.clone()) {
            return fail("own_keys", "the server lists another identity key for this account");
        }
        let (sign_public_key, sign) = match (me["signPublicKey"].as_str(), boot["encSignPrivateKey"].as_str()) {
            (Some(s), Some(enc)) => {
                (s.to_string(), crypto(p::unwrap_signing_key(identity.to_vec(), public_key.clone(), enc.to_string()))?)
            }
            _ => {
                let k = crypto(p::create_signing_key(identity.to_vec(), public_key.clone()))?;
                let ch = self.rest.post("/me/sign-key/challenge", &json!({}))?;
                let nonce = ch["nonce"].as_str().unwrap_or_default().to_string();
                let up = crypto(p::sign_key_upload(
                    identity.to_vec(),
                    k.sign_pkcs8.clone(),
                    uid.clone(),
                    public_key.clone(),
                    k.sign_public_key.clone(),
                    ch["serverPublicKey"].as_str().unwrap_or_default().to_string(),
                    nonce.clone(),
                ))?;
                self.rest.post(
                    "/me/sign-key",
                    &json!({ "signPublicKey": k.sign_public_key, "encSignPrivateKey": k.enc_sign_private_key,
                        "nonce": nonce, "keyProof": up.key_proof, "signature": up.signature }),
                )?;
                (k.sign_public_key, k.sign_pkcs8)
            }
        };
        if !p::signs_for(sign_public_key.clone(), sign.clone(), uid.clone()) {
            return fail("own_keys", "the signing key does not match the one listed");
        }
        self.me = Some(Me {
            id: uid.clone(),
            public_key: public_key.clone(),
            identity: identity.to_vec(),
            pq_seed,
            sign_public_key: sign_public_key.clone(),
            sign,
        });
        self.pins.insert(uid.clone(), (public_key.clone(), Some(sign_public_key.clone())));
        self.ensure_pq(me, &ctx)?;
        self.absorb_bootstrap(&boot);
        Ok(())
    }

    /// secure.js ensurePqKey with the password: the envelope's seed when the server lists its key (or nothing, then
    /// it is published), else the one-time upgrade: a new seed put into the envelope and published with it (an
    /// account from before the post-quantum key, or a listed key nobody's seed fits).
    fn ensure_pq(&mut self, me_row: &Value, ctx: &PwCtx) -> Res<()> {
        let m = self.me.as_ref().unwrap();
        let listed = me_row["pqPublicKey"].as_str().map(str::to_string);
        let listed_mine = listed.as_ref().is_some_and(|pq| {
            p::verify_pq_key(
                vec![m.sign_public_key.clone()],
                m.id.clone(),
                m.public_key.clone(),
                pq.clone(),
                me_row["pqSig"].as_str().unwrap_or_default().into(),
            )
            .is_some()
        });
        let env_pub = match &m.pq_seed {
            Some(seed) => Some(crypto(p::pq_public_key(seed.clone()))?),
            None => None,
        };
        if listed_mine && env_pub.is_some() && env_pub == listed {
            return Ok(());
        }
        let (sign, id, public_key) = (m.sign.clone(), m.id.clone(), m.public_key.clone());
        let mut body = if let (None, Some(pq)) = (&listed, &env_pub) {
            // Nothing listed: the envelope's seed is published as it is.
            let sig = crypto(p::sign_pq_key(sign, id, public_key, pq.clone()))?;
            json!({ "pqPublicKey": pq, "pqSig": sig, "authKey": ctx.auth_key })
        } else {
            let up = crypto(p::add_pq_to_envelope(ctx.wrap_key.clone(), ctx.enc_private_key.clone()))?;
            let pq = crypto(p::pq_public_key(up.pq_seed.clone()))?;
            let sig = crypto(p::sign_pq_key(sign, id, public_key, pq.clone()))?;
            self.me.as_mut().unwrap().pq_seed = Some(up.pq_seed);
            json!({ "pqPublicKey": pq, "pqSig": sig, "authKey": ctx.auth_key, "encPrivateKey": up.enc_private_key,
                    "fromEnvelope": p::envelope_hash(ctx.enc_private_key.clone()) })
        };
        if listed.is_some() {
            body["replace"] = json!(true);
        }
        self.rest.post("/me/pq-key", &body)?;
        Ok(())
    }

    /// The account's authKey for a step-up, from the password typed for it (the KDF and salt from GET /auth/params),
    /// as the web asks for the password each time: nothing of it is kept after sign-in.
    fn auth_key_for(&mut self, password: &str) -> Res<String> {
        let username = self.username.clone();
        let params = self.rest.get(&format!("/auth/params?username={username}"))?;
        let keys = crypto(p::account_keys(
            username,
            password.into(),
            params["kdf"].as_str().unwrap_or("argon2id").into(),
            params["salt"].as_str().map(str::to_string),
        ))?;
        Ok(keys.auth_key)
    }

    fn absorb_bootstrap(&mut self, boot: &Value) {
        if let Some(n) = boot["serverNow"].as_f64() {
            self.server_offset = n - now_ms();
        }
        if let Some(users) = boot["users"].as_object() {
            for (id, u) in users {
                self.see_user(id, u);
            }
        }
        for s in boot["servers"].as_array().into_iter().flatten() {
            self.servers.insert(s["id"].as_str().unwrap_or_default().to_string(), s.clone());
        }
        for d in boot["dms"].as_array().into_iter().flatten() {
            self.dms.insert(d["id"].as_str().unwrap_or_default().to_string(), d.clone());
        }
        if let Some(ks) = boot["keyStates"].as_object() {
            for k in ks.values() {
                self.take_key_state(k);
            }
        }
    }

    /// Trust on first use: the first keys seen for someone are theirs; another identity key later is refused.
    fn see_user(&mut self, id: &str, u: &Value) {
        let Some(pk) = u["publicKey"].as_str() else { return };
        let sk = u["signPublicKey"].as_str().map(str::to_string);
        match self.pins.get_mut(id) {
            None => {
                self.pins.insert(id.to_string(), (pk.to_string(), sk));
            }
            Some((pinned, pinned_sign)) if pinned == pk => {
                if pinned_sign.is_none() {
                    *pinned_sign = sk;
                }
            }
            Some(_) => self.log.push(format!("key change for {id}: not trusted")),
        }
        self.users.insert(id.to_string(), u.clone());
    }

    fn pinned(&mut self, id: &str) -> Res<(String, Option<String>)> {
        if !self.pins.contains_key(id) {
            let u = self.rest.get(&format!("/users/{id}"))?;
            self.see_user(id, &u);
        }
        self.pins.get(id).cloned().ok_or(failure("no_keys", format!("no keys for {id}")))
    }

    // ---------------------------------------------------------------------------------- two-factor, step-up

    /// Settings, Two-factor: set-up with the password, then a code from the secret. The session's token is replaced.
    pub fn enable_2fa(&mut self, password: &str) -> Res<Value> {
        let auth_key = self.auth_key_for(password)?;
        let username = self.username.clone();
        let (secret, backup_codes) = self.turn_on_2fa_counted(&username, &auth_key)?;
        Ok(json!({ "secret": secret, "backupCodes": backup_codes }))
    }

    fn turn_on_2fa(&mut self, username: &str, auth_key: &str) -> Res<String> {
        Ok(self.turn_on_2fa_counted(username, auth_key)?.0)
    }

    fn turn_on_2fa_counted(&mut self, username: &str, auth_key: &str) -> Res<(String, usize)> {
        let s = self.rest.post("/me/2fa/setup", &json!({ "authKey": auth_key }))?;
        let secret: String = s["secret"].as_str().unwrap_or_default().chars().filter(|c| !c.is_whitespace()).collect();
        self.totp_secret.insert(username.to_lowercase(), secret.clone());
        let code = self.totp_code(username, "auto");
        let e = self.rest.post("/me/2fa/enable", &json!({ "code": code }))?;
        if let Some(t) = e["token"].as_str() {
            self.set_token(t);
        }
        Ok((secret, e["backupCodes"].as_array().map(|a| a.len()).unwrap_or(0)))
    }

    /// Step-up (server stepUp): fetching the password-locked key takes the password and, with two-factor on, a fresh
    /// code. Checks that the envelope it hands back is the account's.
    pub fn step_up(&mut self, totp_code: Option<&str>, password: &str) -> Res<Value> {
        let auth_key = self.auth_key_for(password)?;
        let mut body = json!({ "authKey": auth_key });
        if let Some(c) = totp_code {
            let username = self.username.clone();
            body["totp"] = json!(self.totp_code(&username, c));
        }
        let r = self.rest.post("/me/keys/wrapped", &body)?;
        let keys = crypto(p::account_keys(
            self.username.clone(),
            password.into(),
            r["kdf"].as_str().unwrap_or("argon2id").into(),
            r["kdfSalt"].as_str().map(str::to_string),
        ))?;
        let opened = crypto(p::open_identity(keys.wrap_key, r["encPrivateKey"].as_str().unwrap_or_default().into()))?;
        let me = self.me()?;
        Ok(json!({ "opened": opened.public_key == me.public_key, "ticket": r["stepUpTicket"].is_string() }))
    }

    pub fn logout(&mut self) -> Res<Value> {
        let r = self.rest.post("/auth/logout", &json!({}));
        if let Some(s) = self.socket.take() {
            s.close();
        }
        self.rest.token = None;
        self.me = None;
        r?;
        Ok(json!({}))
    }

    /// "Signed out from another device": a second sign-in to this account (its own session) revokes every other
    /// session through the API (DELETE /me/sessions/:id), which emits session:revoked {reason: 'revoked'}. This
    /// session's token is put back afterwards.
    pub fn revoke_from_elsewhere(&mut self, username: &str, password: &str, totp_code: Option<&str>) -> Res<Value> {
        let mine = self.rest.token.take();
        let r = self.revoke_others(username, password, totp_code);
        self.rest.token = mine;
        r
    }

    fn revoke_others(&mut self, username: &str, password: &str, totp_code: Option<&str>) -> Res<Value> {
        let params = self.rest.get(&format!("/auth/params?username={username}"))?;
        let keys = crypto(p::account_keys(
            username.into(),
            password.into(),
            params["kdf"].as_str().unwrap_or("argon2id").into(),
            params["salt"].as_str().map(str::to_string),
        ))?;
        let mut body = json!({ "username": username, "authKey": keys.auth_key });
        if let Some(code) = totp_code {
            body["totp"] = json!(self.totp_code(username, code));
        }
        let res = self.with_captcha("login", "/auth/login", &body)?;
        self.rest.token = res["token"].as_str().map(str::to_string);
        let list = self.rest.get("/me/sessions")?;
        let mut n = 0;
        for x in list["active"].as_array().into_iter().flatten() {
            if x["current"] != Value::Bool(true)
                && let Some(id) = x["id"].as_str()
            {
                self.rest.call("DELETE", &format!("/me/sessions/{id}"), None)?;
                n += 1;
            }
        }
        let _ = self.rest.post("/auth/logout", &json!({}));
        Ok(json!({ "revoked": n }))
    }

    // ------------------------------------------------------------------------------------------------ realtime

    pub fn connect(&mut self, timeout: Duration) -> Res<Value> {
        let socket = Socket::connect(Options {
            base: self.rest.base.clone(),
            token: self.token.clone(),
            headers: self.rest.headers.clone(),
            reconnect: true,
        });
        let until = Instant::now() + timeout;
        loop {
            match socket.events.recv_timeout(until.saturating_duration_since(Instant::now())) {
                Ok(SioEvent::Connected) => {
                    self.connects += 1;
                    break;
                }
                Ok(SioEvent::ConnectError(m)) => return fail("connect_error", m),
                Ok(SioEvent::SignedOut(m)) => return fail("signed_out", m),
                Ok(SioEvent::Event(n, a)) => self.inbox.push_back((n, a.into_iter().next().unwrap_or(Value::Null))),
                Ok(_) => {}
                Err(_) => return fail("timeout", "no connection"),
            }
        }
        self.socket = Some(socket);
        Ok(json!({ "connected": true }))
    }

    /// Takes in what the socket has delivered, waiting up to `wait` for the first.
    fn pump(&mut self, wait: Duration) -> Res<()> {
        let Some(s) = &self.socket else { return fail("not_connected", "connect first") };
        let mut got = Vec::new();
        let mut signed_out = None;
        if let Ok(e) = s.events.recv_timeout(wait) {
            got.push(e);
            while let Ok(e) = s.events.try_recv() {
                got.push(e);
            }
        }
        for e in got {
            match e {
                SioEvent::Event(n, a) => {
                    let first = a.into_iter().next().unwrap_or(Value::Null);
                    self.reduce(&n, &first);
                    self.inbox.push_back((n, first));
                }
                SioEvent::SignedOut(why) => signed_out = Some(why),
                SioEvent::Connected => self.connects += 1,
                SioEvent::Disconnected(why) => self.drops.push(why),
                SioEvent::ConnectError(why) => self.drops.push(format!("refused: {why}")),
            }
        }
        if let Some(why) = signed_out {
            return fail("signed_out", why);
        }
        Ok(())
    }

    /// The events whose state this client keeps (sync reducers, the subset the bot needs).
    fn reduce(&mut self, name: &str, d: &Value) {
        match name {
            "keys:state" => self.take_key_state(d),
            "user:update" => {
                if let Some(id) = d["id"].as_str() {
                    let id = id.to_string();
                    self.see_user(&id, d);
                }
            }
            "server:add" => {
                if let Some(users) = d["users"].as_object() {
                    for (id, u) in users.clone() {
                        self.see_user(&id, &u);
                    }
                }
                let s = &d["server"];
                self.servers.insert(s["id"].as_str().unwrap_or_default().to_string(), s.clone());
                self.take_key_state(&d["keyState"]);
            }
            "member:add" => {
                if let Some(u) = d.get("user")
                    && let Some(id) = u["id"].as_str()
                {
                    let id = id.to_string();
                    self.see_user(&id, u);
                }
            }
            "dm:message" => {
                if let Some(u) = d.get("user")
                    && let Some(id) = u["id"].as_str()
                {
                    let id = id.to_string();
                    self.see_user(&id, u);
                }
                let dm = &d["dm"];
                self.dms.insert(dm["id"].as_str().unwrap_or_default().to_string(), dm.clone());
            }
            _ => {}
        }
    }

    /// A server's key state: open every wrapped key handed to us whose wrapper's pinned signing key signed it and
    /// whose key check matches (secure.js applyState, the parts that don't need cindrly-keys).
    fn take_key_state(&mut self, st: &Value) {
        let Some(sid) = st["serverId"].as_str().map(str::to_string) else { return };
        if let Some(e) = st["keyEpoch"].as_u64() {
            self.epochs.insert(sid.clone(), e);
        }
        let Some(me) = &self.me else { return };
        let (my_id, identity, public_key, seed) =
            (me.id.clone(), me.identity.clone(), me.public_key.clone(), me.pq_seed.clone());
        for k in st["keys"].as_array().cloned().unwrap_or_default() {
            let epoch = k["epoch"].as_u64().unwrap_or(0);
            if self.group_keys.contains_key(&(sid.clone(), epoch)) {
                continue;
            }
            let wrapper = k["wrapperId"].as_str().unwrap_or_default().to_string();
            let Ok((_, Some(sign_pub))) = self.pinned(&wrapper) else {
                self.log.push(format!("{sid}@{epoch}: no signing key for wrapper {wrapper}"));
                continue;
            };
            match p::unwrap_group_key(
                k["wrapped"].as_str().unwrap_or_default().into(),
                sid.clone(),
                epoch,
                my_id.clone(),
                identity.clone(),
                public_key.clone(),
                seed.clone(),
                wrapper.clone(),
                vec![sign_pub],
            ) {
                Ok(u) if p::key_check(u.raw.clone(), sid.clone(), epoch) == k["check"].as_str().unwrap_or_default() => {
                    self.log.push(format!("{sid}@{epoch}: {} key from {wrapper}", u.format));
                    self.group_keys.insert((sid.clone(), epoch), u.raw);
                }
                Ok(_) => self.log.push(format!("{sid}@{epoch}: key check failed")),
                Err(e) => self.log.push(format!("{sid}@{epoch}: {e}")),
            }
        }
    }

    // ------------------------------------------------------------------------------------------------ servers

    pub fn join(&mut self, code: &str) -> Res<Value> {
        let s = self.rest.post(&format!("/invites/{code}/join"), &json!({}))?;
        let sid = s["id"].as_str().unwrap_or_default().to_string();
        let boot = self.rest.get("/bootstrap")?;
        self.absorb_bootstrap(&boot);
        let general =
            s["channels"].as_array().into_iter().flatten().find(|c| c["type"] == "text").map(|c| c["id"].clone());
        Ok(json!({ "serverId": sid, "channelId": general }))
    }

    pub fn wait_key(&mut self, server_id: &str, timeout: Duration) -> Res<Value> {
        let until = Instant::now() + timeout;
        loop {
            if let Some(e) = self.epochs.get(server_id).copied().filter(|e| *e > 0)
                && self.group_keys.contains_key(&(server_id.to_string(), e))
            {
                return Ok(json!({ "epoch": e }));
            }
            if Instant::now() > until {
                return fail("timeout", format!("no key for {server_id}: {}", self.log.join("; ")));
            }
            self.pump(Duration::from_millis(200))?;
        }
    }

    fn server_of_channel(&self, channel_id: &str) -> Option<String> {
        self.servers
            .iter()
            .find_map(|(id, s)| s["channels"].as_array()?.iter().any(|c| c["id"] == channel_id).then(|| id.clone()))
    }

    pub fn channel_send(&mut self, channel_id: &str, text: &str) -> Res<Value> {
        let sid = self.server_of_channel(channel_id).ok_or(failure("no_channel", channel_id))?;
        let epoch = *self.epochs.get(&sid).unwrap_or(&0);
        let raw = self
            .group_keys
            .get(&(sid.clone(), epoch))
            .cloned()
            .ok_or(failure("no_key", format!("no key for epoch {epoch}")))?;
        let me = self.me()?;
        let payload = p::message_payload(text.into(), None, None, now_ms() + self.server_offset);
        let ct = crypto(p::encrypt_c2(raw, channel_id.into(), epoch, me.id.clone(), me.sign.clone(), payload))?;
        let m = self
            .rest
            .post(&format!("/channels/{channel_id}/messages"), &json!({ "ciphertext": ct, "epoch": epoch }))?;
        Ok(json!({ "messageId": m["id"], "epoch": epoch }))
    }

    /// Waits for a channel message (optionally with this text), decrypts and verifies it.
    pub fn wait_channel(&mut self, channel_id: &str, text: Option<&str>, timeout: Duration) -> Res<Value> {
        let until = Instant::now() + timeout;
        let mut seen = 0;
        loop {
            while seen < self.inbox.len() {
                let (name, m) = self.inbox[seen].clone();
                seen += 1;
                if name != "message:new" || m["channelId"] != channel_id {
                    continue;
                }
                let r = self.open_channel_message(&m)?;
                if text.is_none_or(|t| r["text"] == t) {
                    self.inbox.remove(seen - 1);
                    return Ok(r);
                }
            }
            if Instant::now() > until {
                return fail("timeout", "no such channel message");
            }
            self.pump(Duration::from_millis(200))?;
        }
    }

    fn open_channel_message(&mut self, m: &Value) -> Res<Value> {
        let ct = m["ciphertext"].as_str().unwrap_or_default().to_string();
        let channel_id = m["channelId"].as_str().unwrap_or_default().to_string();
        let sid = m["serverId"].as_str().unwrap_or_default().to_string();
        let author = m["authorId"].as_str().unwrap_or_default().to_string();
        let epoch = p::c2_epoch(ct.clone()).ok_or(failure("format", "not c2"))?;
        let raw = self
            .group_keys
            .get(&(sid, epoch))
            .cloned()
            .ok_or(failure("no_key", format!("no key for epoch {epoch}")))?;
        let sign_pubs = self.pinned(&author)?.1.into_iter().collect();
        let o = crypto(p::decrypt_c2(raw, channel_id, author.clone(), sign_pubs, ct))?;
        let payload: Value = serde_json::from_str(&o.json).unwrap_or(Value::Null);
        Ok(
            json!({ "text": payload["t"], "verified": o.signed_by.is_some(), "authorId": author, "messageId": m["id"], "epoch": epoch,
            "bound": bound(&payload, m) }),
        )
    }

    // ----------------------------------------------------------------------------------------------------- DMs

    pub fn dm_open(&mut self, user_id: &str) -> Res<Value> {
        let d = self.rest.post("/dms", &json!({ "userId": user_id }))?;
        let id = d["id"].as_str().unwrap_or_default().to_string();
        self.dms.insert(id.clone(), d);
        Ok(json!({ "dmId": id }))
    }

    /// secure.js pqKeyOf: the peer's ML-KEM key, accepted only for their pinned identity key, with the fingerprint the
    /// server lists, signed by their pinned signing key.
    fn peer_pq(&mut self, peer: &str) -> Res<Option<String>> {
        if let Some(k) = self.peer_pq.get(peer) {
            return Ok(Some(k.clone()));
        }
        let (pub_key, sign) = self.pinned(peer)?;
        let r = self.rest.get(&format!("/users/{peer}/pq-key"))?;
        let (Some(pq), Some(sig), Some(sign)) = (r["pqPublicKey"].as_str(), r["pqSig"].as_str(), sign) else {
            return Ok(None);
        };
        let fp_listed = self.users.get(peer).and_then(|u| u["pq"].as_str().map(str::to_string));
        let ok = r["publicKey"] == pub_key.as_str()
            && p::pq_fingerprint(pq.into()).is_some()
            && (fp_listed.is_none() || p::pq_fingerprint(pq.into()) == fp_listed)
            && p::verify_pq_key(vec![sign], peer.into(), pub_key, pq.into(), sig.into()).is_some();
        if !ok {
            return Ok(None);
        }
        self.peer_pq.insert(peer.to_string(), pq.to_string());
        Ok(Some(pq.to_string()))
    }

    pub fn dm_send(&mut self, dm_id: &str, text: &str) -> Res<Value> {
        let dm = self.dms.get(dm_id).cloned().ok_or(failure("no_dm", dm_id))?;
        let peer = dm["userId"].as_str().unwrap_or_default().to_string();
        let (peer_pub, _) = self.pinned(&peer)?;
        let peer_pq = self.peer_pq(&peer)?;
        let me = self.me()?;
        let format =
            crypto(p::dm_write_format(peer_pq.is_some(), me.pq_seed.is_some(), self.dm_seen_pq.contains(dm_id)))?;
        let me = self.me()?;
        let payload = p::message_payload(text.into(), None, None, now_ms() + self.server_offset);
        let ct = if format == "d3" {
            crypto(p::encrypt_d3(
                dm_id.into(),
                me.id.clone(),
                me.identity.clone(),
                me.public_key.clone(),
                me.pq_seed.clone().unwrap_or_default(),
                peer.clone(),
                peer_pub,
                peer_pq.unwrap_or_default(),
                payload,
            ))?
        } else {
            crypto(p::encrypt_d2(dm_id.into(), me.id.clone(), me.identity.clone(), peer_pub, payload))?
        };
        if format == "d3" {
            self.dm_seen_pq.insert(dm_id.to_string());
        }
        let m = self.rest.post(&format!("/dms/{dm_id}/messages"), &json!({ "ciphertext": ct }))?;
        Ok(json!({ "messageId": m["id"], "format": format }))
    }

    pub fn wait_dm(&mut self, dm_id: &str, text: Option<&str>, timeout: Duration) -> Res<Value> {
        let until = Instant::now() + timeout;
        let mut seen = 0;
        loop {
            while seen < self.inbox.len() {
                let (name, d) = self.inbox[seen].clone();
                seen += 1;
                if name != "dm:message" || d["dm"]["id"] != dm_id {
                    continue;
                }
                let r = self.open_dm(&d["message"])?;
                if text.is_none_or(|t| r["text"] == t) {
                    self.inbox.remove(seen - 1);
                    return Ok(r);
                }
            }
            if Instant::now() > until {
                return fail("timeout", "no such DM");
            }
            self.pump(Duration::from_millis(200))?;
        }
    }

    fn open_dm(&mut self, m: &Value) -> Res<Value> {
        let dm_id = m["dmId"].as_str().unwrap_or_default().to_string();
        let author = m["authorId"].as_str().unwrap_or_default().to_string();
        let peer = self
            .dms
            .get(&dm_id)
            .and_then(|d| d["userId"].as_str().map(str::to_string))
            .unwrap_or_else(|| author.clone());
        let (author_pub, _) = self.pinned(&author)?;
        let (peer_pub, _) = self.pinned(&peer)?;
        let me = self.me()?;
        let o = crypto(p::decrypt_dm(
            m["ciphertext"].as_str().unwrap_or_default().into(),
            dm_id.clone(),
            author.clone(),
            me.id.clone(),
            me.identity.clone(),
            me.public_key.clone(),
            me.pq_seed.clone(),
            vec![author_pub],
            vec![peer_pub],
        ))?;
        if o.format == "d3" {
            self.dm_seen_pq.insert(dm_id);
        }
        let payload: Value = serde_json::from_str(&o.json).unwrap_or(Value::Null);
        // Opened with the pinned key: trusted, so the binding counts (binding.js trustedBinding).
        Ok(
            json!({ "text": payload["t"], "format": o.format, "verified": true, "authorId": author, "messageId": m["id"], "bound": bound(&payload, m) }),
        )
    }

    /// Emits an event and waits for the server's answer (the guard's callback: {ok: true} or {error}).
    pub fn emit_ack(&mut self, event: &str, data: Value, timeout: Duration) -> Res<Value> {
        let Some(s) = &self.socket else { return fail("not_connected", "connect first") };
        let a = s.emit_ack(event, vec![data], timeout).ok_or(failure("timeout", "no acknowledgement"))?;
        Ok(json!({ "ack": a }))
    }

    /// Sends far more events than the server allows (40 per 4 s), so it drops the connection with 'flood' (the
    /// reconnect test).
    pub fn flood(&mut self, count: u32) -> Res<Value> {
        let Some(s) = &self.socket else { return fail("not_connected", "connect first") };
        for _ in 0..count {
            s.emit("presence:idle", vec![json!({ "idle": false })]);
        }
        Ok(json!({ "sent": count }))
    }

    /// Waits until the socket has connected `count` times in all (reconnect tests), or reports what happened.
    pub fn wait_connects(&mut self, count: u32, timeout: Duration) -> Res<Value> {
        let until = Instant::now() + timeout;
        while self.connects < count {
            if Instant::now() > until {
                return fail("timeout", format!("{} connects, drops: {:?}", self.connects, self.drops));
            }
            self.pump(Duration::from_millis(200))?;
        }
        Ok(json!({ "connects": self.connects, "drops": self.drops }))
    }

    /// Waits for the realtime connection to say this device is signed out (session:revoked, or a refused reconnect).
    pub fn wait_signed_out(&mut self, timeout: Duration) -> Res<Value> {
        let until = Instant::now() + timeout;
        loop {
            match self.pump(Duration::from_millis(200)) {
                Err(f) if f.code == "signed_out" => return Ok(json!({ "reason": f.message, "drops": self.drops })),
                Err(f) => return Err(f),
                Ok(()) if Instant::now() > until => return fail("timeout", "still signed in"),
                Ok(()) => {}
            }
        }
    }

    pub fn summary(&self) -> Value {
        json!({
            "userId": self.user_id(),
            "servers": self.servers.values().map(|s| json!({ "id": s["id"], "name": s["name"], "channels": s["channels"] })).collect::<Vec<_>>(),
            "dms": self.dms.keys().collect::<Vec<_>>(),
            "keys": self.group_keys.keys().map(|(s, e)| format!("{s}@{e}")).collect::<Vec<_>>(),
            "connects": self.connects,
            "drops": self.drops,
            "log": self.log,
        })
    }
}

/// binding.js checkBinding, the parts a new message has: the payload's reply/thread match what the server says and its
/// time is within 10 minutes of the server's.
fn bound(payload: &Value, m: &Value) -> bool {
    let ts = payload["ts"].as_f64().unwrap_or(0.0);
    let at = m["createdAt"].as_f64().unwrap_or(0.0);
    payload["u"].as_str().is_some_and(|u| u.len() == 22)
        && payload["r"] == m["replyTo"]
        && (ts - at).abs() <= 10.0 * 60.0 * 1000.0
}
