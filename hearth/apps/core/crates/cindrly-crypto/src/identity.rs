//! The account's identity key and its password envelope, as e2ee.js has them (map-crypto.md sections 0, 1c, 2).
//!
//! - The identity key is ECDH P-256. Its public half is published as base64 of the 91-byte SPKI WebCrypto exports,
//!   and only that one spelling is taken ([`canonical_key`], e2ee.js canonicalKey).
//! - The private half travels as PKCS#8, laid out exactly as WebCrypto exports it ([`pkcs8_der`]).
//! - The envelope (`encPrivateKey`) is sealBytes(wrapKey, bytes) with no associated data, where bytes are either the
//!   PKCS#8 alone (accounts from before 1.40) or `'H' 'Q' 0x01 | u16 BE length | PKCS#8 | 64-byte ML-KEM seed`.
//! - Proofs to the server (password reset, signing-key upload): HMAC-SHA256 keyed with ECDH against a one-off server key.

use crate::{b64, dm, keys, unb64, Error};
use hmac::{Hmac, Mac};
use p256::{elliptic_curve::sec1::ToEncodedPoint, pkcs8::DecodePrivateKey, PublicKey, SecretKey};
use rand_core::{OsRng, RngCore};
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;
use zeroize::Zeroizing;

/// The first 27 bytes of every P-256 SPKI WebCrypto exports (the last one is 0x04: an uncompressed point follows).
pub const SPKI_P256_PREFIX: [u8; 27] = [
    0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce,
    0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00, 0x04,
];
/// What comes before the 32-byte private scalar in a PKCS#8 that WebCrypto exports for P-256 (ECDH and ECDSA alike).
const PKCS8_P256_PREFIX: [u8; 36] = [
    0x30, 0x81, 0x87, 0x02, 0x01, 0x00, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08,
    0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x04, 0x6d, 0x30, 0x6b, 0x02, 0x01, 0x01, 0x04, 0x20,
];
/// Between the scalar and the public point: `[1] BIT STRING`.
const PKCS8_P256_PUBLIC: [u8; 5] = [0xa1, 0x44, 0x03, 0x42, 0x00];
/// The envelope's header since 1.40 ('H', 'Q', version 1).
const ENVELOPE: [u8; 3] = [0x48, 0x51, 0x01];
/// The ML-KEM-768 seed (d || z) kept in the envelope.
pub const PQ_SEED_BYTES: usize = 64;

/// Fills a buffer from the operating system's random generator. Every function that needs randomness takes such a
/// filler internally, so the tests can replay the exact bytes e2ee.js drew for a vector.
pub(crate) fn os_fill(buf: &mut [u8]) {
    OsRng.fill_bytes(buf);
}

/// HKDF-SHA256 with a 32-byte output (e2ee.js hkdfAes: used directly as an AES-256-GCM key).
pub(crate) fn hkdf32(ikm: &[u8], salt: &[u8], info: &[u8]) -> Zeroizing<[u8; 32]> {
    let mut out = Zeroizing::new([0u8; 32]);
    hkdf::Hkdf::<Sha256>::new(Some(salt), ikm)
        .expand(info, out.as_mut())
        .expect("32 bytes is a valid HKDF-SHA256 length");
    out
}

/// ECDH P-256 as WebCrypto deriveBits(256) gives it: the raw x-coordinate, not hashed.
pub(crate) fn ecdh(mine: &SecretKey, theirs: &PublicKey) -> Zeroizing<[u8; 32]> {
    let shared = p256::ecdh::diffie_hellman(mine.to_nonzero_scalar(), theirs.as_affine());
    let mut out = Zeroizing::new([0u8; 32]);
    out.copy_from_slice(shared.raw_secret_bytes());
    out
}

