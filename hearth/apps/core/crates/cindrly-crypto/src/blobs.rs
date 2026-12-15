//! Encrypted things that are not messages: the personal vault and chat backgrounds.
//!
//! **Personal vault** `x1:<iv>:<ct>` (e2ee.js:371-385). Only your own identity key makes its key:
//! `vaultKey = HKDF-SHA256(ECDH(identity private, identity public).x, salt "hearth-vault-salt", info "hearth-vault-v1")`.
//! The plaintext is `padded(JSON)` and the associated data `hearth-vault|<kind>|<id>`, so the server cannot swap or
//! relabel items. My Reels (`myreels`), personal nicknames (`nicknames`), the word filter (`wordfilter`), saved-message
//! notes (`saved`), scheduled drafts (`scheduled`, id `<ref>|<key>|<thread>`), soundboard sounds and layout (`sound`,
//! `sound-layout`) and Recall all use it; none has a format of its own. Lists (My Reels, nicknames, word filter) are
//! `{ v: 1, n, <list>, pad }` with `pad` spaces making the JSON a multiple of a fixed size (`pad_vault_body`) before
//! padded() adds its own step.
//!
//! **Chat backgrounds** (e2ee.js:708-778, secure.js cleanLook). The payload `{ bg, dim }` is JSON padded with spaces to
//! exactly 512 bytes (`LOOK_BYTES`; not padded()).
//! - group chat `lkc1:<epoch>:<salt>:<iv>:<ct>:<sig>`: key HKDF(raw group key, salt, "hearth-look-v1|<serverId>"),
//!   associated data `hearth-lkc1|<serverId>|<epoch>|<version>|<author>`, ECDSA P-256 (raw r||s) over
//!   `<aad>|<epoch>:<salt>:<iv>:<ct>` by the author's signing key.
//! - DM `lkd1:<salt>:<iv>:<ct>`: key HKDF(ECDH(me, them).x, salt, "hearth-dm-look-v1|<dmId>"), associated data
//!   `hearth-lkd1|<dmId>|<version>|<author>`. Not signed.
//!
//! The version is the server's count of changes (1 to 10^9); sealed in, an older background cannot come back as a
//! newer one. Base64 is read as `atob` reads it, and texts are split on ':' as JavaScript splits them.

use crate::{b64, jscompat, Error};
use aes_gcm::{
    aead::{rand_core::RngCore, Aead, KeyInit, OsRng, Payload},
    Aes256Gcm, Nonce,
};
use hkdf::Hkdf;
use p256::{
    ecdsa::{signature::Signer, signature::Verifier, Signature, SigningKey, VerifyingKey},
    pkcs8::DecodePublicKey,
    PublicKey, SecretKey,
};
use serde_json::{Map, Value};
use sha2::Sha256;
use zeroize::Zeroizing;

/// Every background is this long before encryption (e2ee.js LOOK_BYTES).
pub const LOOK_BYTES: usize = 512;
/// The highest background version e2ee.js takes.
pub const LOOK_VERSION_MAX: u64 = 1_000_000_000;
/// Vault kinds as the web client writes them.
pub const KIND_MY_REELS: &str = "myreels";
pub const KIND_NICKNAMES: &str = "nicknames";
pub const KIND_WORD_FILTER: &str = "wordfilter";
pub const KIND_SAVED: &str = "saved";
pub const KIND_SCHEDULED: &str = "scheduled";
pub const KIND_SOUND: &str = "sound";
pub const KIND_SOUND_LAYOUT: &str = "sound-layout";
/// What each list is padded to a multiple of (my-reels.js, personal-names.js, wordfilter-app.js PAD).
pub const MY_REELS_PAD: usize = 16384;
pub const NICKNAMES_PAD: usize = 4096;
pub const WORD_FILTER_PAD: usize = 8192;
/// The largest sealed list the server keeps (my-reels.js, personal-names.js SEALED_MAX), in characters of the x1 text.
pub const MY_REELS_SEALED_MAX: usize = 512 * 1024;
pub const NICKNAMES_SEALED_MAX: usize = 320 * 1024;

