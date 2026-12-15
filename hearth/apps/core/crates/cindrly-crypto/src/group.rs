//! Server and group-chat keys: one random 32-byte key per server "epoch", handed to each member wrapped to their
//! identity key and signed by whoever wrapped it (e2ee.js newGroupKey, keyCheck, wrapGroupKey, wrapGroupKey2,
//! unwrapGroupKey). Group chats are servers inside, so they use the same keys.
//!
//! ```text
//! keyCheck  base64(SHA-256("hearth-key-check|" server "|" epoch "|" || raw)[0..18])
//! w1        w1:<ephemeral SPKI>:<iv>:<ct>:<signature>
//!           ctx = "hearth-gk|" server "|" epoch "|" recipient "|" wrapper
//!           key = HKDF(ECDH(eph, recipient), salt = last 32 bytes of the ephemeral SPKI (its Y), info = ctx)
//!           ct  = AES-256-GCM(key, iv, raw, aad = ctx); signature = ECDSA(wrapper, ctx "|" body)
//! w2        w2:<ephemeral SPKI>:<ML-KEM ct>:<iv>:<ct>:<signature>
//!           ctx = "hearth-gk2|" server "|" epoch "|" recipient "|" wrapper
//!           key = hybridKey("hearth-gk2", ctx, ML-KEM-768 secret, [ECDH(eph, recipient)],
//!                           transcript [eph SPKI, ML-KEM ct, recipient SPKI, recipient ML-KEM key])
//! ```
//! Readers check the signature before anything else (before the ML-KEM decapsulation for w2).
//!
//! This file also holds the primitives these formats share with the rest of e2ee.js: canonical P-256 public keys,
//! ECDH, ECDSA (IEEE P1363 r||s), ML-KEM-768 public keys with the FIPS 203 modulus check, and the hybrid combiner.

use crate::{b64, unb64, Error};
use aes_gcm::{
    aead::{Aead, KeyInit, Payload},
    Aes256Gcm, Nonce,
};
use hkdf::Hkdf;
use kem::{Decapsulate, Encapsulate};
use ml_kem::{EncodedSizeUser, KemCore, MlKem768, B32};
use p256::{
    ecdsa::{signature::RandomizedSigner, signature::Verifier, Signature, SigningKey, VerifyingKey},
    elliptic_curve::{sec1::ToEncodedPoint, subtle::ConstantTimeEq},
    PublicKey, SecretKey,
};
use rand_core::{OsRng, RngCore};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

/// A signature that does not check out with any of the keys given (JS: "Key signature did not verify").
pub const BAD_SIGNATURE: Error = Error::Invalid("key signature did not verify");
/// A w2 key, and this device does not hold the account's ML-KEM seed yet (JS: error code 'no_pq').
pub const NO_PQ: Error = Error::Invalid("no post-quantum key on this device");

/// The largest epoch (and any other number) e2ee.js writes as plain digits: Number.MAX_SAFE_INTEGER.
pub const MAX_SAFE_INTEGER: u64 = (1 << 53) - 1;

// ---------------------------------------------------------------- P-256 public keys

/// The DER header of a P-256 SPKI with an uncompressed point (the last byte, 0x04, starts the point).
const SPKI_P256: [u8; 27] = [
    0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce,
    0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00, 0x04,
];

/// e2ee.js canonicalKey(): a P-256 public key spelled the one way the app takes it (91-byte SPKI, uncompressed point,
/// standard base64 with padding, nothing that decodes to the same bytes another way).
pub fn canonical_key(k: &str) -> bool {
    let b = k.as_bytes();
    if b.len() != 124
        || &b[122..] != b"=="
        || !b[..122].iter().all(|c| c.is_ascii_alphanumeric() || *c == b'+' || *c == b'/')
    {
        return false;
    }
    match unb64(k) {
        Ok(bytes) => bytes.len() == 91 && bytes[..27] == SPKI_P256 && b64(&bytes) == k,
        Err(_) => false,
    }
}

/// A P-256 public key from base64 SPKI. Only the uncompressed 91-byte form e2ee.js writes is taken (WebCrypto would
/// also import a compressed point, which no Cindrly app ever writes); the point must be on the curve.
pub fn parse_public_key(b64key: &str) -> Result<PublicKey, Error> {
    let bytes = unb64(b64key)?;
    if bytes.len() != 91 || bytes[..27] != SPKI_P256 {
        return Err(Error::Invalid("P-256 SPKI"));
    }
    PublicKey::from_sec1_bytes(&bytes[26..]).map_err(|_| Error::Invalid("P-256 point"))
}