/// e2ee.js canonicalKey(): the one spelling of a P-256 public key this app takes (base64 with padding of the 91-byte
/// SPKI with an uncompressed point, exactly as WebCrypto exports it). Like e2ee.js, this checks the text only.
pub fn canonical_key(k: &str) -> bool {
    let b = k.as_bytes();
    if b.len() != 124
        || &b[122..] != b"=="
        || !b[..122].iter().all(|c| c.is_ascii_alphanumeric() || *c == b'+' || *c == b'/')
    {
        return false;
    }
    match unb64(k) {
        Ok(bytes) => bytes.len() == 91 && bytes[..27] == SPKI_P256_PREFIX && b64(&bytes) == k,
        Err(_) => false,
    }
}

/// A public key in its canonical spelling ([`canonical_key`]) that is also a point on P-256.
pub fn parse_public_key(k: &str) -> Result<PublicKey, Error> {
    if !canonical_key(k) {
        return Err(Error::Invalid("public key not in its canonical form"));
    }
    let bytes = unb64(k)?;
    PublicKey::from_sec1_bytes(&bytes[26..]).map_err(|_| Error::Invalid("public key not on P-256"))
}

/// The published form of a P-256 public key: base64 of its 91-byte SPKI.
pub fn public_key_b64(public: &PublicKey) -> String {
    let point = public.to_encoded_point(false);
    let mut spki = Vec::with_capacity(91);
    spki.extend_from_slice(&SPKI_P256_PREFIX[..26]);
    spki.extend_from_slice(point.as_bytes());
    b64(&spki)
}

/// The private key as PKCS#8, byte for byte as WebCrypto exportKey('pkcs8') writes it (138 bytes, public key included).
pub fn pkcs8_der(secret: &SecretKey) -> Zeroizing<Vec<u8>> {
    let mut out = Zeroizing::new(Vec::with_capacity(138));
    out.extend_from_slice(&PKCS8_P256_PREFIX);
    out.extend_from_slice(&secret.to_bytes());
    out.extend_from_slice(&PKCS8_P256_PUBLIC);
    out.extend_from_slice(secret.public_key().to_encoded_point(false).as_bytes());
    out
}

/// A P-256 private key from PKCS#8 (what WebCrypto importKey('pkcs8') takes for P-256).
pub fn secret_from_pkcs8(der: &[u8]) -> Result<SecretKey, Error> {
    SecretKey::from_pkcs8_der(der).map_err(|_| Error::Invalid("PKCS#8"))
}

/// What the envelope holds, taken apart (e2ee.js unpackIdentity). The PQ seed is `None` in a pre-1.40 envelope.
pub struct EnvelopeParts {
    pub pkcs8: Zeroizing<Vec<u8>>,
    pub pq_seed: Option<Zeroizing<[u8; PQ_SEED_BYTES]>>,
}

/// e2ee.js packIdentity(): `'H' 'Q' 0x01 | length (u16 BE) | PKCS#8 | seed`.
pub fn pack_envelope(pkcs8: &[u8], pq_seed: &[u8; PQ_SEED_BYTES]) -> Result<Zeroizing<Vec<u8>>, Error> {
    let n = u16::try_from(pkcs8.len()).map_err(|_| Error::Invalid("PKCS#8 too long"))?;
    let mut out = Zeroizing::new(Vec::with_capacity(5 + pkcs8.len() + PQ_SEED_BYTES));
    out.extend_from_slice(&ENVELOPE);
    out.extend_from_slice(&n.to_be_bytes());
    out.extend_from_slice(pkcs8);
    out.extend_from_slice(pq_seed);
    Ok(out)
}