fn random<const N: usize>() -> [u8; N] {
    let mut b = [0u8; N];
    OsRng.fill_bytes(&mut b);
    b
}

fn hkdf32(ikm: &[u8], salt: &[u8], info: &str) -> Zeroizing<[u8; 32]> {
    let mut out = Zeroizing::new([0u8; 32]);
    Hkdf::<Sha256>::new(Some(salt), ikm).expand(info.as_bytes(), out.as_mut()).expect("32 bytes is a valid length");
    out
}

fn gcm_seal(key: &[u8; 32], iv: &[u8; 12], plain: &[u8], aad: &str) -> Vec<u8> {
    Aes256Gcm::new(key.into())
        .encrypt(Nonce::from_slice(iv), Payload { msg: plain, aad: aad.as_bytes() })
        .expect("AES-GCM seals anything below 64 GiB")
}

fn gcm_open(key: &[u8; 32], iv_b64: &str, ct_b64: &str, aad: &str) -> Result<Zeroizing<Vec<u8>>, Error> {
    let iv = jscompat::atob(iv_b64)?;
    // WebCrypto would also take another IV length; no Cindrly client makes one.
    if iv.len() != 12 {
        return Err(Error::Format("iv length"));
    }
    let ct = jscompat::atob(ct_b64)?;
    Aes256Gcm::new(key.into())
        .decrypt(Nonce::from_slice(&iv), Payload { msg: &ct, aad: aad.as_bytes() })
        .map(Zeroizing::new)
        .map_err(|_| Error::Auth)
}

/// e2ee.js padded(): the JSON, then spaces up to the next 256-byte step (1 KiB from 4 KiB), always at least one.
pub(crate) fn padded(json: &str) -> Zeroizing<Vec<u8>> {
    let n = json.len();
    let step = if n < 4096 { 256 } else { 1024 };
    let mut out = Zeroizing::new(vec![0x20u8; (n + 1).div_ceil(step) * step]);
    out[..n].copy_from_slice(json.as_bytes());
    out
}

/// The raw 32-byte ECDH x-coordinate, as WebCrypto deriveBits(256) gives it.
fn ecdh_x(me: &SecretKey, them: &PublicKey) -> Zeroizing<[u8; 32]> {
    let shared = p256::ecdh::diffie_hellman(me.to_nonzero_scalar(), them.as_affine());
    let mut out = Zeroizing::new([0u8; 32]);
    out.copy_from_slice(shared.raw_secret_bytes());
    out
}

/// A P-256 public key as e2ee.js imports it: SPKI in base64.
pub(crate) fn spki_public(b64key: &str) -> Result<PublicKey, Error> {
    let der = jscompat::atob(b64key)?;
    PublicKey::from_public_key_der(&der).map_err(|_| Error::Invalid("public key"))
}

// ------------------------------------------------------------------------------------------------ personal vault

/// The personal vault key (wiped on drop).
pub struct VaultKey(Zeroizing<[u8; 32]>);

impl std::fmt::Debug for VaultKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("VaultKey(..)")
    }
}

/// e2ee.js vaultKey(myPriv, myPub) for your own identity key.
pub fn vault_key(identity: &SecretKey) -> VaultKey {
    let x = ecdh_x(identity, &identity.public_key());
    VaultKey(hkdf32(x.as_ref(), b"hearth-vault-salt", "hearth-vault-v1"))
}

fn vault_aad(kind: &str, id: &str) -> String {
    format!("hearth-vault|{kind}|{id}")
}

/// e2ee.js sealVault: `x1:` + base64(iv) + ':' + base64(ct) of padded(JSON.stringify(payload)).
pub fn seal_vault(key: &VaultKey, kind: &str, id: &str, payload: &Value) -> String {
    seal_vault_iv(key, &random(), kind, id, payload)
}

