//! Milestone M3: the cryptography the protocol client needs (sign-up, sign-in, keys, d3 DMs, group keys, c2 channel
//! messages, the robot check), as plain data for Dart (app/lib/core/crypto) and for the test bot (cindrly-bot).
//!
//! Keys cross the bridge as bytes (PKCS#8 for P-256 keys, the 64-byte ML-KEM seed, 32-byte AES keys) and the app keeps
//! them in its secure key store. Every function checks its input and returns an error text instead of panicking.
//! Trust decisions (which keys count as someone's) are not made here: the caller passes the keys it trusts, best
//! first (app/lib/core/trust, to be bound to cindrly-keys).

use cindrly_crypto::{binding, captcha, channel, dm, group, identity, kdf, mlkem, sign};
use p256::SecretKey;
use zeroize::Zeroizing;

fn err(e: impl std::fmt::Display) -> String {
    e.to_string()
}

fn key32(bytes: &[u8], what: &str) -> Result<Zeroizing<[u8; 32]>, String> {
    let mut k = Zeroizing::new([0u8; 32]);
    if bytes.len() != 32 {
        return Err(format!("{what} must be 32 bytes"));
    }
    k.copy_from_slice(bytes);
    Ok(k)
}

fn secret(pkcs8: &[u8]) -> Result<SecretKey, String> {
    identity::secret_from_pkcs8(pkcs8).map_err(err)
}

fn signing(pkcs8: &[u8]) -> Result<p256::ecdsa::SigningKey, String> {
    group::signing_key_from_pkcs8(pkcs8).map_err(err)
}

fn seed64(seed: &[u8]) -> Result<Zeroizing<[u8; 64]>, String> {
    let mut s = Zeroizing::new([0u8; 64]);
    if seed.len() != 64 {
        return Err("the post-quantum seed must be 64 bytes".into());
    }
    s.copy_from_slice(seed);
    Ok(s)
}

// ------------------------------------------------------------------------------------------------ account keys

/// What a password gives: authKey (hex, sent to sign in) and wrapKey (32 bytes, never leaves the device).
pub struct AccountKeys {
    pub auth_key: String,
    pub wrap_key: Vec<u8>,
}

/// e2ee.js deriveKeys(username, password, params): `kdf` is "argon2id" (with the account's salt) or "pbkdf2" (an
/// account from before the upgrade, salted with the username). Slow on purpose: Dart gets a Future.
pub fn account_keys(
    username: String,
    password: String,
    kdf: String,
    salt: Option<String>,
) -> Result<AccountKeys, String> {
    let password = Zeroizing::new(password);
    let mut k = match kdf.as_str() {
        "argon2id" => kdf::derive_argon2id(&password, salt.as_deref().ok_or("argon2id needs a salt")?).map_err(err)?,
        "pbkdf2" => kdf::derive_pbkdf2(&username, &password),
        _ => return Err(format!("unknown kdf {kdf}")),
    };
    Ok(AccountKeys { auth_key: std::mem::take(&mut *k.auth_key_hex), wrap_key: k.wrap_key.to_vec() })
}

/// e2ee.js newKdfSalt().
#[flutter_rust_bridge::frb(sync)]
pub fn new_kdf_salt() -> String {
    kdf::new_kdf_salt()
}