/// The base64 SPKI e2ee.js publishes for a public key (124 characters).
pub fn public_key_b64(pk: &PublicKey) -> String {
    let point = pk.to_encoded_point(false);
    let mut der = Vec::with_capacity(91);
    der.extend_from_slice(&SPKI_P256[..26]);
    der.extend_from_slice(point.as_bytes());
    b64(&der)
}

/// WebCrypto deriveBits(ECDH, 256): the shared point's x coordinate, no hashing.
pub(crate) fn ecdh(secret: &SecretKey, public: &PublicKey) -> Zeroizing<[u8; 32]> {
    let shared = p256::ecdh::diffie_hellman(secret.to_nonzero_scalar(), public.as_affine());
    let mut out = Zeroizing::new([0u8; 32]);
    out.copy_from_slice(shared.raw_secret_bytes());
    out
}

// ---------------------------------------------------------------- symmetric

pub(crate) fn sha256(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}

/// HKDF-SHA256 with 32 bytes out, used directly as an AES-256-GCM key (e2ee.js hkdfAes).
pub(crate) fn hkdf32(ikm: &[u8], salt: &[u8], info: &[u8]) -> Zeroizing<[u8; 32]> {
    let mut out = Zeroizing::new([0u8; 32]);
    Hkdf::<Sha256>::new(Some(salt), ikm).expand(info, out.as_mut()).expect("32 bytes is a valid HKDF-SHA256 length");
    out
}

/// AES-256-GCM, ciphertext || 16-byte tag (WebCrypto's layout), with the associated data as UTF-8.
pub(crate) fn gcm_seal(key: &[u8; 32], iv: &[u8; 12], plain: &[u8], aad: &str) -> Vec<u8> {
    Aes256Gcm::new(key.into())
        .encrypt(Nonce::from_slice(iv), Payload { msg: plain, aad: aad.as_bytes() })
        .expect("AES-GCM seals anything this app makes")
}

/// Opens AES-256-GCM; the tag check is constant time (aes-gcm). The IV must be 12 bytes, as WebCrypto's is here.
pub(crate) fn gcm_open(key: &[u8; 32], iv: &[u8], ct: &[u8], aad: &str) -> Result<Zeroizing<Vec<u8>>, Error> {
    if iv.len() != 12 {
        return Err(Error::Format("iv length"));
    }
    Aes256Gcm::new(key.into())
        .decrypt(Nonce::from_slice(iv), Payload { msg: ct, aad: aad.as_bytes() })
        .map(Zeroizing::new)
        .map_err(|_| Error::Auth)
}

pub(crate) fn random<const N: usize>() -> [u8; N] {
    let mut out = [0u8; N];
    OsRng.fill_bytes(&mut out);
    out
}

// ---------------------------------------------------------------- ECDSA

/// e2ee.js sign(): ECDSA P-256 with SHA-256 over the UTF-8 text, as 64 bytes r||s (IEEE P1363) in base64.
pub fn sign(key: &SigningKey, text: &str) -> String {
    let sig: Signature = key.sign_with_rng(&mut OsRng, text.as_bytes());
    b64(&sig.to_bytes())
}

/// e2ee.js verify(): false for anything that is not a valid signature by this key, never an error. Like WebCrypto it
/// takes only 64-byte r||s (no DER) and accepts high-S signatures.
pub fn verify(sign_pub_b64: &str, text: &str, sig_b64: &str) -> bool {
    if sign_pub_b64.is_empty() || sig_b64.is_empty() {
        return false;
    }
    let Ok(pk) = parse_public_key(sign_pub_b64) else { return false };
    let Ok(bytes) = unb64(sig_b64) else { return false };
    if bytes.len() != 64 {
        return false;
    }
    let Ok(sig) = Signature::from_slice(&bytes) else { return false };
    VerifyingKey::from(&pk).verify(text.as_bytes(), &sig).is_ok()
}

/// e2ee.js verifyAny(): which of the keys (best first) made the signature, or None.
pub fn verify_any(sign_pubs: &[&str], text: &str, sig_b64: &str) -> Option<usize> {
    sign_pubs.iter().position(|k| verify(k, text, sig_b64))
}

// ---------------------------------------------------------------- ML-KEM-768

pub const PQ_SEED_BYTES: usize = 64;
pub const PQ_PUBLIC_BYTES: usize = 1184;
pub const PQ_CT_BYTES: usize = 1088;

type Dk = <MlKem768 as KemCore>::DecapsulationKey;
type Ek = <MlKem768 as KemCore>::EncapsulationKey;

/// e2ee.js pqModulusOk(): the FIPS 203 section 7.2 encapsulation-key check, every 12-bit number below q = 3329.
pub fn pq_modulus_ok(bytes: &[u8]) -> bool {
    bytes.len() == PQ_PUBLIC_BYTES
        && bytes[..1152].chunks_exact(3).all(|c| {
            let a = c[0] as u16 | ((c[1] as u16 & 0x0f) << 8);
            let b = (c[1] as u16 >> 4) | ((c[2] as u16) << 4);
            a < 3329 && b < 3329
        })
}

