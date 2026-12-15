//! Direct messages, every format e2ee.js reads (map-crypto.md section 5), and the ML-KEM-768 key they need.
//!
//! - `d2:<salt>:<iv>:<ct>`: key = HKDF(ECDH(me, them), salt, "hearth-dm-v2|" + dmId), AAD "hearth-d2|dmId|authorId".
//!   Written while either side has no verified post-quantum key. Both people read it with the same ECDH, so the
//!   author's own devices read their own messages too.
//! - `v1:<iv>:<ct>` (read only): key = HKDF(ECDH, "hearth-dm-salt", "hearth-dm-v1"), no AAD. DM files of that time are
//!   `iv | ct` under the same key.
//! - `d3:<eph>:<kem to peer>:<wrap to peer>:<kem to author>:<wrap to author>:<iv>:<ct>`: a random message key, wrapped
//!   for the peer and for the author (so every device of either reads it from the message alone) with the hybrid
//!   combiner over ML-KEM-768 and two P-256 ECDHs. Not signed, so DMs stay deniable.
//!
//! Payloads are the JSON text the app makes (e2ee.js pads `JSON.stringify(payload)`); they are passed in and out as
//! text, so the bytes are exactly the ones the app chose.

use crate::identity::{ecdh, hkdf32, os_fill, parse_public_key, public_key_b64, PQ_SEED_BYTES};
use crate::{b64, unb64, Error};
use aes_gcm::{
    aead::{Aead, KeyInit, Payload},
    Aes256Gcm, Nonce,
};
use kem::Decapsulate;
use ml_kem::{EncapsulateDeterministic, EncodedSizeUser, KemCore, MlKem768, B32};
use p256::{PublicKey, SecretKey};
use sha2::{Digest, Sha256};
use zeroize::{Zeroize, Zeroizing};

/// ML-KEM-768 sizes (e2ee.js PQ_PUBLIC_BYTES, PQ_CT_BYTES).
pub const PQ_PUBLIC_BYTES: usize = 1184;
pub const PQ_CT_BYTES: usize = 1088;
/// A d3 wrap: IV (12) + the 32-byte message key + GCM tag (16).
const D3_WRAP_BYTES: usize = 12 + 32 + 16;
/// secure.js PQ_SKEW: how far a d2 from the peer may be dated after the DM went post-quantum before it is flagged.
pub const PQ_SKEW_MS: i64 = 10 * 60 * 1000;

type MlDk = <MlKem768 as KemCore>::DecapsulationKey;
type MlEk = <MlKem768 as KemCore>::EncapsulationKey;

// ---------------------------------------------------------------------------------------------------------- ML-KEM

/// An account's ML-KEM-768 key pair, made from its 64-byte seed (FIPS 203 KeyGen_internal(d = seed[..32],
/// z = seed[32..]), as noble's ml_kem768.keygen(seed)). The decapsulation key is wiped when this is dropped.
pub struct PqKeyPair {
    dk: MlDk,
    public: Vec<u8>,
    /// The public key as e2ee.js publishes it (base64, 1580 characters).
    pub public_b64: String,
}

/// e2ee.js pqKeyPair(seed).
pub fn pq_key_pair(seed: &[u8; PQ_SEED_BYTES]) -> PqKeyPair {
    let d = B32::try_from(&seed[..32]).expect("32 bytes");
    let z = B32::try_from(&seed[32..]).expect("32 bytes");
    let (dk, ek) = MlKem768::generate_deterministic(&d, &z);
    let public = ek.as_bytes().to_vec();
    PqKeyPair { dk, public_b64: b64(&public), public }
}

/// e2ee.js pqModulusOk(): the FIPS 203 section 7.2 encapsulation-key check (every 12-bit number below q = 3329),
/// done here because the ML-KEM library does not.
pub fn pq_modulus_ok(bytes: &[u8]) -> bool {
    bytes.len() == PQ_PUBLIC_BYTES
        && bytes[..1152].chunks_exact(3).all(|c| {
            let a = u16::from(c[0]) | (u16::from(c[1] & 0x0f) << 8);
            let b = u16::from(c[1] >> 4) | (u16::from(c[2]) << 4);
            a < 3329 && b < 3329
        })
}

/// e2ee.js pqPublicBytes(): a published ML-KEM-768 public key (1580 base64 characters) that passes the check.
pub fn pq_public_bytes(pq_pub_b64: &str) -> Option<Vec<u8>> {
    if pq_pub_b64.len() != 1580 {
        return None;
    }
    unb64(pq_pub_b64).ok().filter(|b| pq_modulus_ok(b))
}

/// e2ee.js isPqPublicKey().
pub fn is_pq_public_key(pq_pub_b64: &str) -> bool {
    pq_public_bytes(pq_pub_b64).is_some()
}

/// e2ee.js pqFingerprint(): base64 of the first 16 bytes of SHA-256 of the key (what the server lists as `user.pq`).
pub fn pq_fingerprint(pq_pub_b64: &str) -> Option<String> {
    pq_public_bytes(pq_pub_b64).map(|b| b64(&Sha256::digest(&b)[..16]))
}

fn encapsulate(pk: &[u8], m: &[u8; 32]) -> (Vec<u8>, Zeroizing<[u8; 32]>) {
    let enc = ml_kem::Encoded::<MlEk>::try_from(pk).expect("checked: 1184 bytes");
    let ek = MlEk::from_bytes(&enc);
    let (ct, mut ss) = ek.encapsulate_deterministic(&B32::from(*m)).expect("ML-KEM encapsulation is infallible");
    let mut out = Zeroizing::new([0u8; 32]);
    out.copy_from_slice(&ss);
    ss.as_mut_slice().zeroize();
    (ct.to_vec(), out)
}