/// A new account's identity (e2ee.js createIdentity): what goes to the server (publicKey, encPrivateKey) and what the
/// device keeps (the identity key and the ML-KEM seed).
pub struct NewIdentity {
    pub public_key: String,
    pub enc_private_key: String,
    pub identity_pkcs8: Vec<u8>,
    pub pq_seed: Vec<u8>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn create_identity(wrap_key: Vec<u8>) -> Result<NewIdentity, String> {
    let wk = key32(&wrap_key, "wrapKey")?;
    let n = identity::create_identity(&wk);
    let seed = n.identity.pq_seed.as_ref().ok_or("no seed")?;
    Ok(NewIdentity {
        public_key: n.identity.public_key_b64.clone(),
        enc_private_key: n.enc_private_key,
        identity_pkcs8: identity::pkcs8_der(&n.identity.secret).to_vec(),
        pq_seed: seed.to_vec(),
    })
}

/// An account's keys as made before the post-quantum key (an envelope with the identity key alone).
pub struct LegacyIdentity {
    pub public_key: String,
    pub enc_private_key: String,
}

/// Test clients only (tools/interop): a new identity sealed the way accounts from before the post-quantum key were,
/// with no ML-KEM seed in the envelope, so the one-time upgrade at sign-in (secure.js ensurePqKey) can be run.
#[flutter_rust_bridge::frb(sync)]
pub fn create_legacy_identity(wrap_key: Vec<u8>) -> Result<LegacyIdentity, String> {
    let wk = key32(&wrap_key, "wrapKey")?;
    let mut n = identity::create_identity(&wk);
    n.identity.pq_seed = None;
    let enc_private_key = identity::seal_identity(&wk, &n.identity).map_err(err)?;
    Ok(LegacyIdentity { public_key: n.identity.public_key_b64.clone(), enc_private_key })
}

/// An opened envelope (e2ee.js unwrapIdentity). `pq_seed` is None for an account from before the post-quantum key.
pub struct OpenedIdentity {
    pub public_key: String,
    pub identity_pkcs8: Vec<u8>,
    pub pq_seed: Option<Vec<u8>>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn open_identity(wrap_key: Vec<u8>, enc_private_key: String) -> Result<OpenedIdentity, String> {
    let wk = key32(&wrap_key, "wrapKey")?;
    let id = identity::open_identity(&wk, &enc_private_key).map_err(err)?;
    Ok(OpenedIdentity {
        public_key: id.public_key_b64.clone(),
        identity_pkcs8: identity::pkcs8_der(&id.secret).to_vec(),
        pq_seed: id.pq_seed.as_ref().map(|s| s.to_vec()),
    })
}

/// e2ee.js rewrapPrivateKey(old, new, encPrivateKey): the PBKDF2 upgrade and password changes.
#[flutter_rust_bridge::frb(sync)]
pub fn rewrap_private_key(
    old_wrap_key: Vec<u8>,
    new_wrap_key: Vec<u8>,
    enc_private_key: String,
) -> Result<String, String> {
    let (o, n) = (key32(&old_wrap_key, "old wrapKey")?, key32(&new_wrap_key, "new wrapKey")?);
    identity::rewrap_private_key(&o, &n, &enc_private_key).map_err(err)
}

/// e2ee.js envelopeHash(), sent as `fromEnvelope`.
#[flutter_rust_bridge::frb(sync)]
pub fn envelope_hash(enc_private_key: String) -> String {
    identity::envelope_hash(&enc_private_key)
}

/// e2ee.js addPqToEnvelope(wrapKey, encPrivateKey, { replace: true }) with a fresh seed: the one-time upgrade of an
/// account from before the post-quantum key.
pub struct PqEnvelope {
    pub enc_private_key: String,
    pub pq_seed: Vec<u8>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn add_pq_to_envelope(wrap_key: Vec<u8>, enc_private_key: String) -> Result<PqEnvelope, String> {
    let wk = key32(&wrap_key, "wrapKey")?;
    let up = identity::add_pq_to_envelope(&wk, &enc_private_key, true, None).map_err(err)?;
    Ok(PqEnvelope { enc_private_key: up.enc_private_key, pq_seed: up.pq_seed.to_vec() })
}

/// e2ee.js canonicalKey(): the one spelling a P-256 public key has.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_key(public_key: String) -> bool {
    identity::canonical_key(&public_key)
}

/// secure.js proveOwnKeys' first check: the listed identity key is this device's.
#[flutter_rust_bridge::frb(sync)]
pub fn owns_public_key(identity_pkcs8: Vec<u8>, public_key: String) -> bool {
    secret(&identity_pkcs8).map(|s| identity::owns_public_key(&s, &public_key)).unwrap_or(false)
}

// ------------------------------------------------------------------------------------------------- signing key

/// A new signing key (e2ee.js createSigningKey): the published half, the sealed private half (stored by the server)
/// and the key itself for this device.
pub struct NewSigningKey {
    pub sign_public_key: String,
    pub enc_sign_private_key: String,
    pub sign_pkcs8: Vec<u8>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn create_signing_key(identity_pkcs8: Vec<u8>, public_key: String) -> Result<NewSigningKey, String> {
    let id = secret(&identity_pkcs8)?;
    let k = sign::create_signing_key(&id, &public_key).map_err(err)?;
    Ok(NewSigningKey {
        sign_public_key: k.sign_public_key,
        enc_sign_private_key: k.enc_sign_private_key,
        sign_pkcs8: signing_pkcs8(&k.signing_key),
    })
}

fn signing_pkcs8(k: &p256::ecdsa::SigningKey) -> Vec<u8> {
    identity::pkcs8_der(&SecretKey::from(k.as_nonzero_scalar())).to_vec()
}

/// e2ee.js unwrapSigningKey(): the signing key's PKCS#8 from the server's sealed copy.
#[flutter_rust_bridge::frb(sync)]
pub fn unwrap_signing_key(
    identity_pkcs8: Vec<u8>,
    public_key: String,
    enc_sign_private_key: String,
) -> Result<Vec<u8>, String> {
    let id = secret(&identity_pkcs8)?;
    Ok(signing_pkcs8(&sign::unwrap_signing_key(&id, &public_key, &enc_sign_private_key).map_err(err)?))
}

/// What POST /me/sign-key needs besides the keys (secure.js proveOwnKeys): the HMAC proof over ECDH with the
/// server's one-off key, and the new key's signature over "hearth-sign-key|id|identityPub|nonce".
pub struct SignKeyUpload {
    pub key_proof: String,
    pub signature: String,
}

#[flutter_rust_bridge::frb(sync)]
pub fn sign_key_upload(
    identity_pkcs8: Vec<u8>,
    sign_pkcs8: Vec<u8>,
    user_id: String,
    public_key: String,
    sign_public_key: String,
    server_public_key: String,
    nonce: String,
) -> Result<SignKeyUpload, String> {
    let id = secret(&identity_pkcs8)?;
    let sk = signing(&sign_pkcs8)?;
    Ok(SignKeyUpload {
        key_proof: identity::sign_key_proof(&id, &server_public_key, &nonce, &user_id, &sign_public_key)
            .map_err(err)?,
        signature: sign::sign(&sk, &sign::sign_key_upload_text(&user_id, &public_key, &nonce)),
    })
}

/// secure.js signsFor(): this signing key is the one the server lists for this account.
#[flutter_rust_bridge::frb(sync)]
pub fn signs_for(sign_public_key: String, sign_pkcs8: Vec<u8>, user_id: String) -> bool {
    signing(&sign_pkcs8).map(|k| sign::signs_for(&sign_public_key, &k, &user_id)).unwrap_or(false)
}

/// e2ee.js sign(): base64 of r || s.
#[flutter_rust_bridge::frb(sync)]
pub fn sign_text(sign_pkcs8: Vec<u8>, text: String) -> Result<String, String> {
    Ok(sign::sign(&signing(&sign_pkcs8)?, &text))
}

/// e2ee.js verifyAny(): the index of the first key that verifies, or None.
#[flutter_rust_bridge::frb(sync)]
pub fn verify_text(sign_public_keys: Vec<String>, text: String, signature: String) -> Option<u32> {
    let pubs: Vec<&str> = sign_public_keys.iter().map(String::as_str).collect();
    sign::verify_any(&pubs, &text, &signature).map(|i| i as u32)
}

// --------------------------------------------------------------------------------------------- post-quantum key

/// The ML-KEM-768 public key of a seed (e2ee.js pqKeyPair(seed).publicKey), base64.
#[flutter_rust_bridge::frb(sync)]
pub fn pq_public_key(pq_seed: Vec<u8>) -> Result<String, String> {
    let s = seed64(&pq_seed)?;
    Ok(mlkem::PqKeyPair::from_seed(&s).public_key().to_b64())
}

/// The fingerprint the server lists as `user.pq` (e2ee.js pqFingerprint), or None for a key that is not one.
#[flutter_rust_bridge::frb(sync)]
pub fn pq_fingerprint(pq_public_key: String) -> Option<String> {
    dm::pq_fingerprint(&pq_public_key)
}

/// e2ee.js signPqKey().
#[flutter_rust_bridge::frb(sync)]
pub fn sign_pq_key(
    sign_pkcs8: Vec<u8>,
    user_id: String,
    public_key: String,
    pq_public_key: String,
) -> Result<String, String> {
    Ok(sign::sign_pq_key(&signing(&sign_pkcs8)?, &user_id, &public_key, &pq_public_key))
}

/// e2ee.js verifyPqKey() against any of the given signing keys (best first): the index of the one that signed it.
#[flutter_rust_bridge::frb(sync)]
pub fn verify_pq_key(
    sign_public_keys: Vec<String>,
    user_id: String,
    public_key: String,
    pq_public_key: String,
    signature: String,
) -> Option<u32> {
    let pubs: Vec<&str> = sign_public_keys.iter().map(String::as_str).collect();
    sign::verify_pq_key(&pubs, &user_id, &public_key, &pq_public_key, &signature).map(|i| i as u32)
}

// ---------------------------------------------------------------------------------------------------------- DMs

/// secure.js encryptDm's choice of format: "d3" or "d2", or an error ("need_password", "peer_pq_missing").
#[flutter_rust_bridge::frb(sync)]
pub fn dm_write_format(peer_pq_verified: bool, own_pq_seed: bool, dm_seen_pq: bool) -> Result<String, String> {
    use cindrly_keys::dm::{DmWrite, DmWriteRefused, MyPq};
    let mine = || if own_pq_seed { MyPq::Key } else { MyPq::None };
    match cindrly_keys::dm::dm_write_format(peer_pq_verified, mine, dm_seen_pq) {
        Ok(DmWrite::D3) => Ok("d3".into()),
        Ok(DmWrite::D2) => Ok("d2".into()),
        Err(DmWriteRefused::NeedPassword) => Err("need_password".into()),
        // With only these three inputs, `untrusted` means the peer's checked post-quantum key is missing.
        Err(DmWriteRefused::Untrusted) => Err("peer_pq_missing".into()),
        Err(other) => Err(format!("{other:?}")),
    }
}

/// e2ee.js encryptDm3(): a d3 from me to the peer. The peer's keys must already be the trusted ones (their
/// post-quantum key verified with their signing key).
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn encrypt_d3(
    dm_id: String,
    my_id: String,
    identity_pkcs8: Vec<u8>,
    public_key: String,
    pq_seed: Vec<u8>,
    peer_id: String,
    peer_public_key: String,
    peer_pq_public_key: String,
    payload_json: String,
) -> Result<String, String> {
    let id = secret(&identity_pkcs8)?;
    let my_pq = pq_public_key(pq_seed)?;
    dm::encrypt_d3(&dm::D3Write {
        dm_id: &dm_id,
        author_id: &my_id,
        my_secret: &id,
        my_pub_b64: &public_key,
        my_pq_b64: &my_pq,
        peer_id: &peer_id,
        peer_pub_b64: &peer_public_key,
        peer_pq_b64: &peer_pq_public_key,
        payload_json: &payload_json,
    })
    .map_err(err)
}

/// e2ee.js encryptDm(): a d2 (P-256 only), for a DM the policy allows it in (dm_write_format).
#[flutter_rust_bridge::frb(sync)]
pub fn encrypt_d2(
    dm_id: String,
    my_id: String,
    identity_pkcs8: Vec<u8>,
    peer_public_key: String,
    payload_json: String,
) -> Result<String, String> {
    dm::encrypt_d2(&secret(&identity_pkcs8)?, &peer_public_key, &dm_id, &my_id, &payload_json).map_err(err)
}

/// An opened DM: the payload's JSON text, its format ("d3", "d2" or "v1") and which of the author's candidate keys
/// opened it (index into the list given).
pub struct OpenedDm {
    pub json: String,
    pub format: String,
    pub key_index: u32,
}

/// secure.js openDm: a d3, d2 or v1 DM. `author_public_keys`: the identity keys the author may have written it with,
/// best first (for my own message: my own key; for a d2/v1 these are the peer's keys, tried in turn).
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn decrypt_dm(
    text: String,
    dm_id: String,
    author_id: String,
    my_id: String,
    identity_pkcs8: Vec<u8>,
    public_key: String,
    pq_seed: Option<Vec<u8>>,
    author_public_keys: Vec<String>,
    peer_public_keys: Vec<String>,
) -> Result<OpenedDm, String> {
    let id = secret(&identity_pkcs8)?;
    if dm::is_d3(&text) {
        let seed = seed64(pq_seed.as_deref().ok_or("need_password")?)?;
        let pair = mlkem::PqKeyPair::from_seed(&seed);
        let pubs: Vec<&str> = author_public_keys.iter().map(String::as_str).collect();
        let o = dm::decrypt_d3(&dm::D3Read {
            text: &text,
            dm_id: &dm_id,
            author_id: &author_id,
            my_id: &my_id,
            my_secret: &id,
            my_pub_b64: &public_key,
            my_pq: &pair,
            author_pubs: &pubs,
        })
        .map_err(err)?;
        return Ok(OpenedDm { json: o.json, format: "d3".into(), key_index: o.index as u32 });
    }
    // d2 and v1 are keyed by the other person's identity key, whoever wrote it.
    let mut last = "no key".to_string();
    for (i, peer) in peer_public_keys.iter().enumerate() {
        match dm::decrypt_dm(&id, peer, &dm_id, &author_id, &text) {
            Ok(o) => {
                return Ok(OpenedDm {
                    json: o.json,
                    format: if o.legacy { "v1".into() } else { "d2".into() },
                    key_index: i as u32,
                })
            }
            Err(e) => last = e.to_string(),
        }
    }
    Err(last)
}

// ---------------------------------------------------------------------------------- group keys and channel messages

/// A new 32-byte group key (e2ee.js newGroupKey).
#[flutter_rust_bridge::frb(sync)]
pub fn new_group_key() -> Vec<u8> {
    group::new_group_key().to_vec()
}

/// e2ee.js keyCheck(raw, serverId, epoch).
#[flutter_rust_bridge::frb(sync)]
pub fn key_check(raw: Vec<u8>, server_id: String, epoch: u64) -> String {
    group::key_check(&raw, &server_id, epoch)
}

/// e2ee.js wrapGroupKey(): w2 when the recipient's verified ML-KEM key is given, else w1 (whether w1 is allowed is the
/// trust policy's decision).
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn wrap_group_key(
    raw: Vec<u8>,
    server_id: String,
    epoch: u64,
    recipient_id: String,
    recipient_public_key: String,
    recipient_pq_public_key: Option<String>,
    wrapper_id: String,
    sign_pkcs8: Vec<u8>,
) -> Result<String, String> {
    let raw = key32(&raw, "group key")?;
    let pq = match recipient_pq_public_key {
        Some(p) => Some(mlkem::PqPublicKey::from_b64(&p).map_err(err)?),
        None => None,
    };
    group::wrap_group_key(&group::Wrap {
        raw: &raw,
        server_id: &server_id,
        epoch,
        recipient_id: &recipient_id,
        recipient_pub: &recipient_public_key,
        recipient_pq: pq.as_ref(),
        wrapper_id: &wrapper_id,
        sign_key: &signing(&sign_pkcs8)?,
    })
    .map_err(err)
}

/// An opened group key: the key, "w1" or "w2", and which of the wrapper's signing keys signed it.
pub struct UnwrappedKey {
    pub raw: Vec<u8>,
    pub format: String,
    pub signed_by: u32,
}

/// e2ee.js unwrapGroupKey(): the wrapper's signature is checked first (against `wrapper_sign_public_keys`, best
/// first), then the key is opened. The key check (key_check) is the caller's next step.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn unwrap_group_key(
    wrapped: String,
    server_id: String,
    epoch: u64,
    my_id: String,
    identity_pkcs8: Vec<u8>,
    public_key: String,
    pq_seed: Option<Vec<u8>>,
    wrapper_id: String,
    wrapper_sign_public_keys: Vec<String>,
) -> Result<UnwrappedKey, String> {
    let id = secret(&identity_pkcs8)?;
    let pair = match pq_seed {
        Some(s) => Some(mlkem::PqKeyPair::from_seed(&*seed64(&s)?)),
        None => None,
    };
    let pubs: Vec<&str> = wrapper_sign_public_keys.iter().map(String::as_str).collect();
    let me = group::Recipient { id: &my_id, secret: &id, public_key_b64: &public_key, pq: pair.as_ref() };
    let u = group::unwrap_group_key(&wrapped, &server_id, epoch, &me, &wrapper_id, &pubs).map_err(err)?;
    Ok(UnwrappedKey {
        raw: u.raw.to_vec(),
        format: match u.format {
            group::WrapFormat::W1 => "w1".into(),
            group::WrapFormat::W2 => "w2".into(),
        },
        signed_by: u.signed_by as u32,
    })
}

/// e2ee.js encryptGroup(): a signed c2 channel message.
#[flutter_rust_bridge::frb(sync)]
pub fn encrypt_c2(
    raw: Vec<u8>,
    channel_id: String,
    epoch: u64,
    author_id: String,
    sign_pkcs8: Vec<u8>,
    payload_json: String,
) -> Result<String, String> {
    let raw = key32(&raw, "group key")?;
    channel::encrypt_group(&raw, &channel_id, epoch, &author_id, &signing(&sign_pkcs8)?, &payload_json).map_err(err)
}

/// The epoch a c2 says it was written in (e2ee.js groupEpoch), to pick its key.
#[flutter_rust_bridge::frb(sync)]
pub fn c2_epoch(text: String) -> Option<u64> {
    channel::group_epoch(&text)
}

/// An opened channel message: the payload as JSON text, and which of the author's signing keys signed it (None: it
/// opened but is not verified as theirs, shown flagged as on the web).
pub struct OpenedGroupMessage {
    pub json: String,
    pub signed_by: Option<u32>,
}

/// e2ee.js decryptGroup().
#[flutter_rust_bridge::frb(sync)]
pub fn decrypt_c2(
    raw: Vec<u8>,
    channel_id: String,
    author_id: String,
    author_sign_public_keys: Vec<String>,
    text: String,
) -> Result<OpenedGroupMessage, String> {
    let raw = key32(&raw, "group key")?;
    let pubs: Vec<&str> = author_sign_public_keys.iter().map(String::as_str).collect();
    let m = channel::decrypt_group(&raw, &channel_id, &author_id, &pubs, &text).map_err(err)?;
    Ok(OpenedGroupMessage { json: m.payload.to_string(), signed_by: m.signed_by.map(|i| i as u32) })
}

// ------------------------------------------------------------------------------------------------- payloads

/// A new message's payload as JSON text: `{"t": text, ...binding.js bindNew}` (u, r, th, ts, v), in the web client's
/// key order. `at_ms` is the server's clock as the app knows it.
#[flutter_rust_bridge::frb(sync)]
pub fn message_payload(text: String, reply_to: Option<String>, thread_id: Option<String>, at_ms: f64) -> String {
    let mut m = serde_json::Map::new();
    m.insert("t".into(), serde_json::Value::String(text));
    m.extend(binding::bind_new(reply_to.as_deref(), thread_id.as_deref(), at_ms, false).to_json());
    serde_json::Value::Object(m).to_string()
}

// ----------------------------------------------------------------------------------------------- robot check

/// Solves the server's proof of work (GET /api/captcha) on every core: the smallest nonce, as the web worker finds.
pub fn solve_captcha(salt: String, difficulty: u32) -> Result<u64, String> {
    captcha::solve(&salt, difficulty, 0).map_err(err)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn identity_round_trip_and_signing() {
        let wk = vec![7u8; 32];
        let n = create_identity(wk.clone()).unwrap();
        let o = open_identity(wk.clone(), n.enc_private_key.clone()).unwrap();
        assert_eq!(o.public_key, n.public_key);
        assert_eq!(o.pq_seed.as_deref(), Some(&n.pq_seed[..]));
        assert!(owns_public_key(o.identity_pkcs8.clone(), n.public_key.clone()));
        let sk = create_signing_key(o.identity_pkcs8.clone(), n.public_key.clone()).unwrap();
        let back = unwrap_signing_key(o.identity_pkcs8.clone(), n.public_key.clone(), sk.enc_sign_private_key).unwrap();
        assert!(signs_for(sk.sign_public_key.clone(), back.clone(), "u1".into()));
        let pq = pq_public_key(n.pq_seed.clone()).unwrap();
        let sig = sign_pq_key(back, "u1".into(), n.public_key.clone(), pq.clone()).unwrap();
        assert_eq!(verify_pq_key(vec![sk.sign_public_key], "u1".into(), n.public_key, pq, sig), Some(0));
        let new_wk = vec![9u8; 32];
        let re = rewrap_private_key(wk, new_wk.clone(), n.enc_private_key).unwrap();
        assert!(open_identity(new_wk, re).is_ok());
    }

    #[test]
    fn a_legacy_identity_has_no_seed_until_the_upgrade_puts_one_in() {
        let wk = vec![5u8; 32];
        let l = create_legacy_identity(wk.clone()).unwrap();
        let o = open_identity(wk.clone(), l.enc_private_key.clone()).unwrap();
        assert_eq!(o.public_key, l.public_key);
        assert!(o.pq_seed.is_none(), "an envelope from before the post-quantum key");
        let up = add_pq_to_envelope(wk.clone(), l.enc_private_key).unwrap();
        let o2 = open_identity(wk, up.enc_private_key).unwrap();
        assert_eq!(o2.public_key, l.public_key, "the same identity key");
        assert_eq!(o2.pq_seed.as_deref(), Some(&up.pq_seed[..]));
    }

    struct Person {
        id: String,
        public_key: String,
        identity: Vec<u8>,
        seed: Vec<u8>,
        sign_pub: String,
        sign: Vec<u8>,
    }

    fn person(id: &str) -> Person {
        let n = create_identity(vec![1u8; 32]).unwrap();
        let sk = create_signing_key(n.identity_pkcs8.clone(), n.public_key.clone()).unwrap();
        Person {
            id: id.into(),
            public_key: n.public_key,
            identity: n.identity_pkcs8,
            seed: n.pq_seed,
            sign_pub: sk.sign_public_key,
            sign: sk.sign_pkcs8,
        }
    }

    #[test]
    fn d3_both_ways_and_own_copy() {
        let (a, b) = (person("a"), person("b"));
        let payload = message_payload("hi".into(), None, None, 1.7e12);
        let text = encrypt_d3(
            "dm1".into(),
            a.id.clone(),
            a.identity.clone(),
            a.public_key.clone(),
            a.seed.clone(),
            b.id.clone(),
            b.public_key.clone(),
            pq_public_key(b.seed.clone()).unwrap(),
            payload.clone(),
        )
        .unwrap();
        let open = |who: &Person| {
            decrypt_dm(
                text.clone(),
                "dm1".into(),
                a.id.clone(),
                who.id.clone(),
                who.identity.clone(),
                who.public_key.clone(),
                Some(who.seed.clone()),
                vec![a.public_key.clone()],
                vec![],
            )
        };
        assert_eq!(open(&b).unwrap().json, payload);
        assert_eq!(open(&a).unwrap().format, "d3");
        assert!(decrypt_dm(
            text.clone(),
            "dm2".into(),
            a.id.clone(),
            b.id.clone(),
            b.identity.clone(),
            b.public_key.clone(),
            Some(b.seed.clone()),
            vec![a.public_key.clone()],
            vec![]
        )
        .is_err());
    }

    #[test]
    fn group_key_and_c2() {
        let (a, b) = (person("a"), person("b"));
        let raw = new_group_key();
        let w = wrap_group_key(
            raw.clone(),
            "s1".into(),
            3,
            b.id.clone(),
            b.public_key.clone(),
            Some(pq_public_key(b.seed.clone()).unwrap()),
            a.id.clone(),
            a.sign.clone(),
        )
        .unwrap();
        let u = unwrap_group_key(
            w,
            "s1".into(),
            3,
            b.id.clone(),
            b.identity.clone(),
            b.public_key.clone(),
            Some(b.seed.clone()),
            a.id.clone(),
            vec![a.sign_pub.clone()],
        )
        .unwrap();
        assert_eq!((u.raw.clone(), u.format.as_str()), (raw.clone(), "w2"));
        assert_eq!(key_check(u.raw.clone(), "s1".into(), 3), key_check(raw.clone(), "s1".into(), 3));
        let c = encrypt_c2(raw.clone(), "c1".into(), 3, a.id.clone(), a.sign.clone(), r#"{"t":"x"}"#.into()).unwrap();
        assert_eq!(c2_epoch(c.clone()), Some(3));
        let m =
            decrypt_c2(raw.clone(), "c1".into(), a.id.clone(), vec![b.sign_pub.clone(), a.sign_pub.clone()], c.clone())
                .unwrap();
        assert_eq!((m.json.as_str(), m.signed_by), (r#"{"t":"x"}"#, Some(1)));
        let m = decrypt_c2(raw, "c1".into(), a.id.clone(), vec![b.sign_pub], c).unwrap();
        assert_eq!(m.signed_by, None);
    }

    #[test]
    fn payload_has_the_binding_fields() {
        let p: serde_json::Value =
            serde_json::from_str(&message_payload("x".into(), Some("m1".into()), None, 5.0)).unwrap();
        let keys: Vec<&String> = p.as_object().unwrap().keys().collect();
        assert_eq!(keys, ["t", "u", "r", "th", "ts", "v"]);
        assert_eq!(p["ts"], 5);
        assert_eq!(p["r"], "m1");
    }
}
