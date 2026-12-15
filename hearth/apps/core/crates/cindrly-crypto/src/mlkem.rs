//! ML-KEM-768 (FIPS 203), the post-quantum half of the hybrid formats (e2ee.js:283-343, map-crypto section 3).
//!
//! The implementation is libcrux-ml-kem (formally verified; plan section 2). RustCrypto `ml-kem` is run against it in
//! the tests (tests/mlkem.rs), and both against noble 0.7.1, the library the web client vendors
//! (apps/vectors/out/mlkem.json, made by the real e2ee.js and ml-kem.js).
//!
//! - An account's key pair comes from a 64-byte seed `d || z` (ML-KEM.KeyGen_internal), which lives in the identity
//!   envelope (keys.rs). Same seed, same keys as noble's `ml_kem768.keygen(seed)`.
//! - A published public key is base64 of its 1184 bytes (1580 characters). It is only used if every one of its 768
//!   12-bit numbers is below q = 3329 (the FIPS 203 section 7.2 modulus check), checked here directly as
//!   e2ee.js:310-316 does.
//! - Decapsulation never fails on a ciphertext of the right length: a wrong one gives the implicit-rejection secret
//!   (J(z || c)), as FIPS 203 requires; the AES-GCM that follows then fails.

use crate::{b64, Error};
use base64::{
    alphabet,
    engine::{general_purpose::GeneralPurpose, GeneralPurposeConfig},
    Engine,
};
use libcrux_ml_kem::mlkem768::{self, MlKem768Ciphertext, MlKem768KeyPair, MlKem768PublicKey};
use rand_core::{OsRng, RngCore};
use sha2::{Digest, Sha256};
use zeroize::{Zeroize, Zeroizing};

/// Seed size: d (32) || z (32). e2ee.js PQ_SEED_BYTES.
pub const SEED_BYTES: usize = 64;
/// Encapsulation (public) key size. e2ee.js PQ_PUBLIC_BYTES.
pub const PUBLIC_BYTES: usize = 1184;
/// A published public key in base64 is exactly this long (e2ee.js pqPublicBytes).
pub const PUBLIC_B64_LEN: usize = 1580;
/// Ciphertext size. e2ee.js PQ_CT_BYTES.
pub const CIPHERTEXT_BYTES: usize = 1088;
/// FIPS 203 decapsulation key size (dk_pke || ek || H(ek) || z).
pub const SECRET_BYTES: usize = 2400;
/// Shared secret size.
pub const SHARED_BYTES: usize = 32;

const Q: u16 = 3329;

/// e2ee.js pqModulusOk(): the right length, and each of the 768 numbers (two per 3 bytes, low bits first) is below q.
/// Only public data goes in, so it need not be constant-time.
pub fn modulus_ok(bytes: &[u8]) -> bool {
    if bytes.len() != PUBLIC_BYTES {
        return false;
    }
    bytes[..1152].chunks_exact(3).all(|c| {
        let a = u16::from(c[0]) | (u16::from(c[1] & 0x0f) << 8);
        let b = u16::from(c[1] >> 4) | (u16::from(c[2]) << 4);
        a < Q && b < Q
    })
}

// atob(), which e2ee.js unb64 uses, ignores the unused low bits of the last character; padding is still required
// here because a published key is exactly 1580 characters, which only a padded encoding of 1184 bytes is.
const LENIENT_TRAILING: GeneralPurpose =
    GeneralPurpose::new(&alphabet::STANDARD, GeneralPurposeConfig::new().with_decode_allow_trailing_bits(true));

/// A published ML-KEM-768 public key that passed the checks e2ee.js makes (isPqPublicKey).
#[derive(Clone, PartialEq, Eq)]
pub struct PqPublicKey(Box<[u8; PUBLIC_BYTES]>);

impl std::fmt::Debug for PqPublicKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "PqPublicKey({})", self.fingerprint())
    }
}

impl PqPublicKey {
    /// From the 1184 raw bytes; refuses any other length and out-of-range numbers.
    pub fn from_bytes(bytes: &[u8]) -> Result<Self, Error> {
        if bytes.len() != PUBLIC_BYTES {
            return Err(Error::Format("ML-KEM public key length"));
        }
        if !modulus_ok(bytes) {
            return Err(Error::Invalid("ML-KEM public key out of range"));
        }
        let mut b = Box::new([0u8; PUBLIC_BYTES]);
        b.copy_from_slice(bytes);
        // libcrux makes the same check; the two must agree (they are fuzzed against each other).
        debug_assert!(mlkem768::validate_public_key(&MlKem768PublicKey::from(&*b)));
        Ok(Self(b))
    }

    /// From the published base64 (exactly 1580 characters, as e2ee.js requires).
    pub fn from_b64(text: &str) -> Result<Self, Error> {
        if text.len() != PUBLIC_B64_LEN {
            return Err(Error::Format("ML-KEM public key length"));
        }
        let bytes = LENIENT_TRAILING.decode(text).map_err(|_| Error::Format("base64"))?;
        Self::from_bytes(&bytes)
    }

    pub fn as_bytes(&self) -> &[u8; PUBLIC_BYTES] {
        &self.0
    }

    /// Base64 as e2ee.js publishes it.
    pub fn to_b64(&self) -> String {
        b64(&self.0[..])
    }