fn decapsulate(pair: &PqKeyPair, ct: &[u8]) -> Result<Zeroizing<[u8; 32]>, Error> {
    let ct = ml_kem::Ciphertext::<MlKem768>::try_from(ct).map_err(|_| Error::Format("ML-KEM ciphertext length"))?;
    let mut ss = pair.dk.decapsulate(&ct).map_err(|_| Error::Auth)?;
    let mut out = Zeroizing::new([0u8; 32]);
    out.copy_from_slice(&ss);
    ss.as_mut_slice().zeroize();
    Ok(out)
}

// ------------------------------------------------------------------------------------------------------- helpers

/// e2ee.js padded(): the JSON's UTF-8, then spaces up to the next 256-byte step (1 KiB steps from 4 KiB), always at
/// least one.
pub fn padded(json: &str) -> Zeroizing<Vec<u8>> {
    let n = json.len();
    let step = if n < 4096 { 256 } else { 1024 };
    let mut out = Zeroizing::new(Vec::with_capacity((n + 1).div_ceil(step) * step));
    out.extend_from_slice(json.as_bytes());
    out.resize((n + 1).div_ceil(step) * step, b' ');
    out
}

/// What e2ee.js does with a decrypted payload: TextDecoder (invalid UTF-8 becomes U+FFFD, a leading BOM is dropped),
/// then JSON.parse, which must succeed. The JSON is returned as text with the padding taken off. Lone surrogates in
/// \u escapes (JSON.stringify writes them for a cut emoji) are accepted, as JSON.parse accepts them.
fn payload_text(plain: &[u8]) -> Result<String, Error> {
    let text = String::from_utf8_lossy(plain);
    let text = text.strip_prefix('\u{feff}').unwrap_or(&text);
    let mut de = serde_json::Deserializer::from_str(text);
    <serde::de::IgnoredAny as serde::Deserialize>::deserialize(&mut de)
        .map_err(|_| Error::Invalid("payload is not JSON"))?;
    de.end().map_err(|_| Error::Invalid("payload is not JSON"))?;
    Ok(text.trim_end_matches([' ', '\t', '\n', '\r']).to_string())
}

fn gcm_seal(key: &[u8; 32], iv: &[u8; 12], plain: &[u8], aad: &str) -> Vec<u8> {
    Aes256Gcm::new(key.into())
        .encrypt(Nonce::from_slice(iv), Payload { msg: plain, aad: aad.as_bytes() })
        .expect("AES-GCM seals any length")
}

fn gcm_open(key: &[u8; 32], iv: &[u8], ct: &[u8], aad: &str) -> Result<Zeroizing<Vec<u8>>, Error> {
    if iv.len() != 12 {
        return Err(Error::Format("iv length"));
    }
    Aes256Gcm::new(key.into())
        .decrypt(Nonce::from_slice(iv), Payload { msg: ct, aad: aad.as_bytes() })
        .map(Zeroizing::new)
        .map_err(|_| Error::Auth)
}

/// e2ee.js framed(): each part with its length (u32 big-endian) in front.
fn framed(parts: &[&[u8]]) -> Vec<u8> {
    let mut out = Vec::new();
    for p in parts {
        out.extend_from_slice(&(p.len() as u32).to_be_bytes());
        out.extend_from_slice(p);
    }
    out
}

/// e2ee.js hybridKey(): HKDF-SHA256 over the ML-KEM secret and every ECDH output, salted with SHA-256 of
/// `label|ctx|` and the framed transcript, info `label|ctx`.
pub(crate) fn hybrid_key(
    label: &str,
    ctx: &str,
    kem_ss: &[u8],
    dhs: &[&[u8]],
    transcript: &[&[u8]],
) -> Zeroizing<[u8; 32]> {
    let mut h = Sha256::new();
    h.update(format!("{label}|{ctx}|").as_bytes());
    h.update(framed(transcript));
    let salt = h.finalize();
    let mut ikm = Zeroizing::new(kem_ss.to_vec());
    for d in dhs {
        ikm.extend_from_slice(d);
    }
    hkdf32(&ikm, &salt, format!("{label}|{ctx}").as_bytes())
}

/// e2ee.js isB64(x, bytes): standard base64 that decodes to exactly `bytes` bytes.
fn b64_exact(x: &str, bytes: usize) -> Result<Vec<u8>, Error> {
    if x.len() != 4 * bytes.div_ceil(3) {
        return Err(Error::Format("unknown format"));
    }
    unb64(x).ok().filter(|b| b.len() == bytes).ok_or(Error::Format("unknown format"))
}

// ------------------------------------------------------------------------------------------------------- d2 / v1

/// A decrypted DM: the payload's JSON text, and whether it was a v1 message (from the first DM version).
#[derive(Debug, PartialEq, Eq)]
pub struct DmOpened {
    pub json: String,
    pub legacy: bool,
}

fn dm_bits(mine: &SecretKey, their_pub_b64: &str) -> Result<Zeroizing<[u8; 32]>, Error> {
    Ok(ecdh(mine, &parse_public_key(their_pub_b64)?))
}

/// e2ee.js encryptDm(): a d2 DM from me to them.
pub fn encrypt_d2(
    mine: &SecretKey,
    their_pub_b64: &str,
    dm_id: &str,
    author_id: &str,
    payload_json: &str,
) -> Result<String, Error> {
    encrypt_d2_rng(mine, their_pub_b64, dm_id, author_id, payload_json, &mut os_fill)
}

fn encrypt_d2_rng(
    mine: &SecretKey,
    their_pub_b64: &str,
    dm_id: &str,
    author_id: &str,
    payload_json: &str,
    rng: &mut dyn FnMut(&mut [u8]),
) -> Result<String, Error> {
    let info = format!("hearth-dm-v2|{dm_id}");
    let aad = format!("hearth-d2|{dm_id}|{author_id}");
    satellite_seal(mine, their_pub_b64, "d2", &info, &padded(payload_json), &aad, rng)
}