pub(crate) fn seal_vault_iv(key: &VaultKey, iv: &[u8; 12], kind: &str, id: &str, payload: &Value) -> String {
    let plain = padded(&jscompat::stringify(payload));
    format!("x1:{}:{}", b64(iv), b64(&gcm_seal(&key.0, iv, &plain, &vault_aad(kind, id))))
}

/// e2ee.js openVault.
pub fn open_vault(key: &VaultKey, kind: &str, id: &str, text: &str) -> Result<Value, Error> {
    let rest = text.strip_prefix("x1:").ok_or(Error::Format("not x1"))?;
    // openBytes: sealed.split(':') and the first two parts; more are ignored, as there.
    let mut parts = rest.split(':');
    let (iv, ct) = (parts.next().unwrap_or(""), parts.next().ok_or(Error::Format("x1: no ':'"))?);
    jscompat::parse_text(&gcm_open(&key.0, iv, ct, &vault_aad(kind, id))?)
}

/// Sets `pad` in a list's body so its JSON is a multiple of `step` bytes (my-reels.js, personal-names.js,
/// wordfilter-app.js save()): `pad` counts in the size as "" first, then gets that many spaces more. A `step` of 0
/// means no padding (`pad` is ""), never a panic.
pub fn pad_vault_body(body: &mut Map<String, Value>, step: usize) {
    body.insert("pad".into(), Value::String(String::new()));
    if step == 0 {
        return;
    }
    let size = jscompat::stringify(&Value::Object(body.clone())).len();
    body.insert("pad".into(), Value::String(" ".repeat((step - size % step) % step)));
}

// ------------------------------------------------------------------------------------------------ chat backgrounds

fn check_version(version: u64) -> Result<u64, Error> {
    if (1..=LOOK_VERSION_MAX).contains(&version) {
        Ok(version)
    } else {
        Err(Error::Invalid("background version"))
    }
}

fn look_bytes(payload: &Value) -> Result<Zeroizing<Vec<u8>>, Error> {
    let json = jscompat::stringify(payload);
    if json.len() > LOOK_BYTES {
        return Err(Error::Invalid("background too big"));
    }
    let mut out = Zeroizing::new(vec![0x20u8; LOOK_BYTES]);
    out[..json.len()].copy_from_slice(json.as_bytes());
    Ok(out)
}

fn open_look_bytes(bytes: &[u8]) -> Result<Value, Error> {
    if bytes.len() != LOOK_BYTES {
        return Err(Error::Invalid("background length"));
    }
    jscompat::parse_text(bytes)
}

fn is_epoch(s: &str) -> bool {
    // ^[1-9][0-9]{0,8}$
    (1..=9).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_digit()) && !s.starts_with('0')
}

/// e2ee.js lookEpoch: the key epoch an lkc1 text says it was sealed with, or None for anything else.
pub fn look_epoch(text: &str) -> Option<u32> {
    let mut p = text.split(':');
    if p.next() != Some("lkc1") {
        return None;
    }
    p.next().filter(|e| is_epoch(e)).and_then(|e| e.parse().ok())
}

fn group_look_aad(server_id: &str, epoch: &str, version: u64, author_id: &str) -> String {
    format!("hearth-lkc1|{server_id}|{epoch}|{version}|{author_id}")
}

fn dm_look_aad(dm_id: &str, version: u64, author_id: &str) -> String {
    format!("hearth-lkd1|{dm_id}|{version}|{author_id}")
}

/// A background sealed for a group chat (e2ee.js encryptGroupLook). `raw` is the group's key for `epoch`.
pub struct GroupLook<'a> {
    pub raw: &'a [u8],
    pub server_id: &'a str,
    pub version: u64,
    pub author_id: &'a str,
}

/// What a group chat's background opened to: the payload, and which of the author's signing keys (SPKI base64) signed
/// it, if any. An unsigned one still opens, as in e2ee.js; secure.js only shows it when a trusted key signed it.
#[derive(Debug, Clone, PartialEq)]
pub struct OpenedGroupLook {
    pub payload: Value,
    pub signed_by: Option<String>,
}