/// A published ML-KEM-768 public key that passed e2ee.js's checks (pqPublicBytes): 1580 base64 characters, 1184
/// bytes, and the modulus check.
#[derive(Clone, PartialEq, Eq)]
pub struct PqPublicKey(Box<[u8; PQ_PUBLIC_BYTES]>);

impl std::fmt::Debug for PqPublicKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "PqPublicKey({})", pq_fingerprint(self))
    }
}

impl PqPublicKey {
    pub fn from_b64(s: &str) -> Result<Self, Error> {
        if s.len() != 1580 {
            return Err(Error::Invalid("post-quantum key length"));
        }
        Self::from_bytes(&unb64(s)?)
    }
    pub fn from_bytes(bytes: &[u8]) -> Result<Self, Error> {
        if !pq_modulus_ok(bytes) {
            return Err(Error::Invalid("post-quantum key"));
        }
        let mut out = Box::new([0u8; PQ_PUBLIC_BYTES]);
        out.copy_from_slice(bytes);
        Ok(Self(out))
    }
    pub fn as_bytes(&self) -> &[u8] {
        &self.0[..]
    }
    pub fn to_b64(&self) -> String {
        b64(self.as_bytes())
    }
    fn ek(&self) -> Ek {
        let enc = ml_kem::Encoded::<Ek>::try_from(&self.0[..]).expect("1184 bytes");
        Ek::from_bytes(&enc)
    }
    /// ML-KEM-768 encapsulation with fresh randomness: (ciphertext, shared secret).
    pub(crate) fn encapsulate(&self) -> (Vec<u8>, Zeroizing<[u8; 32]>) {
        let (ct, ss) = self.ek().encapsulate(&mut OsRng).expect("ML-KEM encapsulation cannot fail");
        let mut out = Zeroizing::new([0u8; 32]);
        out.copy_from_slice(&ss);
        (ct.to_vec(), out)
    }
    /// Encapsulation with a given 32-byte m (noble's encapsulate(pk, m)): only for known-answer tests.
    #[cfg(test)]
    pub(crate) fn encapsulate_with(&self, m: &[u8; 32]) -> (Vec<u8>, Zeroizing<[u8; 32]>) {
        use ml_kem::EncapsulateDeterministic;
        let (ct, ss) = self.ek().encapsulate_deterministic(&B32::from(*m)).expect("cannot fail");
        let mut out = Zeroizing::new([0u8; 32]);
        out.copy_from_slice(&ss);
        (ct.to_vec(), out)
    }
}

/// e2ee.js pqFingerprint(): base64 of the first 16 bytes of SHA-256 of the key (what the server lists as user.pq).
pub fn pq_fingerprint(pk: &PqPublicKey) -> String {
    b64(&sha256(pk.as_bytes())[..16])
}

/// The account's ML-KEM-768 key pair, made from the 64-byte seed in the identity envelope (d = seed[0..32],
/// z = seed[32..64], as noble's ml_kem768.keygen(seed)). The decapsulation key is wiped on drop.
pub struct PqKeyPair {
    dk: Dk,
    public: PqPublicKey,
}

impl PqKeyPair {
    pub fn from_seed(seed: &[u8; PQ_SEED_BYTES]) -> Self {
        let d = B32::try_from(&seed[..32]).expect("32 bytes");
        let z = B32::try_from(&seed[32..]).expect("32 bytes");
        let (dk, ek) = MlKem768::generate_deterministic(&d, &z);
        let public = PqPublicKey::from_bytes(&ek.as_bytes()).expect("a generated key passes the modulus check");
        Self { dk, public }
    }
    pub fn public(&self) -> &PqPublicKey {
        &self.public
    }
    /// Decapsulation (implicit rejection, as FIPS 203 and noble: a wrong ciphertext gives an unrelated secret).
    pub(crate) fn decapsulate(&self, ct: &[u8]) -> Result<Zeroizing<[u8; 32]>, Error> {
        let ct = ml_kem::Ciphertext::<MlKem768>::try_from(ct).map_err(|_| Error::Format("ML-KEM ciphertext"))?;
        let ss = self.dk.decapsulate(&ct).map_err(|_| Error::Auth)?;
        let mut out = Zeroizing::new([0u8; 32]);
        out.copy_from_slice(&ss);
        Ok(out)
    }
}

/// e2ee.js framed(): each part as a 4-byte big-endian length, then the bytes.
fn framed(parts: &[&[u8]]) -> Vec<u8> {
    let mut out = Vec::with_capacity(parts.iter().map(|p| p.len() + 4).sum());
    for p in parts {
        out.extend_from_slice(&(p.len() as u32).to_be_bytes());
        out.extend_from_slice(p);
    }
    out
}