/// e2ee.js decryptDm(): a d2 or v1 DM, read by either person (`their_pub_b64` is the other person's identity key, the
/// one they had when it was written). For a d3 use [`decrypt_d3`] ([`is_d3`] tells them apart).
pub fn decrypt_dm(
    mine: &SecretKey,
    their_pub_b64: &str,
    dm_id: &str,
    author_id: &str,
    text: &str,
) -> Result<DmOpened, Error> {
    if let Some(sealed) = text.strip_prefix("v1:") {
        let key = v1_key(mine, their_pub_b64)?;
        let plain = crate::keys::open_sealed(&key, sealed)?;
        return Ok(DmOpened { json: payload_text(&plain)?, legacy: true });
    }
    let info = format!("hearth-dm-v2|{dm_id}");
    let plain = satellite_open(mine, their_pub_b64, "d2", &info, &format!("hearth-d2|{dm_id}|{author_id}"), text)?;
    Ok(DmOpened { json: payload_text(&plain)?, legacy: false })
}

fn v1_key(mine: &SecretKey, their_pub_b64: &str) -> Result<Zeroizing<[u8; 32]>, Error> {
    let bits = dm_bits(mine, their_pub_b64)?;
    Ok(hkdf32(bits.as_ref(), b"hearth-dm-salt", b"hearth-dm-v1"))
}

/// e2ee.js decryptLegacyDmFile(): a file from the first DM version, `iv (12) | ct` under the v1 key, no AAD.
pub fn decrypt_legacy_dm_file(mine: &SecretKey, their_pub_b64: &str, blob: &[u8]) -> Result<Zeroizing<Vec<u8>>, Error> {
    if blob.len() < 12 {
        return Err(Error::Format("file too short"));
    }
    let key = v1_key(mine, their_pub_b64)?;
    gcm_open(&key, &blob[..12], &blob[12..], "")
}

// ------------------------------------------------------------------------------------------------------------ d3

/// e2ee.js isDm3().
pub fn is_d3(text: &str) -> bool {
    text.starts_with("d3:")
}

fn d3_ctx(dm_id: &str, author_id: &str, recipient_id: &str, ct_hash: &str) -> String {
    format!("hearth-d3|{dm_id}|{author_id}|{recipient_id}|{ct_hash}")
}

fn d3_message_key(raw: &[u8], dm_id: &str, author_id: &str) -> Zeroizing<[u8; 32]> {
    hkdf32(raw, b"hearth-d3-msg", format!("hearth-d3-msg|{dm_id}|{author_id}").as_bytes())
}

/// Who writes a d3 and to whom (e2ee.js encryptDm3's arguments). The PQ keys are the published public keys, already
/// verified by the caller (sign::verify_pq_key); they are checked again here (size and modulus).
pub struct D3Write<'a> {
    pub dm_id: &'a str,
    pub author_id: &'a str,
    pub my_secret: &'a SecretKey,
    pub my_pub_b64: &'a str,
    pub my_pq_b64: &'a str,
    pub peer_id: &'a str,
    pub peer_pub_b64: &'a str,
    pub peer_pq_b64: &'a str,
    pub payload_json: &'a str,
}

/// e2ee.js encryptDm3().
pub fn encrypt_d3(w: &D3Write<'_>) -> Result<String, Error> {
    let eph = SecretKey::random(&mut rand_core::OsRng);
    encrypt_d3_rng(w, &eph, &mut os_fill)
}

/// The same with the ephemeral key given and the random bytes drawn in e2ee.js's order: the message key (32), its IV
/// (12), then for the peer and then the author: the ML-KEM message (32) and the wrap's IV (12).
fn encrypt_d3_rng(w: &D3Write<'_>, eph: &SecretKey, rng: &mut dyn FnMut(&mut [u8])) -> Result<String, Error> {
    let peer_pq = pq_public_bytes(w.peer_pq_b64).ok_or(Error::Invalid("bad post-quantum key"))?;
    let my_pq = pq_public_bytes(w.my_pq_b64).ok_or(Error::Invalid("bad post-quantum key"))?;
    let peer_pub = parse_public_key(w.peer_pub_b64)?;
    let my_pub = parse_public_key(w.my_pub_b64)?;
    let mut raw = Zeroizing::new([0u8; 32]);
    rng(raw.as_mut());
    let mut iv = [0u8; 12];
    rng(&mut iv);
    let aad = format!("hearth-d3|{}|{}", w.dm_id, w.author_id);
    let ct = gcm_seal(&d3_message_key(raw.as_ref(), w.dm_id, w.author_id), &iv, &padded(w.payload_json), &aad);
    let mut hash_in = iv.to_vec();
    hash_in.extend_from_slice(&ct);
    let h = b64(&Sha256::digest(&hash_in));
    let eph_pub = public_key_b64(&eph.public_key());
    let eph_spki = unb64(&eph_pub)?;
    let author_spki = unb64(w.my_pub_b64)?;
    let mut wrap = |recipient_id: &str, recipient: &PublicKey, recipient_b64: &str, pk: &[u8]| -> Result<_, Error> {
        let ctx = d3_ctx(w.dm_id, w.author_id, recipient_id, &h);
        let mut m = Zeroizing::new([0u8; 32]);
        rng(m.as_mut());
        let (kem_ct, ss) = encapsulate(pk, &m);
        let dh_eph = ecdh(eph, recipient);
        let dh_author = ecdh(w.my_secret, recipient);
        let recipient_spki = unb64(recipient_b64)?;
        let key = hybrid_key(
            "hearth-d3",
            &ctx,
            ss.as_ref(),
            &[dh_eph.as_ref(), dh_author.as_ref()],
            &[&eph_spki, &kem_ct, &recipient_spki, &author_spki, pk],
        );
        let mut wiv = [0u8; 12];
        rng(&mut wiv);
        let mut wrapped = wiv.to_vec();
        wrapped.extend_from_slice(&gcm_seal(&key, &wiv, raw.as_ref(), &ctx));
        Ok(format!("{}:{}", b64(&kem_ct), b64(&wrapped)))
    };
    let to_peer = wrap(w.peer_id, &peer_pub, w.peer_pub_b64, &peer_pq)?;
    let to_me = wrap(w.author_id, &my_pub, w.my_pub_b64, &my_pq)?;
    Ok(format!("d3:{eph_pub}:{to_peer}:{to_me}:{}:{}", b64(&iv), b64(&ct)))
}