    /// The short fingerprint the server lists as `user.pq`: base64 of the first 16 bytes of SHA-256 (e2ee.js:332).
    pub fn fingerprint(&self) -> String {
        b64(&Sha256::digest(&self.0[..])[..16])
    }

    /// Encapsulates to this key with fresh randomness: (ciphertext, shared secret).
    pub fn encapsulate(&self) -> (Box<[u8; CIPHERTEXT_BYTES]>, Zeroizing<[u8; SHARED_BYTES]>) {
        let mut m = Zeroizing::new([0u8; 32]);
        OsRng.fill_bytes(m.as_mut());
        self.encapsulate_m(*m)
    }

    /// Encapsulation with a caller-chosen `m`, only for known-answer tests (feature `test-vectors`).
    #[cfg(any(test, feature = "test-vectors"))]
    pub fn encapsulate_with_m(&self, m: [u8; 32]) -> (Box<[u8; CIPHERTEXT_BYTES]>, Zeroizing<[u8; SHARED_BYTES]>) {
        self.encapsulate_m(m)
    }

    fn encapsulate_m(&self, m: [u8; 32]) -> (Box<[u8; CIPHERTEXT_BYTES]>, Zeroizing<[u8; SHARED_BYTES]>) {
        // libcrux wipes its copy of m.
        let (ct, mut ss) = mlkem768::encapsulate(&MlKem768PublicKey::from(&*self.0), m);
        let mut out = Box::new([0u8; CIPHERTEXT_BYTES]);
        out.copy_from_slice(ct.as_ref());
        let secret = Zeroizing::new(ss);
        ss.zeroize();
        (out, secret)
    }
}

/// An account's ML-KEM-768 key pair, made from its seed. The secret key is wiped when this is dropped.
pub struct PqKeyPair {
    pair: MlKem768KeyPair,
    public: PqPublicKey,
}

impl std::fmt::Debug for PqKeyPair {
    // Never print the secret key.
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("PqKeyPair").field("public", &self.public).finish_non_exhaustive()
    }
}

impl PqKeyPair {
    /// ML-KEM.KeyGen_internal(d = seed[0..32], z = seed[32..64]), as noble's keygen(seed) and e2ee.js pqKeyPair().
    pub fn from_seed(seed: &[u8; SEED_BYTES]) -> Self {
        // libcrux wipes the copy it is given.
        let pair = mlkem768::generate_key_pair(*seed);
        let mut pk = Box::new([0u8; PUBLIC_BYTES]);
        pk.copy_from_slice(pair.pk());
        Self { pair, public: PqPublicKey(pk) }
    }

    /// From a seed of any length: refuses anything but 64 bytes (e2ee.js "Bad post-quantum key").
    pub fn from_seed_slice(seed: &[u8]) -> Result<Self, Error> {
        let mut s = Zeroizing::new([0u8; SEED_BYTES]);
        if seed.len() != SEED_BYTES {
            return Err(Error::Invalid("ML-KEM seed length"));
        }
        s.copy_from_slice(seed);
        Ok(Self::from_seed(&s))
    }

    pub fn public_key(&self) -> &PqPublicKey {
        &self.public
    }

    /// The FIPS 203 decapsulation key (2400 bytes), only for known-answer tests (feature `test-vectors`).
    #[cfg(any(test, feature = "test-vectors"))]
    pub fn secret_bytes(&self) -> &[u8; SECRET_BYTES] {
        self.pair.sk()
    }

    /// Decapsulates a ciphertext. Refuses a wrong length (as noble does); a wrong ciphertext of the right length
    /// gives the implicit-rejection secret, never an error (FIPS 203).
    pub fn decapsulate(&self, ciphertext: &[u8]) -> Result<Zeroizing<[u8; SHARED_BYTES]>, Error> {
        let ct: [u8; CIPHERTEXT_BYTES] =
            ciphertext.try_into().map_err(|_| Error::Format("ML-KEM ciphertext length"))?;
        let mut ss = mlkem768::decapsulate(self.pair.private_key(), &MlKem768Ciphertext::from(ct));
        let out = Zeroizing::new(ss);
        ss.zeroize();
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn modulus_check_edges() {
        let mut b = [0u8; PUBLIC_BYTES];
        assert!(modulus_ok(&b));
        b[0] = 0x00;
        b[1] = 0x0d; // 0xd00 = 3328
        assert!(modulus_ok(&b));
        b[0] = 0x01; // 3329
        assert!(!modulus_ok(&b));
        assert!(!modulus_ok(&[0u8; PUBLIC_BYTES - 1]));
        // The last 32 bytes (rho) are not numbers.
        let mut c = [0u8; PUBLIC_BYTES];
        c[1152..].fill(0xff);
        assert!(modulus_ok(&c));
    }

    #[test]
    fn round_trip() {
        let kp = PqKeyPair::from_seed(&[7u8; 64]);
        let pk = PqPublicKey::from_b64(&kp.public_key().to_b64()).unwrap();
        let (ct, ss) = pk.encapsulate();
        assert_eq!(*kp.decapsulate(&ct[..]).unwrap(), *ss);
        assert_eq!(kp.decapsulate(&ct[1..]).unwrap_err(), Error::Format("ML-KEM ciphertext length"));
        assert!(!format!("{kp:?}").contains("secret"));
    }
}