/// e2ee.js hybridKey(): HKDF-SHA256 over the ML-KEM shared secret and every ECDH output, salted with SHA-256 of the
/// label, the context and the framed transcript, with "label|ctx" as info.
pub(crate) fn hybrid_key(
    label: &str,
    ctx: &str,
    kem_ss: &[u8],
    dhs: &[&[u8]],
    transcript: &[&[u8]],
) -> Zeroizing<[u8; 32]> {
    let mut salt_in = format!("{label}|{ctx}|").into_bytes();
    salt_in.extend_from_slice(&framed(transcript));
    let salt = sha256(&salt_in);
    let mut ikm = Zeroizing::new(Vec::with_capacity(32 * (1 + dhs.len())));
    ikm.extend_from_slice(kem_ss);
    for d in dhs {
        ikm.extend_from_slice(d);
    }
    hkdf32(&ikm, &salt, format!("{label}|{ctx}").as_bytes())
}

// ---------------------------------------------------------------- group keys

/// A server key for one epoch. Wiped on drop.
pub type GroupKey = Zeroizing<[u8; 32]>;

/// e2ee.js newGroupKey(): 32 random bytes.
pub fn new_group_key() -> GroupKey {
    Zeroizing::new(random::<32>())
}

fn check_epoch(epoch: u64) -> Result<(), Error> {
    if epoch > MAX_SAFE_INTEGER {
        return Err(Error::Invalid("epoch"));
    }
    Ok(())
}

/// e2ee.js keyCheck(): base64 of the first 18 bytes of SHA-256("hearth-key-check|server|epoch|" || raw).
pub fn key_check(raw: &[u8], server_id: &str, epoch: u64) -> String {
    let mut buf = Zeroizing::new(format!("hearth-key-check|{server_id}|{epoch}|").into_bytes());
    buf.extend_from_slice(raw);
    b64(&sha256(&buf)[..18])
}

/// Whether a key matches the check the server stores beside it (secure.js applyState refuses the key otherwise).
/// Compared in constant time.
pub fn key_check_matches(raw: &[u8], server_id: &str, epoch: u64, check: &str) -> bool {
    let mine = key_check(raw, server_id, epoch);
    mine.len() == check.len() && bool::from(mine.as_bytes().ct_eq(check.as_bytes()))
}

/// Which form a wrapped key is in (e2ee.js wrapFormat).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WrapFormat {
    /// P-256 only.
    W1,
    /// ML-KEM-768 + P-256 hybrid.
    W2,
}

pub fn wrap_format(wrapped: &str) -> Option<WrapFormat> {
    match wrapped.split(':').next() {
        Some("w1") => Some(WrapFormat::W1),
        Some("w2") => Some(WrapFormat::W2),
        _ => None,
    }
}

/// What wrapping a group key for one member needs (e2ee.js wrapGroupKey's arguments).
pub struct Wrap<'a> {
    pub raw: &'a [u8; 32],
    pub server_id: &'a str,
    pub epoch: u64,
    pub recipient_id: &'a str,
    /// The recipient's identity key (base64 SPKI).
    pub recipient_pub: &'a str,
    /// The recipient's verified ML-KEM key: with it the wrap is w2, without it w1. Whether a w1 is allowed at all
    /// (the post-quantum pin rules) is decided before this: trust::recipient_pq.
    pub recipient_pq: Option<&'a PqPublicKey>,
    pub wrapper_id: &'a str,
    pub sign_key: &'a SigningKey,
}

/// e2ee.js wrapGroupKey(): w2 when the recipient has a post-quantum key, else w1.
pub fn wrap_group_key(w: &Wrap) -> Result<String, Error> {
    let eph = SecretKey::random(&mut OsRng);
    match w.recipient_pq {
        Some(pq) => {
            let (kem_ct, ss) = pq.encapsulate();
            wrap_w2(w, pq, &eph, &kem_ct, &ss, &random::<12>())
        }
        None => wrap_w1(w, &eph, &random::<12>()),
    }
}

fn wrap_w1(w: &Wrap, eph: &SecretKey, iv: &[u8; 12]) -> Result<String, Error> {
    check_epoch(w.epoch)?;
    let recipient = parse_public_key(w.recipient_pub)?;
    let eph_pub = public_key_b64(&eph.public_key());
    let eph_bytes = unb64(&eph_pub)?;
    let ctx = format!("hearth-gk|{}|{}|{}|{}", w.server_id, w.epoch, w.recipient_id, w.wrapper_id);
    let key = hkdf32(ecdh(eph, &recipient).as_ref(), &eph_bytes[eph_bytes.len() - 32..], ctx.as_bytes());
    let body = format!("{eph_pub}:{}:{}", b64(iv), b64(&gcm_seal(&key, iv, w.raw, &ctx)));
    let sig = sign(w.sign_key, &format!("{ctx}|{body}"));
    Ok(format!("w1:{body}:{sig}"))
}