/// e2ee.js unpackIdentity(): anything not starting with 'H' is a pre-1.40 envelope (PKCS#8 alone, which always
/// starts with 0x30); otherwise the header and the exact length are checked.
pub fn unpack_envelope(bytes: &[u8]) -> Result<EnvelopeParts, Error> {
    if bytes.first() != Some(&ENVELOPE[0]) {
        return Ok(EnvelopeParts { pkcs8: Zeroizing::new(bytes.to_vec()), pq_seed: None });
    }
    if bytes.len() < 5 || bytes[1] != ENVELOPE[1] || bytes[2] != ENVELOPE[2] {
        return Err(Error::Invalid("unknown key format"));
    }
    let n = u16::from_be_bytes([bytes[3], bytes[4]]) as usize;
    if bytes.len() != 5 + n + PQ_SEED_BYTES {
        return Err(Error::Invalid("unknown key format"));
    }
    let mut seed = Zeroizing::new([0u8; PQ_SEED_BYTES]);
    seed.copy_from_slice(&bytes[5 + n..]);
    Ok(EnvelopeParts { pkcs8: Zeroizing::new(bytes[5..5 + n].to_vec()), pq_seed: Some(seed) })
}

/// The bytes an identity is sealed as: the 1.40 form with its seed, or PKCS#8 alone without one.
pub fn envelope_bytes(id: &keys::Identity) -> Result<Zeroizing<Vec<u8>>, Error> {
    let pkcs8 = pkcs8_der(&id.secret);
    match &id.pq_seed {
        Some(seed) => pack_envelope(&pkcs8, seed),
        None => Ok(pkcs8),
    }
}

/// Seals an identity with wrapKey (e2ee.js sealBytes(wrapKey, packIdentity(...)), no associated data, fresh IV).
pub fn seal_identity(wrap_key: &[u8; 32], id: &keys::Identity) -> Result<String, Error> {
    Ok(keys::seal(wrap_key, &envelope_bytes(id)?))
}

/// Opens an envelope (e2ee.js unwrapIdentity): the identity key, its public key and the PQ seed if there is one.
pub fn open_identity(wrap_key: &[u8; 32], enc_private_key: &str) -> Result<keys::Identity, Error> {
    let bytes = keys::open_sealed(wrap_key, enc_private_key)?;
    identity_from_parts(unpack_envelope(&bytes)?)
}

fn identity_from_parts(parts: EnvelopeParts) -> Result<keys::Identity, Error> {
    let secret = secret_from_pkcs8(&parts.pkcs8)?;
    let public_key_b64 = public_key_b64(&secret.public_key());
    Ok(keys::Identity { secret, public_key_b64, pq_seed: parts.pq_seed })
}

/// A new account's keys (e2ee.js createIdentity): the identity key, a PQ seed, and the envelope sealed with wrapKey.
pub struct NewIdentity {
    pub identity: keys::Identity,
    pub enc_private_key: String,
}

impl std::fmt::Debug for NewIdentity {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("NewIdentity").field("public_key_b64", &self.identity.public_key_b64).finish_non_exhaustive()
    }
}

/// e2ee.js createIdentity(wrapKey).
pub fn create_identity(wrap_key: &[u8; 32]) -> NewIdentity {
    let secret = SecretKey::random(&mut OsRng);
    create_identity_rng(wrap_key, secret, &mut os_fill)
}

/// The same with the identity key given and the random bytes drawn in e2ee.js's order (the seed, then the IV).
fn create_identity_rng(wrap_key: &[u8; 32], secret: SecretKey, rng: &mut dyn FnMut(&mut [u8])) -> NewIdentity {
    let mut seed = Zeroizing::new([0u8; PQ_SEED_BYTES]);
    rng(seed.as_mut());
    let identity = keys::Identity { public_key_b64: public_key_b64(&secret.public_key()), secret, pq_seed: Some(seed) };
    let mut iv = [0u8; 12];
    rng(&mut iv);
    let bytes = envelope_bytes(&identity).expect("a 138-byte PKCS#8 fits the envelope");
    let enc_private_key = keys::seal_inner(wrap_key, &iv, &bytes, b"");
    NewIdentity { identity, enc_private_key }
}

/// e2ee.js rewrapPrivateKey(old, new, encPrivateKey): the same bytes (seed included) sealed with another key. Used for
/// a password change, the PBKDF2 upgrade and the recovery copy.
pub fn rewrap_private_key(
    old_wrap_key: &[u8; 32],
    new_wrap_key: &[u8; 32],
    enc_private_key: &str,
) -> Result<String, Error> {
    rewrap_rng(old_wrap_key, new_wrap_key, enc_private_key, &mut os_fill)
}