/// e2ee.js encryptGroupLook.
pub fn seal_group_look(g: &GroupLook, epoch: u32, sign_key: &SigningKey, payload: &Value) -> Result<String, Error> {
    seal_group_look_with(g, epoch, sign_key, payload, &random(), &random())
}

pub(crate) fn seal_group_look_with(
    g: &GroupLook,
    epoch: u32,
    sign_key: &SigningKey,
    payload: &Value,
    salt: &[u8; 32],
    iv: &[u8; 12],
) -> Result<String, Error> {
    let epoch = epoch.to_string();
    if !is_epoch(&epoch) {
        return Err(Error::Invalid("epoch"));
    }
    let aad = group_look_aad(g.server_id, &epoch, check_version(g.version)?, g.author_id);
    let key = hkdf32(g.raw, salt, &format!("hearth-look-v1|{}", g.server_id));
    let ct = gcm_seal(&key, iv, &look_bytes(payload)?, &aad);
    let body = format!("{epoch}:{}:{}:{}", b64(salt), b64(iv), b64(&ct));
    let sig: Signature = sign_key.sign(format!("{aad}|{body}").as_bytes());
    Ok(format!("lkc1:{body}:{}", b64(&sig.to_bytes())))
}

/// e2ee.js verify(): an ECDSA P-256 SHA-256 signature in raw r||s (64 bytes, base64) by a key in SPKI base64. High-S
/// signatures are valid, as WebCrypto takes them; DER signatures are not.
pub fn verify_signature(sign_pub_b64: &str, text: &str, sig_b64: &str) -> bool {
    if sign_pub_b64.is_empty() || sig_b64.is_empty() {
        return false;
    }
    let (Ok(der), Ok(sig)) = (jscompat::atob(sign_pub_b64), jscompat::atob(sig_b64)) else { return false };
    let Ok(key) = VerifyingKey::from_public_key_der(&der) else { return false };
    let Ok(sig) = Signature::from_slice(&sig) else { return false };
    key.verify(text.as_bytes(), &sig).is_ok()
}

/// e2ee.js decryptGroupLook. `author_sign_pubs`: the author's signing keys, best first.
pub fn open_group_look(g: &GroupLook, author_sign_pubs: &[&str], text: &str) -> Result<OpenedGroupLook, Error> {
    let parts: Vec<&str> = text.split(':').collect();
    let [v, epoch, salt, iv, ct, sig] = parts[..] else { return Err(Error::Format("lkc1 parts")) };
    if v != "lkc1" || !is_epoch(epoch) {
        return Err(Error::Format("not lkc1"));
    }
    let aad = group_look_aad(g.server_id, epoch, check_version(g.version)?, g.author_id);
    let key = hkdf32(g.raw, &jscompat::atob(salt)?, &format!("hearth-look-v1|{}", g.server_id));
    let payload = open_look_bytes(&gcm_open(&key, iv, ct, &aad)?)?;
    let signed = format!("{aad}|{epoch}:{salt}:{iv}:{ct}");
    let signed_by = author_sign_pubs.iter().find(|k| verify_signature(k, &signed, sig)).map(|k| k.to_string());
    Ok(OpenedGroupLook { payload, signed_by })
}

/// A background sealed for a DM (e2ee.js encryptDmLook / decryptDmLook).
pub struct DmLook<'a> {
    pub me: &'a SecretKey,
    /// The other person's identity key, SPKI base64.
    pub their_pub: &'a str,
    pub dm_id: &'a str,
    pub version: u64,
    pub author_id: &'a str,
}

fn dm_look_key(d: &DmLook, salt: &[u8]) -> Result<Zeroizing<[u8; 32]>, Error> {
    let x = ecdh_x(d.me, &spki_public(d.their_pub)?);
    Ok(hkdf32(x.as_ref(), salt, &format!("hearth-dm-look-v1|{}", d.dm_id)))
}

/// e2ee.js encryptDmLook.
pub fn seal_dm_look(d: &DmLook, payload: &Value) -> Result<String, Error> {
    seal_dm_look_with(d, payload, &random(), &random())
}