fn wrap_w2(
    w: &Wrap,
    pq: &PqPublicKey,
    eph: &SecretKey,
    kem_ct: &[u8],
    ss: &[u8; 32],
    iv: &[u8; 12],
) -> Result<String, Error> {
    check_epoch(w.epoch)?;
    let recipient = parse_public_key(w.recipient_pub)?;
    let recipient_bytes = unb64(w.recipient_pub)?;
    let eph_pub = public_key_b64(&eph.public_key());
    let ctx = format!("hearth-gk2|{}|{}|{}|{}", w.server_id, w.epoch, w.recipient_id, w.wrapper_id);
    let dh = ecdh(eph, &recipient);
    let key = hybrid_key(
        "hearth-gk2",
        &ctx,
        ss,
        &[dh.as_ref()],
        &[&unb64(&eph_pub)?, kem_ct, &recipient_bytes, pq.as_bytes()],
    );
    let body = format!("{eph_pub}:{}:{}:{}", b64(kem_ct), b64(iv), b64(&gcm_seal(&key, iv, w.raw, &ctx)));
    let sig = sign(w.sign_key, &format!("{ctx}|{body}"));
    Ok(format!("w2:{body}:{sig}"))
}

/// Who a wrapped key is opened as: this account's id, identity key and (for w2) its ML-KEM key pair.
pub struct Recipient<'a> {
    pub id: &'a str,
    pub secret: &'a SecretKey,
    /// This account's identity key as proven (base64 SPKI): it is part of the w2 transcript.
    pub public_key_b64: &'a str,
    /// None while this device does not have the account's ML-KEM seed yet (a w2 then fails with NO_PQ).
    pub pq: Option<&'a PqKeyPair>,
}

/// An opened group key.
pub struct Unwrapped {
    pub raw: GroupKey,
    pub format: WrapFormat,
    /// Which of the wrapper's signing keys (the index into the list given) signed it.
    pub signed_by: usize,
}

impl std::fmt::Debug for Unwrapped {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Unwrapped").field("format", &self.format).field("signed_by", &self.signed_by).finish()
    }
}

fn is_b64_of(x: &str, bytes: usize) -> Option<Vec<u8>> {
    if x.len() != 4 * bytes.div_ceil(3) {
        return None;
    }
    unb64(x).ok().filter(|b| b.len() == bytes)
}

/// e2ee.js unwrapGroupKey(): checks the wrapper's signature (with any of `wrapper_sign_pubs`, best first), then opens
/// the key. `epoch` is the epoch the server lists the key under: a wrap made for another epoch, server, recipient or
/// wrapper fails the signature. Stricter than e2ee.js in two ways no Cindrly app's output ever meets: every part
/// must be there exactly once (e2ee.js ignores parts after a w1's signature), and a w1 key must be 32 bytes.
pub fn unwrap_group_key(
    wrapped: &str,
    server_id: &str,
    epoch: u64,
    me: &Recipient,
    wrapper_id: &str,
    wrapper_sign_pubs: &[&str],
) -> Result<Unwrapped, Error> {
    check_epoch(epoch)?;
    let parts: Vec<&str> = wrapped.split(':').collect();
    let unknown = Error::Format("unknown key format");
    match parts[0] {
        "w1" => {
            let [_, eph_pub, iv, ct, sig] = parts[..] else { return Err(unknown) };
            let ctx = format!("hearth-gk|{server_id}|{epoch}|{}|{wrapper_id}", me.id);
            let signed_by =
                verify_any(wrapper_sign_pubs, &format!("{ctx}|{eph_pub}:{iv}:{ct}"), sig).ok_or(BAD_SIGNATURE)?;
            let eph = parse_public_key(eph_pub)?;
            let eph_bytes = unb64(eph_pub)?;
            let key = hkdf32(ecdh(me.secret, &eph).as_ref(), &eph_bytes[eph_bytes.len() - 32..], ctx.as_bytes());
            let raw = gcm_open(&key, &unb64(iv)?, &unb64(ct)?, &ctx)?;
            Ok(Unwrapped { raw: to_key(&raw)?, format: WrapFormat::W1, signed_by })
        }
        "w2" => {
            let [_, eph_pub, kem_ct, iv, ct, sig] = parts[..] else { return Err(unknown) };
            let kct = is_b64_of(kem_ct, PQ_CT_BYTES).ok_or(unknown)?;
            let ctx = format!("hearth-gk2|{server_id}|{epoch}|{}|{wrapper_id}", me.id);
            let signed_by = verify_any(wrapper_sign_pubs, &format!("{ctx}|{eph_pub}:{kem_ct}:{iv}:{ct}"), sig)
                .ok_or(BAD_SIGNATURE)?;
            let pq = me.pq.ok_or(NO_PQ)?;
            let ss = pq.decapsulate(&kct)?;
            let eph = parse_public_key(eph_pub)?;
            let dh = ecdh(me.secret, &eph);
            let key = hybrid_key(
                "hearth-gk2",
                &ctx,
                ss.as_ref(),
                &[dh.as_ref()],
                &[&unb64(eph_pub)?, &kct, &unb64(me.public_key_b64)?, pq.public().as_bytes()],
            );
            let raw = gcm_open(&key, &unb64(iv)?, &unb64(ct)?, &ctx)?;
            Ok(Unwrapped { raw: to_key(&raw)?, format: WrapFormat::W2, signed_by })
        }
        _ => Err(unknown),
    }
}