pub(crate) fn rewrap_rng(
    old_wrap_key: &[u8; 32],
    new_wrap_key: &[u8; 32],
    enc_private_key: &str,
    rng: &mut dyn FnMut(&mut [u8]),
) -> Result<String, Error> {
    let bytes = keys::open_sealed(old_wrap_key, enc_private_key)?;
    let mut iv = [0u8; 12];
    rng(&mut iv);
    Ok(keys::seal_inner(new_wrap_key, &iv, &bytes, b""))
}

/// What [`add_pq_to_envelope`] gives (e2ee.js addPqToEnvelope's result).
pub struct PqEnvelope {
    pub enc_private_key: String,
    pub pq_seed: Zeroizing<[u8; PQ_SEED_BYTES]>,
    /// False when the envelope already had a seed and was given back unchanged.
    pub changed: bool,
}

/// e2ee.js addPqToEnvelope(wrapKey, encPrivateKey, { replace, seed }): an envelope from before 1.40 (or, with
/// `replace`, any) sealed again with `seed` or a new one inside, the same identity key.
pub fn add_pq_to_envelope(
    wrap_key: &[u8; 32],
    enc_private_key: &str,
    replace: bool,
    seed: Option<&[u8; PQ_SEED_BYTES]>,
) -> Result<PqEnvelope, Error> {
    add_pq_rng(wrap_key, enc_private_key, replace, seed, &mut os_fill)
}

fn add_pq_rng(
    wrap_key: &[u8; 32],
    enc_private_key: &str,
    replace: bool,
    seed: Option<&[u8; PQ_SEED_BYTES]>,
    rng: &mut dyn FnMut(&mut [u8]),
) -> Result<PqEnvelope, Error> {
    let bytes = keys::open_sealed(wrap_key, enc_private_key)?;
    let parts = unpack_envelope(&bytes)?;
    if let (Some(have), false) = (&parts.pq_seed, replace) {
        return Ok(PqEnvelope { enc_private_key: enc_private_key.to_string(), pq_seed: have.clone(), changed: false });
    }
    let mut new_seed = Zeroizing::new([0u8; PQ_SEED_BYTES]);
    match seed {
        Some(s) => new_seed.copy_from_slice(s),
        None => rng(new_seed.as_mut()),
    }
    let packed = pack_envelope(&parts.pkcs8, &new_seed)?;
    let mut iv = [0u8; 12];
    rng(&mut iv);
    Ok(PqEnvelope { enc_private_key: keys::seal_inner(wrap_key, &iv, &packed, b""), pq_seed: new_seed, changed: true })
}

/// What [`pick_reset_seed`] decides (e2ee.js pickResetSeed).
pub struct ResetSeed {
    pub seed: Option<Zeroizing<[u8; PQ_SEED_BYTES]>>,
    /// The seed is the one for the PQ key the account publishes now.
    pub in_envelope: bool,
    /// It came from this device and has to be put into the new envelope.
    pub put_kept: bool,
}

/// e2ee.js pickResetSeed(envelopeSeed, keptSeed, listedPub): which PQ seed goes on after a reset with the recovery key.
pub fn pick_reset_seed(
    envelope_seed: Option<&[u8; PQ_SEED_BYTES]>,
    kept_seed: Option<&[u8; PQ_SEED_BYTES]>,
    listed_pub: Option<&str>,
) -> ResetSeed {
    let copy = |s: &[u8; PQ_SEED_BYTES]| Zeroizing::new(*s);
    let listed = match listed_pub {
        Some(l) if !l.is_empty() => l,
        _ => {
            return ResetSeed { seed: envelope_seed.map(copy), in_envelope: envelope_seed.is_some(), put_kept: false };
        }
    };
    let fits = |s: Option<&[u8; PQ_SEED_BYTES]>| s.is_some_and(|s| dm::pq_key_pair(s).public_key().to_b64() == listed);
    if fits(envelope_seed) {
        return ResetSeed { seed: envelope_seed.map(copy), in_envelope: true, put_kept: false };
    }
    if fits(kept_seed) {
        return ResetSeed { seed: kept_seed.map(copy), in_envelope: true, put_kept: true };
    }
    ResetSeed { seed: envelope_seed.map(copy), in_envelope: false, put_kept: false }
}