/// Who reads a d3 (e2ee.js decryptDm3's arguments). `author_pubs` are the identity keys the author may have written
/// it with, best first (for your own message: your own key).
pub struct D3Read<'a> {
    pub text: &'a str,
    pub dm_id: &'a str,
    pub author_id: &'a str,
    pub my_id: &'a str,
    pub my_secret: &'a SecretKey,
    pub my_pub_b64: &'a str,
    pub my_pq: &'a PqKeyPair,
    pub author_pubs: &'a [&'a str],
}

/// A decrypted d3: the payload's JSON text and which of `author_pubs` it was written with.
#[derive(Debug, PartialEq, Eq)]
pub struct D3Opened {
    pub json: String,
    pub index: usize,
}

/// e2ee.js decryptDm3(). Errors exactly where e2ee.js throws: a malformed message ("Unknown format"), no candidate key
/// opening a wrap ("Missing key"), or a wrap that opens but a message that does not.
pub fn decrypt_d3(r: &D3Read<'_>) -> Result<D3Opened, Error> {
    let p: Vec<&str> = r.text.split(':').collect();
    if p.len() != 8 || p[0] != "d3" {
        return Err(Error::Format("unknown format"));
    }
    let kem_peer = b64_exact(p[2], PQ_CT_BYTES)?;
    let wrap_peer = b64_exact(p[3], D3_WRAP_BYTES)?;
    let kem_author = b64_exact(p[4], PQ_CT_BYTES)?;
    let wrap_author = b64_exact(p[5], D3_WRAP_BYTES)?;
    let iv = b64_exact(p[6], 12)?;
    if p[7].is_empty() {
        return Err(Error::Format("unknown format"));
    }
    let ct = unb64(p[7])?;
    let mine = r.author_id == r.my_id;
    let (kct, w) = if mine { (kem_author, wrap_author) } else { (kem_peer, wrap_peer) };
    let mut hash_in = iv.clone();
    hash_in.extend_from_slice(&ct);
    let ctx = d3_ctx(r.dm_id, r.author_id, r.my_id, &b64(&Sha256::digest(&hash_in)));
    let ss = decapsulate(r.my_pq, &kct)?;
    let eph_spki = unb64(p[1])?;
    let dh_eph = ecdh(r.my_secret, &parse_public_key(p[1])?);
    let my_spki = unb64(r.my_pub_b64)?;
    for (index, author_b64) in r.author_pubs.iter().enumerate() {
        let Ok(author) = parse_public_key(author_b64) else { continue };
        let dh_author = ecdh(r.my_secret, &author);
        let author_spki = unb64(author_b64)?;
        let key = hybrid_key(
            "hearth-d3",
            &ctx,
            ss.as_ref(),
            &[dh_eph.as_ref(), dh_author.as_ref()],
            &[&eph_spki, &kct, &my_spki, &author_spki, &r.my_pq.public],
        );
        let Ok(raw) = gcm_open(&key, &w[..12], &w[12..], &ctx) else { continue };
        let plain = gcm_open(
            &d3_message_key(&raw, r.dm_id, r.author_id),
            &iv,
            &ct,
            &format!("hearth-d3|{}|{}", r.dm_id, r.author_id),
        )?;
        return Ok(D3Opened { json: payload_text(&plain)?, index });
    }
    Err(Error::Invalid("missing key"))
}

// --------------------------------------------------------------------------------------- td1 / lkd1 (DM satellites)

/// Which photo a DM tag belongs to (the additional data binds all of it).
#[derive(Debug, Clone, Copy)]
pub struct DmTagPlace<'a> {
    pub dm_id: &'a str,
    pub message_id: &'a str,
    pub file_index: u32,
    pub tag_id: &'a str,
    pub author_id: &'a str,
}

fn dm_tag_aad(t: &DmTagPlace<'_>) -> String {
    format!("hearth-td1|{}|{}|{}|{}|{}", t.dm_id, t.message_id, t.file_index, t.tag_id, t.author_id)
}

/// e2ee.js encryptDmTag(): `td1:<salt>:<iv>:<ct>`, the payload (`{n, fu}`) padded to exactly 256 bytes.
pub fn encrypt_dm_tag(
    mine: &SecretKey,
    their_pub_b64: &str,
    place: &DmTagPlace<'_>,
    payload_json: &str,
) -> Result<String, Error> {
    encrypt_dm_tag_rng(mine, their_pub_b64, place, payload_json, &mut os_fill)
}

fn encrypt_dm_tag_rng(
    mine: &SecretKey,
    their_pub_b64: &str,
    place: &DmTagPlace<'_>,
    payload_json: &str,
    rng: &mut dyn FnMut(&mut [u8]),
) -> Result<String, Error> {
    let plain = padded(payload_json);
    if plain.len() != 256 {
        return Err(Error::Invalid("tag too long"));
    }
    let info = format!("hearth-dm-tag-v1|{}", place.dm_id);
    satellite_seal(mine, their_pub_b64, "td1", &info, &plain, &dm_tag_aad(place), rng)
}

/// e2ee.js decryptDmTag().
pub fn decrypt_dm_tag(
    mine: &SecretKey,
    their_pub_b64: &str,
    place: &DmTagPlace<'_>,
    text: &str,
) -> Result<String, Error> {
    let info = format!("hearth-dm-tag-v1|{}", place.dm_id);
    let plain = satellite_open(mine, their_pub_b64, "td1", &info, &dm_tag_aad(place), text)?;
    payload_text(&plain)
}

/// e2ee.js LOOK_BYTES: a background's plaintext is always exactly this long.
pub const LOOK_BYTES: usize = 512;