fn to_key(raw: &[u8]) -> Result<GroupKey, Error> {
    if raw.len() != 32 {
        return Err(Error::Format("unknown key format"));
    }
    let mut out = Zeroizing::new([0u8; 32]);
    out.copy_from_slice(raw);
    Ok(out)
}

/// A signing key from its PKCS#8 bytes (as unwrapSigningKey gives them).
pub fn signing_key_from_pkcs8(pkcs8: &[u8]) -> Result<SigningKey, Error> {
    use p256::pkcs8::DecodePrivateKey;
    SigningKey::from_pkcs8_der(pkcs8).map_err(|_| Error::Invalid("PKCS#8"))
}

/// The public half of a signing key as e2ee.js publishes it (base64 SPKI).
pub fn sign_public_key_b64(key: &SigningKey) -> String {
    public_key_b64(&PublicKey::from(key.verifying_key()))
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::tests::vectors;
    use p256::pkcs8::DecodePrivateKey;
    use serde_json::Value;

    pub fn s<'a>(v: &'a Value, k: &str) -> &'a str {
        v[k].as_str().unwrap_or_else(|| panic!("missing {k}"))
    }

    /// A person from the vector file: identity key, signing key, ML-KEM key pair.
    pub struct Person {
        pub id: String,
        pub secret: SecretKey,
        pub public_key: String,
        pub sign_key: SigningKey,
        pub sign_public_key: String,
        pub pq: PqKeyPair,
    }

    pub fn person(v: &Value) -> Person {
        let secret = SecretKey::from_pkcs8_der(&unb64(s(v, "pkcs8")).unwrap()).unwrap();
        let sign_key = signing_key_from_pkcs8(&unb64(s(v, "signPkcs8")).unwrap()).unwrap();
        let seed: [u8; 64] = unb64(s(v, "pqSeed")).unwrap().try_into().unwrap();
        let p = Person {
            id: s(v, "id").into(),
            public_key: public_key_b64(&secret.public_key()),
            sign_public_key: sign_public_key_b64(&sign_key),
            secret,
            sign_key,
            pq: PqKeyPair::from_seed(&seed),
        };
        assert_eq!(p.public_key, s(v, "publicKey"), "identity SPKI as WebCrypto exports it");
        assert_eq!(p.sign_public_key, s(v, "signPublicKey"), "signing SPKI as WebCrypto exports it");
        assert_eq!(p.pq.public().to_b64(), s(v, "pqPublicKey"), "ML-KEM key from the seed, as noble makes it");
        p
    }

    impl Person {
        pub fn me(&self) -> Recipient<'_> {
            Recipient { id: &self.id, secret: &self.secret, public_key_b64: &self.public_key, pq: Some(&self.pq) }
        }
    }

    fn people(v: &Value) -> std::collections::HashMap<String, Person> {
        v["people"].as_object().unwrap().iter().map(|(k, p)| (k.clone(), person(p))).collect()
    }

    #[test]
    fn key_check_matches_e2ee_js() {
        let v = vectors("group.json");
        for c in v["keyCheck"].as_array().unwrap() {
            let raw = unb64(s(c, "raw")).unwrap();
            let epoch = c["epoch"].as_u64().unwrap();
            assert_eq!(key_check(&raw, s(c, "serverId"), epoch), s(c, "check"), "{c}");
            assert!(key_check_matches(&raw, s(c, "serverId"), epoch, s(c, "check")));
            assert!(!key_check_matches(&raw, s(c, "serverId"), epoch + 1, s(c, "check")));
        }
    }

    #[test]
    fn canonical_key_matches_e2ee_js() {
        let v = vectors("group.json");
        for c in v["canonicalKey"].as_array().unwrap() {
            assert_eq!(canonical_key(s(c, "key")), c["ok"].as_bool().unwrap(), "{}", c["name"]);
        }
    }

    #[test]
    fn pq_checks_match_e2ee_js() {
        let v = vectors("group.json");
        for c in v["pqKeys"].as_array().unwrap() {
            let k = PqPublicKey::from_b64(s(c, "key"));
            assert_eq!(k.is_ok(), c["ok"].as_bool().unwrap(), "{}", c["name"]);
            if let Ok(k) = k {
                assert_eq!(pq_fingerprint(&k), s(c, "fingerprint"));
            }
        }
    }

    #[test]
    fn hybrid_and_wraps_rebuild_byte_for_byte() {
        // e2ee.js ran with every random input fixed (the ephemeral key, ML-KEM's m, the IV); Rust given the same
        // inputs makes the same body. The signatures differ (WebCrypto's ECDSA is randomised), so Rust checks the
        // e2ee.js signature over its own body, and e2ee.js checks Rust's in the reverse harness.
        let v = vectors("group.json");
        let ppl = people(&v);
        for c in v["wraps"].as_array().unwrap() {
            let name = s(c, "name");
            let to = &ppl[s(c, "to")];
            let by = &ppl[s(c, "by")];
            let raw: [u8; 32] = unb64(s(c, "raw")).unwrap().try_into().unwrap();
            let eph = SecretKey::from_pkcs8_der(&unb64(s(c, "ephPkcs8")).unwrap()).unwrap();
            let iv: [u8; 12] = unb64(s(c, "iv")).unwrap().try_into().unwrap();
            let pq = to.pq.public().clone();
            let w = Wrap {
                raw: &raw,
                server_id: s(c, "serverId"),
                epoch: c["epoch"].as_u64().unwrap(),
                recipient_id: &to.id,
                recipient_pub: &to.public_key,
                recipient_pq: c["pq"].as_bool().unwrap().then_some(&pq),
                wrapper_id: &by.id,
                sign_key: &by.sign_key,
            };
            let ours = match w.recipient_pq {
                Some(pq) => {
                    let m: [u8; 32] = unb64(s(c, "m")).unwrap().try_into().unwrap();
                    let (kct, ss) = pq.encapsulate_with(&m);
                    wrap_w2(&w, pq, &eph, &kct, &ss, &iv).unwrap()
                }
                None => wrap_w1(&w, &eph, &iv).unwrap(),
            };
            let js = s(c, "wrapped");
            let body = |x: &str| x[..x.rfind(':').unwrap()].to_string();
            assert_eq!(body(&ours), body(js), "{name}: same bytes as e2ee.js");
            let got = unwrap_group_key(js, s(c, "serverId"), w.epoch, &to.me(), &by.id, &[&by.sign_public_key])
                .unwrap_or_else(|e| panic!("{name}: {e}"));
            assert_eq!(&got.raw[..], &raw[..], "{name}");
            let ours_opened =
                unwrap_group_key(&ours, s(c, "serverId"), w.epoch, &to.me(), &by.id, &[&by.sign_public_key]).unwrap();
            assert_eq!(&ours_opened.raw[..], &raw[..]);
            assert!(key_check_matches(&raw, s(c, "serverId"), w.epoch, s(c, "check")), "{name}");
        }
    }

    #[test]
    fn wrap_checks_match_e2ee_js() {
        let v = vectors("group.json");
        let ppl = people(&v);
        for c in v["wrapChecks"].as_array().unwrap() {
            let name = s(c, "name");
            let me = &ppl[s(c, "as")];
            let pubs: Vec<&str> = c["signPubs"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
            let mut r = me.me();
            if c["noPq"].as_bool() == Some(true) {
                r.pq = None;
            }
            let epoch = c["epoch"].as_u64().unwrap();
            let got = unwrap_group_key(s(c, "wrapped"), s(c, "serverId"), epoch, &r, s(c, "wrapperId"), &pubs);
            match s(c, "expect") {
                // e2ee.js opened it (high-S signature, the second key listed): so does Rust, with the same key.
                "opens" => {
                    let got = got.unwrap_or_else(|e| panic!("{name}: {e}"));
                    assert!(key_check_matches(&got.raw[..], s(c, "serverId"), epoch, s(c, "check")), "{name}");
                    assert_eq!(pubs[got.signed_by], ppl[s(c, "wrapperId")].sign_public_key, "{name}");
                }
                // e2ee.js opened it, Rust refuses it on purpose (documented on unwrap_group_key).
                "strict" => assert!(got.is_err(), "{name}"),
                expect => {
                    assert!(c["jsError"].is_string(), "{name}: e2ee.js refused it too");
                    let err = got.unwrap_err();
                    match expect {
                        "signature" => assert_eq!(err, BAD_SIGNATURE, "{name}"),
                        "no_pq" => assert_eq!(err, NO_PQ, "{name}"),
                        _ => assert!(err != BAD_SIGNATURE && err != NO_PQ, "{name}: {err}"),
                    }
                }
            }
        }
    }

    #[test]
    fn high_s_signatures_verify_and_der_does_not() {
        let key = SigningKey::random(&mut OsRng);
        let pubk = sign_public_key_b64(&key);
        let sig: Signature = key.sign_with_rng(&mut OsRng, b"hello");
        let low = sig.normalize_s().unwrap_or(sig);
        let (r, s_) = low.split_scalars();
        let high = Signature::from_scalars(r, -*s_).unwrap();
        assert!(verify(&pubk, "hello", &b64(&low.to_bytes())));
        assert!(verify(&pubk, "hello", &b64(&high.to_bytes())), "WebCrypto accepts high-S, so must we");
        assert!(!verify(&pubk, "hello", &b64(low.to_der().as_bytes())), "DER is not the format");
        assert!(!verify(&pubk, "hellO", &b64(&low.to_bytes())));
        assert!(!verify(&pubk, "hello", "not base64"));
        assert!(!verify("", "hello", &b64(&low.to_bytes())));
        assert!(!verify(&pubk, "hello", &b64(&[0u8; 64])), "r = s = 0");
    }

    /// A small deterministic generator for the mutation tests (no extra dependency).
    pub struct Lcg(pub u64);
    const ODD: [char; 8] = [':', '=', 'A', '/', '\u{0}', 'é', '-', '9'];
    impl Lcg {
        pub fn next(&mut self, n: usize) -> usize {
            self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            ((self.0 >> 33) as usize) % n.max(1)
        }
        /// The text with one random change: a character replaced, a part cut, a ':' or odd bytes put in.
        pub fn mutate(&mut self, t: &str) -> String {
            let mut b: Vec<char> = t.chars().collect();
            let at = self.next(b.len() + 1);
            let odd = ODD[self.next(ODD.len())];

            match self.next(5) {
                0 if !b.is_empty() => {
                    let i = at.min(b.len() - 1);
                    b[i] = odd;
                }
                1 => b.truncate(at),
                2 => b.insert(at, ':'),
                3 if !b.is_empty() => {
                    let end = (at + self.next(200)).min(b.len());
                    b.drain(at.min(end)..end);
                }
                _ => b.insert(at, odd),
            }
            b.into_iter().collect()
        }
    }

    #[test]
    fn mutated_wraps_never_panic_and_never_open() {
        let v = vectors("group.json");
        let ppl = people(&v);
        let mut rng = Lcg(7);
        for c in v["wraps"].as_array().unwrap() {
            let (to, by) = (&ppl[s(c, "to")], &ppl[s(c, "by")]);
            let epoch = c["epoch"].as_u64().unwrap();
            for _ in 0..300 {
                let m = rng.mutate(s(c, "wrapped"));
                if m == s(c, "wrapped") {
                    continue;
                }
                let r = unwrap_group_key(&m, s(c, "serverId"), epoch, &to.me(), &by.id, &[&by.sign_public_key]);
                // Only a change the format cannot see (none here: every byte is signed) could still open.
                assert!(r.is_err(), "{m}");
            }
        }
    }

    #[test]
    fn hostile_input_is_an_error_never_a_panic() {
        let alice = Person {
            id: "a".into(),
            secret: SecretKey::random(&mut OsRng),
            public_key: String::new(),
            sign_key: SigningKey::random(&mut OsRng),
            sign_public_key: String::new(),
            pq: PqKeyPair::from_seed(&[7u8; 64]),
        };
        let me = alice.me();
        for w in ["", ":", "w1", "w1::::", "w2:::::", "w2:a:b:c:d:e", "w3:x", "w1:a:b:c:d:e:f", "\u{0}", "w2"] {
            assert!(unwrap_group_key(w, "s", 1, &me, "b", &["x"]).is_err(), "{w}");
        }
        assert!(unwrap_group_key("w1:a:b:c:d", "s", MAX_SAFE_INTEGER + 1, &me, "b", &[]).is_err());
        assert!(PqPublicKey::from_b64("").is_err());
        assert!(PqPublicKey::from_b64(&"A".repeat(1580)).is_err(), "1580 'A' decode to 1185 bytes");
        assert!(pq_modulus_ok(&[0u8; PQ_PUBLIC_BYTES]));
        let mut bad = [0u8; PQ_PUBLIC_BYTES];
        bad[0] = 0x01;
        bad[1] = 0x0d; // 0xd01 = 3329 = q
        assert!(!pq_modulus_ok(&bad));
        assert!(!pq_modulus_ok(&bad[..100]));
        assert!(alice.pq.decapsulate(&[0u8; 10]).is_err());
    }
}