/// e2ee.js envelopeHash(encPrivateKey): hex SHA-256 of the envelope's text (sent as `fromEnvelope`).
pub fn envelope_hash(enc_private_key: &str) -> String {
    hex::encode(Sha256::digest(enc_private_key.as_bytes()))
}

fn hmac_proof(mine: &SecretKey, server_pub_b64: &str, text: &str) -> Result<String, Error> {
    let bits = ecdh(mine, &parse_public_key(server_pub_b64)?);
    let mut mac = Hmac::<Sha256>::new_from_slice(bits.as_ref()).expect("HMAC takes any key length");
    mac.update(text.as_bytes());
    Ok(b64(&mac.finalize().into_bytes()))
}

/// e2ee.js resetKeyProof(): proves to the server that this device holds the account's identity key (a password reset
/// that keeps the old keys).
pub fn reset_key_proof(mine: &SecretKey, server_pub_b64: &str, nonce: &str, user_id: &str) -> Result<String, Error> {
    hmac_proof(mine, server_pub_b64, &format!("hearth-reset-proof|{user_id}|{nonce}"))
}

/// e2ee.js signKeyProof(): the same proof bound to a new signing key being uploaded.
pub fn sign_key_proof(
    mine: &SecretKey,
    server_pub_b64: &str,
    nonce: &str,
    user_id: &str,
    sign_public_key: &str,
) -> Result<String, Error> {
    hmac_proof(mine, server_pub_b64, &format!("hearth-sign-key-proof|{user_id}|{nonce}|{sign_public_key}"))
}