fn dm_look_aad(dm_id: &str, version: u32, author_id: &str) -> Result<String, Error> {
    // e2ee.js lookVersion(): a whole number from 1 to 1e9.
    if !(1..=1_000_000_000).contains(&version) {
        return Err(Error::Invalid("bad background version"));
    }
    Ok(format!("hearth-lkd1|{dm_id}|{version}|{author_id}"))
}

/// e2ee.js encryptDmLook(): `lkd1:<salt>:<iv>:<ct>`, the JSON padded with spaces to exactly 512 bytes.
pub fn encrypt_dm_look(
    mine: &SecretKey,
    their_pub_b64: &str,
    dm_id: &str,
    version: u32,
    author_id: &str,
    payload_json: &str,
) -> Result<String, Error> {
    encrypt_dm_look_rng(mine, their_pub_b64, dm_id, version, author_id, payload_json, &mut os_fill)
}

fn encrypt_dm_look_rng(
    mine: &SecretKey,
    their_pub_b64: &str,
    dm_id: &str,
    version: u32,
    author_id: &str,
    payload_json: &str,
    rng: &mut dyn FnMut(&mut [u8]),
) -> Result<String, Error> {
    let aad = dm_look_aad(dm_id, version, author_id)?;
    if payload_json.len() > LOOK_BYTES {
        return Err(Error::Invalid("background too big"));
    }
    let mut plain = Zeroizing::new(payload_json.as_bytes().to_vec());
    plain.resize(LOOK_BYTES, b' ');
    satellite_seal(mine, their_pub_b64, "lkd1", &format!("hearth-dm-look-v1|{dm_id}"), &plain, &aad, rng)
}

/// e2ee.js decryptDmLook().
pub fn decrypt_dm_look(
    mine: &SecretKey,
    their_pub_b64: &str,
    dm_id: &str,
    version: u32,
    author_id: &str,
    text: &str,
) -> Result<String, Error> {
    let aad = dm_look_aad(dm_id, version, author_id)?;
    let plain = satellite_open(mine, their_pub_b64, "lkd1", &format!("hearth-dm-look-v1|{dm_id}"), &aad, text)?;
    if plain.len() != LOOK_BYTES {
        return Err(Error::Format("unknown format"));
    }
    payload_text(&plain)
}

/// `<prefix>:<salt>:<iv>:<ct>` with key HKDF(ECDH(me, them), salt, info) (the shape of d2, td1 and lkd1).
fn satellite_seal(
    mine: &SecretKey,
    their_pub_b64: &str,
    prefix: &str,
    info: &str,
    plain: &[u8],
    aad: &str,
    rng: &mut dyn FnMut(&mut [u8]),
) -> Result<String, Error> {
    let bits = dm_bits(mine, their_pub_b64)?;
    let mut salt = [0u8; 32];
    rng(&mut salt);
    let mut iv = [0u8; 12];
    rng(&mut iv);
    let key = hkdf32(bits.as_ref(), &salt, info.as_bytes());
    Ok(format!("{prefix}:{}:{}:{}", b64(&salt), b64(&iv), b64(&gcm_seal(&key, &iv, plain, aad))))
}

fn satellite_open(
    mine: &SecretKey,
    their_pub_b64: &str,
    prefix: &str,
    info: &str,
    aad: &str,
    text: &str,
) -> Result<Zeroizing<Vec<u8>>, Error> {
    let mut p = text.split(':');
    let (Some(v), Some(salt), Some(iv), Some(ct), None) = (p.next(), p.next(), p.next(), p.next(), p.next()) else {
        return Err(Error::Format("unknown format"));
    };
    if v != prefix {
        return Err(Error::Format("unknown format"));
    }
    let (salt, iv, ct) = (unb64(salt)?, unb64(iv)?, unb64(ct)?);
    let bits = dm_bits(mine, their_pub_b64)?;
    gcm_open(&hkdf32(bits.as_ref(), &salt, info.as_bytes()), &iv, &ct, aad)
}

// ---------------------------------------------------------------------------------------- post-quantum DM policy

/// Which format a new DM is written in (secure.js encryptDm), or why nothing may be written.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DmWrite {
    D2,
    D3,
}

/// Why a DM may not be written (secure.js encryptDm's errors).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DmWriteRefused {
    /// The DM is post-quantum, and this device does not have the account's seed: ask for the password.
    NeedPassword,
    /// The DM is post-quantum, and the peer's verified PQ key is not available: refuse rather than go P-256 only.
    PeerPqMissing,
}

/// secure.js encryptDm's choice: d3 once both sides have a verified PQ key; and once a DM has been seen post-quantum
/// on this device (`dm_seen_pq`, e2ee.js dmPqSeen), never d2 again, whatever the server lists.
pub fn dm_write_format(peer_pq_verified: bool, own_pq_seed: bool, dm_seen_pq: bool) -> Result<DmWrite, DmWriteRefused> {
    if !peer_pq_verified && !dm_seen_pq {
        return Ok(DmWrite::D2);
    }
    if !own_pq_seed && !dm_seen_pq {
        return Ok(DmWrite::D2);
    }
    if !own_pq_seed {
        return Err(DmWriteRefused::NeedPassword);
    }
    if !peer_pq_verified {
        return Err(DmWriteRefused::PeerPqMissing);
    }
    Ok(DmWrite::D3)
}