pub(crate) fn seal_dm_look_with(d: &DmLook, payload: &Value, salt: &[u8; 32], iv: &[u8; 12]) -> Result<String, Error> {
    let aad = dm_look_aad(d.dm_id, check_version(d.version)?, d.author_id);
    let ct = gcm_seal(&*dm_look_key(d, salt)?, iv, &look_bytes(payload)?, &aad);
    Ok(format!("lkd1:{}:{}:{}", b64(salt), b64(iv), b64(&ct)))
}

/// e2ee.js decryptDmLook.
pub fn open_dm_look(d: &DmLook, text: &str) -> Result<Value, Error> {
    let parts: Vec<&str> = text.split(':').collect();
    let [v, salt, iv, ct] = parts[..] else { return Err(Error::Format("lkd1 parts")) };
    if v != "lkd1" {
        return Err(Error::Format("not lkd1"));
    }
    let aad = dm_look_aad(d.dm_id, check_version(d.version)?, d.author_id);
    open_look_bytes(&gcm_open(&*dm_look_key(d, &jscompat::atob(salt)?)?, iv, ct, &aad)?)
}

/// Picture types a background may be (secure.js LOOK_TYPES), and how dark it may be made (LOOK_DIM_MAX).
pub const LOOK_TYPES: [&str; 5] = ["image/jpeg", "image/png", "image/webp", "image/gif", "image/avif"];
pub const LOOK_DIM_MAX: f64 = 0.8;

/// Math.round: the nearest integer, halves up.
fn js_round(x: f64) -> f64 {
    let f = x.floor();
    if x - f >= 0.5 {
        f + 1.0
    } else {
        f
    }
}

/// secure.js cleanLook: `{ bg, dim }` with bg a preset `{ kind: "preset", preset }` or a picture
/// `{ kind: "image", url, k, w, h, type }`; None for anything else, so nothing else in a payload reaches the screen.
pub fn clean_look(p: &Value) -> Option<Value> {
    let Value::Object(p) = p else { return None };
    let Some(Value::Object(b)) = p.get("bg") else { return None };
    let d = p.get("dim").and_then(Value::as_f64).filter(|d| d.is_finite()).unwrap_or(0.0);
    let dim = jscompat::num(js_round(d.clamp(0.0, LOOK_DIM_MAX) * 100.0) / 100.0);
    let s = |k: &str| b.get(k).and_then(Value::as_str);
    let mut out = Map::new();
    let mut bg = Map::new();
    match s("kind") {
        Some("preset") => {
            let preset = s("preset")?;
            // ^[a-z][a-z0-9-]{0,31}$
            let ok = (1..=32).contains(&preset.len())
                && preset.as_bytes()[0].is_ascii_lowercase()
                && preset.bytes().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-');
            if !ok {
                return None;
            }
            bg.insert("kind".into(), "preset".into());
            bg.insert("preset".into(), preset.into());
        }
        Some("image") => {
            let url = s("url")?;
            let k = s("k")?;
            let ty = s("type")?;
            // ^/uploads/[a-z0-9]{1,80}\.bin$
            let url_ok = url.strip_prefix("/uploads/").and_then(|r| r.strip_suffix(".bin")).is_some_and(|id| {
                (1..=80).contains(&id.len()) && id.bytes().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
            });
            if !url_ok || !is_file_key(k) || !LOOK_TYPES.contains(&ty) {
                return None;
            }
            // Number.isInteger(n) && 0 <= n <= 20000, else 0.
            let px = |key: &str| {
                let n = b.get(key).and_then(Value::as_f64).filter(|n| n.fract() == 0.0 && (0.0..=20000.0).contains(n));
                jscompat::num(n.unwrap_or(0.0))
            };
            bg.insert("kind".into(), "image".into());
            bg.insert("url".into(), url.into());
            bg.insert("k".into(), k.into());
            bg.insert("w".into(), px("w"));
            bg.insert("h".into(), px("h"));
            bg.insert("type".into(), ty.into());
        }
        _ => return None,
    }
    out.insert("bg".into(), Value::Object(bg));
    out.insert("dim".into(), dim);
    Some(Value::Object(out))
}