/// e2ee.js ownsPublicKey(): whether a public key (as the server lists it) is the public half of this private key.
/// e2ee.js checks it with an ECDH round trip; here the public key is computed and compared. Only the canonical
/// spelling counts, as secure.js requires (canonicalKey before ownsPublicKey).
pub fn owns_public_key(mine: &SecretKey, pub_b64: &str) -> bool {
    match parse_public_key(pub_b64) {
        Ok(p) => {
            let a = p.to_encoded_point(false);
            let b = mine.public_key().to_encoded_point(false);
            a.as_bytes().ct_eq(b.as_bytes()).into()
        }
        Err(_) => false,
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::tests::vectors;
    use serde_json::Value;

    pub fn s<'a>(v: &'a Value, k: &str) -> &'a str {
        v[k].as_str().unwrap_or_else(|| panic!("missing {k}"))
    }
    pub fn key32(b64key: &str) -> [u8; 32] {
        unb64(b64key).unwrap().try_into().unwrap()
    }
    pub fn seed64(b64seed: &str) -> [u8; 64] {
        unb64(b64seed).unwrap().try_into().unwrap()
    }
    /// Replays the random bytes e2ee.js drew for a vector ("rand"), in order, checking each draw's size.
    pub fn tape(v: &Value) -> impl FnMut(&mut [u8]) {
        let mut draws: Vec<Vec<u8>> =
            v.as_array().expect("rand").iter().map(|x| unb64(x.as_str().unwrap()).unwrap()).collect();
        draws.reverse();
        move |buf: &mut [u8]| {
            let next = draws.pop().expect("Rust drew more random bytes than e2ee.js");
            assert_eq!(next.len(), buf.len(), "Rust drew a different size than e2ee.js");
            buf.copy_from_slice(&next);
        }
    }
    pub fn secret(pkcs8_b64: &str) -> SecretKey {
        secret_from_pkcs8(&unb64(pkcs8_b64).unwrap()).unwrap()
    }

    #[test]
    fn pkcs8_and_spki_are_webcrypto_s_bytes() {
        let v = vectors("identity.json");
        for (name, p) in v["people"].as_object().unwrap() {
            let sk = secret(s(p, "pkcs8"));
            assert_eq!(b64(&pkcs8_der(&sk)), s(p, "pkcs8"), "{name}");
            assert_eq!(public_key_b64(&sk.public_key()), s(p, "publicKey"), "{name}");
            let sign = secret(s(p, "signPkcs8"));
            assert_eq!(b64(&pkcs8_der(&sign)), s(p, "signPkcs8"), "{name} signing key");
        }
    }

    #[test]
    fn creates_the_same_envelope_as_e2ee_js() {
        let v = vectors("identity.json");
        for (name, p) in v["people"].as_object().unwrap() {
            let wrap = key32(s(p, "wrapKey"));
            let made = create_identity_rng(&wrap, secret(s(p, "pkcs8")), &mut tape(&p["identityRand"]));
            assert_eq!(made.enc_private_key, s(p, "encPrivateKey"), "{name}");
            let iv: [u8; 12] = unb64(p["identityRand"][1].as_str().unwrap()).unwrap().try_into().unwrap();
            let bytes = envelope_bytes(&made.identity).unwrap();
            assert_eq!(keys::seal_with_iv(&wrap, &iv, &bytes), s(p, "encPrivateKey"), "{name}: sealBytes layout");
            assert_eq!(b64(made.identity.pq_seed.as_deref().unwrap()), s(p, "pqSeed"));
            let opened = open_identity(&wrap, s(p, "encPrivateKey")).unwrap();
            assert_eq!(opened.public_key_b64, s(p, "publicKey"));
            assert_eq!(b64(opened.pq_seed.as_deref().unwrap()), s(p, "pqSeed"));
            assert_eq!(
                dm::pq_key_pair(&seed64(s(p, "pqSeed"))).public_key().to_b64(),
                s(p, "pqPublicKey"),
                "{name} ML-KEM key"
            );
            // The public sealing function (fresh IV) opens to the same identity.
            let again = open_identity(&wrap, &seal_identity(&wrap, &opened).unwrap()).unwrap();
            assert_eq!(again.public_key_b64, s(p, "publicKey"));
        }
        // With a wrapKey from a password (Argon2id).
        let pw = &v["password"];
        let keys = crate::kdf::derive_argon2id(s(pw, "password"), s(pw, "salt")).unwrap();
        let made = create_identity_rng(&keys.wrap_key, secret(s(pw, "pkcs8")), &mut tape(&pw["rand"]));
        assert_eq!(made.enc_private_key, s(pw, "encPrivateKey"));
        let opened = open_identity(&keys.wrap_key, s(pw, "encPrivateKey")).unwrap();
        assert_eq!(opened.public_key_b64, s(pw, "publicKey"));
    }

    #[test]
    fn legacy_envelope_and_adding_a_pq_seed() {
        let v = vectors("identity.json");
        let l = &v["legacy"];
        let wrap = key32(s(l, "wrapKey"));
        let opened = open_identity(&wrap, s(l, "encPrivateKey")).unwrap();
        assert!(opened.pq_seed.is_none());
        assert_eq!(opened.public_key_b64, s(l, "publicKey"));
        for c in l["addPq"].as_array().unwrap() {
            let given = c["seed"].as_str().map(seed64);
            let r =
                add_pq_rng(&wrap, s(c, "in"), c["replace"].as_bool().unwrap(), given.as_ref(), &mut tape(&c["rand"]))
                    .unwrap();
            assert_eq!(r.enc_private_key, s(c, "out"), "{}", s(c, "name"));
            assert_eq!(b64(r.pq_seed.as_ref()), s(c, "pqSeed"));
            assert_eq!(r.changed, c["changed"].as_bool().unwrap());
        }
    }

    #[test]
    fn rewrap_and_envelope_hash() {
        let v = vectors("identity.json");
        let r = &v["rewrap"];
        let out = rewrap_rng(&key32(s(r, "from")), &key32(s(r, "to")), s(r, "in"), &mut tape(&r["rand"])).unwrap();
        assert_eq!(out, s(r, "out"));
        for c in v["envelopeHash"].as_array().unwrap() {
            assert_eq!(envelope_hash(s(c, "in")), s(c, "hash"));
        }
    }

    #[test]
    fn canonical_key_like_e2ee_js() {
        let v = vectors("identity.json");
        for c in v["canonicalKey"].as_array().unwrap() {
            let want = c["canonical"].as_bool().unwrap();
            assert_eq!(canonical_key(s(c, "key")), want, "{}", s(c, "name"));
            assert_eq!(parse_public_key(s(c, "key")).is_ok(), want, "{}", s(c, "name"));
        }
        // The right spelling of a point that is not on the curve.
        let mut bad = SPKI_P256_PREFIX.to_vec();
        bad.extend_from_slice(&[0x11; 64]);
        assert!(canonical_key(&b64(&bad)));
        assert_eq!(parse_public_key(&b64(&bad)).unwrap_err(), Error::Invalid("public key not on P-256"));
    }

    #[test]
    fn proofs_and_owning_a_key() {
        let v = vectors("identity.json");
        let pr = &v["proofs"];
        let alice = secret(s(&v["people"]["alice"], "pkcs8"));
        let r = &pr["reset"];
        assert_eq!(
            reset_key_proof(&alice, s(pr, "serverPublicKey"), s(r, "nonce"), s(r, "userId")).unwrap(),
            s(r, "proof")
        );
        let k = &pr["signKey"];
        assert_eq!(
            sign_key_proof(&alice, s(pr, "serverPublicKey"), s(k, "nonce"), s(k, "userId"), s(k, "signPublicKey"))
                .unwrap(),
            s(k, "proof")
        );
        for c in v["owns"].as_array().unwrap() {
            assert_eq!(owns_public_key(&secret(s(c, "pkcs8")), s(c, "publicKey")), c["owns"].as_bool().unwrap());
        }
    }

    #[test]
    fn pick_reset_seed_like_e2ee_js() {
        let v = vectors("identity.json");
        for c in v["pickResetSeed"].as_array().unwrap() {
            let env = c["envelopeSeed"].as_str().map(seed64);
            let kept = c["keptSeed"].as_str().map(seed64);
            let r = pick_reset_seed(env.as_ref(), kept.as_ref(), c["listedPub"].as_str());
            assert_eq!(r.seed.as_ref().map(|x| b64(x.as_ref())).as_deref(), c["seed"].as_str(), "{}", s(c, "name"));
            assert_eq!(r.in_envelope, c["inEnvelope"].as_bool().unwrap(), "{}", s(c, "name"));
            assert_eq!(r.put_kept, c["putKept"].as_bool().unwrap(), "{}", s(c, "name"));
        }
    }

    #[test]
    fn refuses_what_e2ee_js_refuses() {
        let v = vectors("identity.json");
        for c in v["negative"].as_array().unwrap() {
            assert!(open_identity(&key32(s(c, "wrapKey")), s(c, "encPrivateKey")).is_err(), "{}", s(c, "name"));
        }
    }

    #[test]
    fn envelope_parsing_never_panics() {
        for len in 0..80 {
            let mut b = vec![0x48, 0x51, 0x01, 0x00, 0x05];
            b.resize(len, 0xaa);
            let _ = unpack_envelope(&b);
        }
        assert!(unpack_envelope(&[]).is_ok_and(|p| p.pq_seed.is_none()));
        assert!(pack_envelope(&vec![0u8; 0x1_0000], &[0; 64]).is_err());
    }
}