/// secure.js d2AfterPq(): a d2 from the peer dated (by its own authenticated `ts`) more than 10 minutes after this DM
/// went post-quantum (`first_pq_at`, e2ee.js dmFirstAt; 0 if never) is a downgrade and is flagged.
pub fn d2_after_pq(first_pq_at: i64, payload_ts: i64) -> bool {
    first_pq_at > 0 && payload_ts > 0 && payload_ts > first_pq_at.saturating_add(PQ_SKEW_MS)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::identity::tests::{s, secret, seed64, tape};
    use crate::tests::vectors;
    use serde_json::Value;

    fn person<'a>(v: &'a Value, name: &str) -> &'a Value {
        &v["people"][name]
    }
    fn pq(v: &Value, name: &str) -> PqKeyPair {
        pq_key_pair(&seed64(s(person(v, name), "pqSeed")))
    }

    #[test]
    fn padding_steps() {
        for (n, want) in [(0, 256), (255, 256), (256, 512), (4095, 4096), (4096, 5120), (5000, 5120), (5119, 5120)] {
            assert_eq!(padded(&"x".repeat(n)).len(), want, "{n}");
        }
    }

    #[test]
    fn d2_byte_for_byte_and_both_sides_read_it() {
        let v = vectors("dm.json");
        for c in v["d2"].as_array().unwrap() {
            let from = person(&v, s(c, "from"));
            let to = person(&v, s(c, "to"));
            let text = encrypt_d2_rng(
                &secret(s(from, "pkcs8")),
                s(to, "publicKey"),
                s(c, "dmId"),
                s(c, "authorId"),
                s(c, "payloadJson"),
                &mut tape(&c["rand"]),
            )
            .unwrap();
            assert_eq!(text, s(c, "text"), "{}", s(c, "name"));
            let want = DmOpened { json: s(c, "payloadJson").to_string(), legacy: false };
            let by_peer =
                decrypt_dm(&secret(s(to, "pkcs8")), s(from, "publicKey"), s(c, "dmId"), s(c, "authorId"), &text);
            assert_eq!(by_peer.unwrap(), want, "{}", s(c, "name"));
            let by_author =
                decrypt_dm(&secret(s(from, "pkcs8")), s(to, "publicKey"), s(c, "dmId"), s(c, "authorId"), &text);
            assert_eq!(by_author.unwrap(), want);
        }
    }

    #[test]
    fn v1_messages_and_files() {
        let v = vectors("dm.json");
        for c in v["v1"].as_array().unwrap() {
            let to = person(&v, s(c, "to"));
            let from = person(&v, s(c, "from"));
            let got =
                decrypt_dm(&secret(s(to, "pkcs8")), s(from, "publicKey"), s(c, "dmId"), s(c, "authorId"), s(c, "text"));
            assert_eq!(got.unwrap(), DmOpened { json: s(c, "payloadJson").to_string(), legacy: true });
        }
        for c in v["v1Files"].as_array().unwrap() {
            let to = person(&v, s(c, "to"));
            let from = person(&v, s(c, "from"));
            let got =
                decrypt_legacy_dm_file(&secret(s(to, "pkcs8")), s(from, "publicKey"), &unb64(s(c, "blob")).unwrap());
            assert_eq!(b64(&got.unwrap()), s(c, "plain"));
        }
    }

    #[test]
    fn d3_byte_for_byte_and_both_sides_read_it() {
        let v = vectors("dm.json");
        for c in v["d3"].as_array().unwrap() {
            let from = person(&v, s(c, "from"));
            let to = person(&v, s(c, "to"));
            let me = secret(s(from, "pkcs8"));
            let w = D3Write {
                dm_id: s(c, "dmId"),
                author_id: s(c, "authorId"),
                my_secret: &me,
                my_pub_b64: s(from, "publicKey"),
                my_pq_b64: s(from, "pqPublicKey"),
                peer_id: s(c, "peerId"),
                peer_pub_b64: s(to, "publicKey"),
                peer_pq_b64: s(to, "pqPublicKey"),
                payload_json: s(c, "payloadJson"),
            };
            let text = encrypt_d3_rng(&w, &secret(s(c, "ephPkcs8")), &mut tape(&c["rand"])).unwrap();
            assert_eq!(text, s(c, "text"), "{}", s(c, "name"));
            // The peer, with the author's key second of two candidates.
            let cands: Vec<&str> = c["bobCandidates"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
            let peer = secret(s(to, "pkcs8"));
            let peer_pq = pq(&v, s(c, "to"));
            let got = decrypt_d3(&D3Read {
                text: &text,
                dm_id: s(c, "dmId"),
                author_id: s(c, "authorId"),
                my_id: s(c, "peerId"),
                my_secret: &peer,
                my_pub_b64: s(to, "publicKey"),
                my_pq: &peer_pq,
                author_pubs: &cands,
            })
            .unwrap();
            assert_eq!(
                got,
                D3Opened { json: s(c, "payloadJson").to_string(), index: c["bobIndex"].as_u64().unwrap() as usize }
            );
            // The author, from the copy wrapped to themselves (any of their devices).
            let my_pq = pq(&v, s(c, "from"));
            let own = decrypt_d3(&D3Read {
                text: &text,
                dm_id: s(c, "dmId"),
                author_id: s(c, "authorId"),
                my_id: s(c, "authorId"),
                my_secret: &me,
                my_pub_b64: s(from, "publicKey"),
                my_pq: &my_pq,
                author_pubs: &[s(from, "publicKey")],
            })
            .unwrap();
            assert_eq!(own.json, s(c, "payloadJson"));
        }
    }

    #[test]
    fn rust_d3_round_trip_with_fresh_randomness() {
        let v = vectors("dm.json");
        let (a, b) = (person(&v, "alice"), person(&v, "bob"));
        let me = secret(s(a, "pkcs8"));
        let w = D3Write {
            dm_id: "dm",
            author_id: "u_alice",
            my_secret: &me,
            my_pub_b64: s(a, "publicKey"),
            my_pq_b64: s(a, "pqPublicKey"),
            peer_id: "u_bob",
            peer_pub_b64: s(b, "publicKey"),
            peer_pq_b64: s(b, "pqPublicKey"),
            payload_json: r#"{"t":"fresh"}"#,
        };
        let t1 = encrypt_d3(&w).unwrap();
        assert_ne!(t1, encrypt_d3(&w).unwrap(), "fresh randomness every time");
        let bob = secret(s(b, "pkcs8"));
        let bob_pq = pq(&v, "bob");
        let r = D3Read {
            text: &t1,
            dm_id: "dm",
            author_id: "u_alice",
            my_id: "u_bob",
            my_secret: &bob,
            my_pub_b64: s(b, "publicKey"),
            my_pq: &bob_pq,
            author_pubs: &[s(a, "publicKey")],
        };
        assert_eq!(decrypt_d3(&r).unwrap().json, r#"{"t":"fresh"}"#);
    }

    #[test]
    fn refuses_every_dm_e2ee_js_refuses() {
        let v = vectors("dm.json");
        let mut n = 0;
        for c in v["negative"].as_array().unwrap() {
            let me = person(&v, s(c, "me"));
            let my_secret = secret(s(me, "pkcs8"));
            let result = if s(c, "kind") == "d2" {
                let them = person(&v, s(c, "them"));
                decrypt_dm(&my_secret, s(them, "publicKey"), s(c, "dmId"), s(c, "authorId"), s(c, "text"))
                    .map(|o| o.json)
            } else {
                let my_pq = pq(&v, s(c, "me"));
                let cands: Vec<&str> =
                    c["authorPubs"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
                decrypt_d3(&D3Read {
                    text: s(c, "text"),
                    dm_id: s(c, "dmId"),
                    author_id: s(c, "authorId"),
                    my_id: s(me, "id"),
                    my_secret: &my_secret,
                    my_pub_b64: s(me, "publicKey"),
                    my_pq: &my_pq,
                    author_pubs: &cands,
                })
                .map(|o| o.json)
            };
            assert!(result.is_err(), "Rust accepts what e2ee.js refuses: {}", s(c, "name"));
            n += 1;
        }
        assert!(n >= 40);
    }

    #[test]
    fn refuses_to_encrypt_to_a_bad_pq_key() {
        let v = vectors("dm.json");
        let (a, b) = (person(&v, "alice"), person(&v, "bob"));
        let me = secret(s(a, "pkcs8"));
        for c in v["badPqKey"].as_array().unwrap() {
            let w = D3Write {
                dm_id: "dm_alice_bob",
                author_id: "u_alice",
                my_secret: &me,
                my_pub_b64: s(a, "publicKey"),
                my_pq_b64: s(c, "myPq"),
                peer_id: "u_bob",
                peer_pub_b64: s(b, "publicKey"),
                peer_pq_b64: s(c, "peerPq"),
                payload_json: r#"{"t":"x"}"#,
            };
            assert_eq!(encrypt_d3(&w).unwrap_err(), Error::Invalid("bad post-quantum key"), "{}", s(c, "name"));
        }
    }

    #[test]
    fn pq_public_key_checks_like_e2ee_js() {
        let v = vectors("sign.json");
        for c in v["pqPublic"].as_array().unwrap() {
            assert_eq!(is_pq_public_key(s(c, "key")), c["valid"].as_bool().unwrap(), "{}", s(c, "name"));
            assert_eq!(pq_fingerprint(s(c, "key")).as_deref(), c["fingerprint"].as_str(), "{}", s(c, "name"));
        }
        for (_, p) in v["people"].as_object().unwrap() {
            assert_eq!(pq_fingerprint(s(p, "pqPublicKey")).as_deref(), Some(s(p, "pqFingerprint")));
        }
    }

    #[test]
    fn hostile_d3_never_panics() {
        let v = vectors("dm.json");
        let b = person(&v, "bob");
        let bob = secret(s(b, "pkcs8"));
        let bob_pq = pq(&v, "bob");
        let good = s(&v["d3"][0], "text");
        let mut texts: Vec<String> = (0..good.len()).step_by(97).map(|i| good[..i].to_string()).collect();
        texts.push(good.replace(':', "::"));
        texts.push("d3:::::::".into());
        texts.push(format!("d3:{}", "A:".repeat(7)));
        for t in &texts {
            let r = D3Read {
                text: t,
                dm_id: "dm_alice_bob",
                author_id: "u_alice",
                my_id: "u_bob",
                my_secret: &bob,
                my_pub_b64: s(b, "publicKey"),
                my_pq: &bob_pq,
                author_pubs: &["not a key", s(person(&v, "alice"), "publicKey")],
            };
            assert!(decrypt_d3(&r).is_err());
            assert!(decrypt_dm(&bob, s(person(&v, "alice"), "publicKey"), "dm", "u", t).is_err());
        }
        assert!(decrypt_legacy_dm_file(&bob, s(person(&v, "alice"), "publicKey"), &[1, 2, 3]).is_err());
    }

    #[test]
    fn payload_text_is_json_parse() {
        assert_eq!(payload_text(b"{\"t\":\"cut \\ud83d\"}   ").unwrap(), "{\"t\":\"cut \\ud83d\"}");
        assert_eq!(payload_text(b"\xef\xbb\xbf{}  ").unwrap(), "{}");
        assert!(payload_text(b"{\"t\":").is_err());
        assert!(payload_text(b"{} x").is_err());
        assert!(payload_text(b"").is_err());
    }

    fn tag_place(c: &Value) -> DmTagPlace<'_> {
        DmTagPlace {
            dm_id: s(c, "dmId"),
            message_id: s(c, "messageId"),
            file_index: c["fileIndex"].as_u64().unwrap() as u32,
            tag_id: s(c, "tagId"),
            author_id: s(c, "authorId"),
        }
    }

    #[test]
    fn dm_tags_and_backgrounds_byte_for_byte() {
        let v = vectors("dm.json");
        for c in v["td1"].as_array().unwrap() {
            let (from, to) = (person(&v, s(c, "from")), person(&v, s(c, "to")));
            let text = encrypt_dm_tag_rng(
                &secret(s(from, "pkcs8")),
                s(to, "publicKey"),
                &tag_place(c),
                s(c, "payloadJson"),
                &mut tape(&c["rand"]),
            )
            .unwrap();
            assert_eq!(text, s(c, "text"), "{}", s(c, "name"));
            let back = decrypt_dm_tag(&secret(s(to, "pkcs8")), s(from, "publicKey"), &tag_place(c), &text).unwrap();
            assert_eq!(back, s(c, "payloadJson"));
        }
        for c in v["lkd1"].as_array().unwrap() {
            let (from, to) = (person(&v, s(c, "from")), person(&v, s(c, "to")));
            let version = c["version"].as_u64().unwrap() as u32;
            let text = encrypt_dm_look_rng(
                &secret(s(from, "pkcs8")),
                s(to, "publicKey"),
                s(c, "dmId"),
                version,
                s(c, "authorId"),
                s(c, "payloadJson"),
                &mut tape(&c["rand"]),
            )
            .unwrap();
            assert_eq!(text, s(c, "text"), "{}", s(c, "name"));
            let back = decrypt_dm_look(
                &secret(s(to, "pkcs8")),
                s(from, "publicKey"),
                s(c, "dmId"),
                version,
                s(c, "authorId"),
                &text,
            );
            assert_eq!(back.unwrap(), s(c, "payloadJson"));
        }
    }

    #[test]
    fn refuses_dm_tags_and_backgrounds_e2ee_js_refuses() {
        let v = vectors("dm.json");
        let (a, b) = (person(&v, "alice"), person(&v, "bob"));
        let (alice, bob) = (secret(s(a, "pkcs8")), secret(s(b, "pkcs8")));
        for c in v["satelliteNegative"].as_array().unwrap() {
            let version = || c["version"].as_u64().unwrap() as u32;
            let r = match s(c, "kind") {
                "td1" => decrypt_dm_tag(&bob, s(a, "publicKey"), &tag_place(c), s(c, "text")),
                "lkd1" => {
                    decrypt_dm_look(&bob, s(a, "publicKey"), s(c, "dmId"), version(), s(c, "authorId"), s(c, "text"))
                }
                "td1-write" => encrypt_dm_tag(&alice, s(b, "publicKey"), &tag_place(c), s(c, "payloadJson")),
                _ => encrypt_dm_look(
                    &alice,
                    s(b, "publicKey"),
                    s(c, "dmId"),
                    version(),
                    s(c, "authorId"),
                    s(c, "payloadJson"),
                ),
            };
            assert!(r.is_err(), "Rust accepts what e2ee.js refuses: {}", s(c, "name"));
        }
    }

    /// A small deterministic fuzzer: thousands of mutations of real messages (characters replaced, cut, doubled, ':'
    /// added or removed) must all come back as errors (or, rarely, the original), never a panic.
    #[test]
    fn mutated_messages_never_panic() {
        let v = vectors("dm.json");
        let (a, b) = (person(&v, "alice"), person(&v, "bob"));
        let bob = secret(s(b, "pkcs8"));
        let bob_pq = pq(&v, "bob");
        let alphabet = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=:";
        let mut x: u64 = 0x9e37_79b9_7f4a_7c15;
        let mut next = move || {
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            x
        };
        let seeds = [s(&v["d2"][0], "text"), s(&v["d3"][0], "text"), s(&v["td1"][0], "text"), s(&v["lkd1"][0], "text")];
        let place =
            DmTagPlace { dm_id: "dm_alice_bob", message_id: "m_1", file_index: 2, tag_id: "t_9", author_id: "u_alice" };
        for round in 0..2000 {
            let mut t = seeds[round % seeds.len()].as_bytes().to_vec();
            for _ in 0..1 + next() % 4 {
                let i = (next() as usize) % t.len().max(1);
                match next() % 4 {
                    0 if !t.is_empty() => t[i] = alphabet[(next() as usize) % alphabet.len()],
                    1 => t.truncate(i),
                    2 => t.insert(i.min(t.len()), b':'),
                    _ => {
                        let cut = t[i.min(t.len())..].to_vec();
                        t.extend_from_slice(&cut[..cut.len().min(40)]);
                    }
                }
            }
            let t = String::from_utf8(t).unwrap();
            let _ = decrypt_dm(&bob, s(a, "publicKey"), "dm_alice_bob", "u_alice", &t);
            let _ = decrypt_dm_tag(&bob, s(a, "publicKey"), &place, &t);
            let _ = decrypt_dm_look(&bob, s(a, "publicKey"), "dm_alice_bob", 7, "u_alice", &t);
            let _ = decrypt_d3(&D3Read {
                text: &t,
                dm_id: "dm_alice_bob",
                author_id: "u_alice",
                my_id: "u_bob",
                my_secret: &bob,
                my_pub_b64: s(b, "publicKey"),
                my_pq: &bob_pq,
                author_pubs: &[s(a, "publicKey")],
            });
            let _ = is_pq_public_key(&t);
            let _ = crate::identity::parse_public_key(&t);
            let _ = crate::sign::verify(s(a, "signPublicKey"), "x", &t);
            let _ = crate::sign::verify(&t, "x", &t);
        }
    }

    #[test]
    fn downgrade_policy() {
        // secure.js encryptDm, branch by branch.
        assert_eq!(dm_write_format(false, true, false), Ok(DmWrite::D2));
        assert_eq!(dm_write_format(true, false, false), Ok(DmWrite::D2));
        assert_eq!(dm_write_format(true, true, false), Ok(DmWrite::D3));
        assert_eq!(dm_write_format(true, true, true), Ok(DmWrite::D3));
        assert_eq!(dm_write_format(false, true, true), Err(DmWriteRefused::PeerPqMissing));
        assert_eq!(dm_write_format(true, false, true), Err(DmWriteRefused::NeedPassword));
        assert_eq!(dm_write_format(false, false, true), Err(DmWriteRefused::NeedPassword));
        // secure.js d2AfterPq.
        let first = 1_765_700_000_000;
        assert!(!d2_after_pq(0, first));
        assert!(!d2_after_pq(first, 0));
        assert!(!d2_after_pq(first, first + PQ_SKEW_MS));
        assert!(d2_after_pq(first, first + PQ_SKEW_MS + 1));
        assert!(!d2_after_pq(i64::MAX, i64::MAX));
    }
}