/// `^[A-Za-z0-9+/]{43}=$`: a 32-byte file key as e2ee.js encryptFile writes it.
pub fn is_file_key(k: &str) -> bool {
    k.len() == 44 && k.ends_with('=') && k[..43].bytes().all(|c| c.is_ascii_alphanumeric() || c == b'+' || c == b'/')
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::vectors;
    use p256::pkcs8::DecodePrivateKey;
    use serde_json::json;

    fn arr<const N: usize>(b64s: &str) -> [u8; N] {
        jscompat::atob(b64s).unwrap().try_into().unwrap()
    }
    fn secret(v: &Value) -> SecretKey {
        SecretKey::from_pkcs8_der(&crate::unb64(v["pkcs8"].as_str().unwrap()).unwrap()).unwrap()
    }
    fn s(v: &Value) -> &str {
        v.as_str().unwrap()
    }

    #[test]
    fn padded_steps_like_e2ee_js() {
        let v = vectors("blobs.json");
        for c in v["padded"].as_array().unwrap() {
            let n = c["n"].as_u64().unwrap() as usize;
            assert_eq!(padded(&"x".repeat(n)).len() as u64, c["len"].as_u64().unwrap(), "n={n}");
        }
    }

    #[test]
    fn vault_matches_e2ee_js() {
        let v = vectors("blobs.json");
        let keys = &v["keys"];
        let key = vault_key(&secret(&keys["alice"]));
        for c in v["vault"].as_array().unwrap() {
            let text = s(&c["text"]);
            let iv = arr::<12>(text[3..].split(':').next().unwrap());
            assert_eq!(seal_vault_iv(&key, &iv, s(&c["kind"]), s(&c["id"]), &c["payload"]), text, "{}", c["kind"]);
            assert_eq!(open_vault(&key, s(&c["kind"]), s(&c["id"]), text).unwrap(), c["payload"]);
        }
        let mut body = Map::new();
        body.insert("v".into(), json!(1));
        body.insert("n".into(), json!(3));
        body.insert("names".into(), json!({"u_1": "Mum 💛"}));
        pad_vault_body(&mut body, NICKNAMES_PAD);
        assert_eq!(jscompat::stringify(&Value::Object(body)).len() % NICKNAMES_PAD, 0);
        let mut zero = Map::new();
        zero.insert("v".into(), json!(1));
        pad_vault_body(&mut zero, 0);
        assert_eq!(zero["pad"], json!(""), "step 0 pads nothing instead of dividing by zero");
        for c in v["vaultBodies"].as_array().unwrap() {
            let mut b = c["in"].as_object().unwrap().clone();
            pad_vault_body(&mut b, c["step"].as_u64().unwrap() as usize);
            assert_eq!(Value::Object(b), c["out"]);
        }
    }

    #[test]
    fn vault_items_json_parse_reads_open_here_too() {
        let v = vectors("blobs.json");
        let key = vault_key(&secret(&v["keys"]["alice"]));
        let list = v["vaultOdd"].as_array().unwrap();
        assert!(list.len() >= 6);
        for c in list {
            let got = open_vault(&key, s(&c["kind"]), s(&c["id"]), s(&c["text"]))
                .unwrap_or_else(|e| panic!("{}: e2ee.js opens it, Rust: {e}", s(&c["text"])));
            assert_eq!(jscompat::stringify(&got), s(&c["expect"]));
        }
    }

    #[test]
    fn looks_match_e2ee_js() {
        let v = vectors("blobs.json");
        let keys = &v["keys"];
        let (alice, bob) = (secret(&keys["alice"]), secret(&keys["bob"]));
        let sign = SigningKey::from(secret(&keys["aliceSign"]));
        let sign_pub = s(&keys["aliceSign"]["spki"]);
        let raw = crate::unb64(s(&keys["groupRaw"])).unwrap();
        let mut high_s = 0;
        for c in v["groupLook"].as_array().unwrap() {
            let text = s(&c["text"]);
            let p: Vec<&str> = text.split(':').collect();
            let g = GroupLook {
                raw: &raw,
                server_id: s(&c["serverId"]),
                version: c["version"].as_u64().unwrap(),
                author_id: s(&c["authorId"]),
            };
            let ours =
                seal_group_look_with(&g, p[1].parse().unwrap(), &sign, &c["payload"], &arr(p[2]), &arr(p[3])).unwrap();
            let theirs_body = text.rsplit_once(':').unwrap().0;
            assert_eq!(ours.rsplit_once(':').unwrap().0, theirs_body, "same bytes up to the signature");
            let opened = open_group_look(&g, &["", sign_pub], text).unwrap();
            assert_eq!(opened.payload, c["payload"]);
            assert_eq!(opened.signed_by.as_deref(), Some(sign_pub), "WebCrypto's signature verifies");
            let sig = crate::unb64(p[5]).unwrap();
            high_s += usize::from(sig[32] >= 0x80);
            assert_eq!(look_epoch(text), Some(p[1].parse().unwrap()));
        }
        assert!(high_s > 0, "the vectors include a high-S signature, which must verify");
        for c in v["dmLook"].as_array().unwrap() {
            let text = s(&c["text"]);
            let p: Vec<&str> = text.split(':').collect();
            let mk = |me, their| DmLook {
                me,
                their_pub: their,
                dm_id: s(&c["dmId"]),
                version: c["version"].as_u64().unwrap(),
                author_id: s(&c["authorId"]),
            };
            let from_alice = mk(&alice, s(&keys["bob"]["spki"]));
            assert_eq!(seal_dm_look_with(&from_alice, &c["payload"], &arr(p[1]), &arr(p[2])).unwrap(), text);
            assert_eq!(open_dm_look(&mk(&bob, s(&keys["alice"]["spki"])), text).unwrap(), c["payload"]);
            assert_eq!(open_dm_look(&from_alice, text).unwrap(), c["payload"], "the sender reads it too");
        }
        for c in v["cleanLook"].as_array().unwrap() {
            assert_eq!(clean_look(&c["in"]).unwrap_or(Value::Null), c["out"], "{}", c["in"]);
        }
    }

    #[test]
    fn negative_vectors_are_refused() {
        let v = vectors("blobs.json");
        let keys = &v["keys"];
        let raw = crate::unb64(s(&keys["groupRaw"])).unwrap();
        let sign_pub = s(&keys["aliceSign"]["spki"]);
        for c in v["reject"].as_array().unwrap() {
            let name = s(&c["name"]);
            let text = s(&c["text"]);
            let version = c["version"].as_u64().unwrap_or(0);
            let r = match s(&c["kind"]) {
                "vault" => {
                    let k = vault_key(&secret(&keys[s(&c["who"])]));
                    open_vault(&k, s(&c["vkind"]), s(&c["id"]), text).map(|_| ())
                }
                "lkd1" => {
                    let me = secret(&keys[s(&c["who"])]);
                    let d = DmLook {
                        me: &me,
                        their_pub: s(&c["theirPub"]),
                        dm_id: s(&c["dmId"]),
                        version,
                        author_id: s(&c["authorId"]),
                    };
                    open_dm_look(&d, text).map(|_| ())
                }
                "lkc1" => {
                    let raw = c.get("raw").map(|r| crate::unb64(s(r)).unwrap()).unwrap_or(raw.clone());
                    let g =
                        GroupLook { raw: &raw, server_id: s(&c["serverId"]), version, author_id: s(&c["authorId"]) };
                    match open_group_look(&g, &[sign_pub], text) {
                        // e2ee.js opens these but its signature check fails: unverified is the refusal.
                        Ok(o) if c["unsigned"].as_bool() == Some(true) => {
                            assert_eq!(o.signed_by, None, "{name}");
                            Err(Error::Auth)
                        }
                        r => r.map(|_| ()),
                    }
                }
                k => panic!("kind {k}"),
            };
            assert!(r.is_err(), "{name} was not refused");
        }
    }

    #[test]
    fn hostile_input_never_panics() {
        let me = SecretKey::from_slice(&[7u8; 32]).unwrap();
        let k = vault_key(&me);
        for t in ["", "x1:", "x1::", "x1:AAAA:AAAA", "x1:AAAAAAAAAAAAAAAA:", "x1:!!", "lkd1:a:b:c", "lkc1:0:a:b:c:d"] {
            assert!(open_vault(&k, "saved", "1", t).is_err());
            let d = DmLook { me: &me, their_pub: "AAAA", dm_id: "d", version: 1, author_id: "a" };
            assert!(open_dm_look(&d, t).is_err());
            let g = GroupLook { raw: b"", server_id: "s", version: 1, author_id: "a" };
            assert!(open_group_look(&g, &["", "AAAA"], t).is_err());
        }
        let d = DmLook { me: &me, their_pub: "AAAA", dm_id: "d", version: 1, author_id: "a" };
        assert!(seal_dm_look(&d, &json!({})).is_err(), "a public key that is not one");
        let g = GroupLook { raw: &[1; 32], server_id: "s", version: 0, author_id: "a" };
        let sk = SigningKey::from(me.clone());
        assert!(seal_group_look(&g, 1, &sk, &json!({})).is_err(), "version 0");
        let g = GroupLook { version: 1, ..g };
        assert!(seal_group_look(&g, 0, &sk, &json!({})).is_err(), "epoch 0");
        assert!(seal_group_look(&g, 1, &sk, &json!({ "x": "y".repeat(600) })).is_err(), "too big");
        assert!(!verify_signature("", "x", "AAAA"));
        assert_eq!(look_epoch("lkc1:01:x"), None);
        assert_eq!(look_epoch("lkc1:1234567890:x"), None);
        assert_eq!(look_epoch("c2:1:x"), None);
    }

    /// A small fuzz run in every `cargo test`: mutated vault items and backgrounds must give an error or a value.
    #[test]
    fn mutated_input_never_panics() {
        let v = vectors("blobs.json");
        let keys = &v["keys"];
        let (alice, bob) = (secret(&keys["alice"]), secret(&keys["bob"]));
        let vk = vault_key(&alice);
        let raw = crate::unb64(s(&keys["groupRaw"])).unwrap();
        let sign_pub = s(&keys["aliceSign"]["spki"]);
        let mut rng = crate::jscompat::fuzz::Rng(0xb10b5);
        let texts: Vec<(&str, String)> = ["vault", "dmLook", "groupLook"]
            .iter()
            .flat_map(|k| v[*k].as_array().unwrap().iter().map(move |c| (*k, s(&c["text"]).to_string())))
            .collect();
        let mut opened = 0;
        for i in 0..6_000 {
            let (kind, text) = &texts[i % texts.len()];
            let mut b = text.clone().into_bytes();
            rng.mutate(&mut b);
            let t = String::from_utf8_lossy(&b);
            let ok = match *kind {
                "vault" => open_vault(&vk, "saved", "m_abc123", &t).is_ok(),
                "dmLook" => {
                    let d = DmLook {
                        me: &bob,
                        their_pub: s(&keys["alice"]["spki"]),
                        dm_id: "dm_0",
                        version: 1,
                        author_id: "u_alice",
                    };
                    open_dm_look(&d, &t).is_ok()
                }
                _ => {
                    let g = GroupLook { raw: &raw, server_id: "s_0", version: 1, author_id: "u_alice" };
                    open_group_look(&g, &[sign_pub, &t], &t).is_ok()
                }
            };
            opened += usize::from(ok);
            let _ = look_epoch(&t);
            let _ = verify_signature(&t, &t, &t);
            if let Ok(j) = serde_json::from_slice::<Value>(&b) {
                let _ = clean_look(&j);
                let _ = crate::files::clean_files(&j);
            }
        }
        // Only mutations that change nothing the cipher sees (base64 padding, a trailing part x1 ignores) still open.
        assert!(opened < 600, "{opened}");
    }
}
