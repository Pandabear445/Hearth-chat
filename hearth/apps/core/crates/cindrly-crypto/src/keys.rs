//! The identity envelope: the account's private keys, sealed with wrapKey and stored on the server
//! (e2ee.js createIdentity() / unwrapIdentity()).
//!
//! Sealed form: base64(iv) ":" base64(AES-256-GCM ciphertext), no associated data. Inside is either
//! - the P-256 private key as PKCS#8 (older accounts; PKCS#8 always starts with 0x30), or
//! - 'H' 'Q' 0x01, a 2-byte big-endian length n, n bytes of PKCS#8, then the 64-byte ML-KEM-768 seed (d || z).

use crate::{b64, unb64, Error};
use aes_gcm::{
    aead::{Aead, KeyInit, Payload},
    Aes256Gcm, Nonce,
};
use p256::{
    pkcs8::{DecodePrivateKey, EncodePublicKey},
    SecretKey,
};
use zeroize::Zeroizing;

/// An opened identity envelope. The secrets are wiped when it is dropped.
pub struct Identity {
    pub secret: SecretKey,
    /// The public key as e2ee.js publishes it: base64 of the 91-byte SPKI.
    pub public_key_b64: String,
    /// The ML-KEM-768 key seed, for accounts that have one.
    pub pq_seed: Option<Zeroizing<[u8; 64]>>,
}

/// Seals bytes as base64(iv):base64(ct) with a fresh random IV (e2ee.js sealBytes() with no associated data).
pub fn seal(key: &[u8; 32], plain: &[u8]) -> String {
    seal_inner(key, &random_iv(), plain, b"")
}

/// e2ee.js sealBytes(key, bytes, aad): the same, with UTF-8 `aad` as AES-GCM associated data. An empty `aad` is the
/// same as none (e2ee.js leaves a falsy aad out, and GCM treats no AAD and empty AAD alike).
pub fn seal_aad(key: &[u8; 32], plain: &[u8], aad: &str) -> String {
    seal_inner(key, &random_iv(), plain, aad.as_bytes())
}

/// Seals with a chosen IV. Only for tests (known-answer vectors): a reused IV under one key breaks AES-GCM.
#[cfg(test)]
pub(crate) fn seal_with_iv(key: &[u8; 32], iv: &[u8; 12], plain: &[u8]) -> String {
    seal_inner(key, iv, plain, b"")
}

/// [`seal_aad`] with a chosen IV, for the same reason only in tests.
#[cfg(test)]
pub(crate) fn seal_aad_with_iv(key: &[u8; 32], iv: &[u8; 12], plain: &[u8], aad: &str) -> String {
    seal_inner(key, iv, plain, aad.as_bytes())
}

fn random_iv() -> [u8; 12] {
    use rand_core::{OsRng, RngCore};
    let mut iv = [0u8; 12];
    OsRng.fill_bytes(&mut iv);
    iv
}

fn seal_inner(key: &[u8; 32], iv: &[u8; 12], plain: &[u8], aad: &[u8]) -> String {
    let cipher = Aes256Gcm::new(key.into());
    let ct = cipher.encrypt(Nonce::from_slice(iv), Payload { msg: plain, aad }).expect("AES-GCM seals any length");
    format!("{}:{}", b64(iv), b64(&ct))
}

/// Opens base64(iv):base64(ct) with a 32-byte AES-GCM key (e2ee.js openBytes() with no associated data).
pub fn open_sealed(key: &[u8; 32], sealed: &str) -> Result<Zeroizing<Vec<u8>>, Error> {
    open_sealed_aad(key, sealed, "")
}

/// e2ee.js openBytes(key, sealed, aad).
pub fn open_sealed_aad(key: &[u8; 32], sealed: &str, aad: &str) -> Result<Zeroizing<Vec<u8>>, Error> {
    let (iv, ct) = sealed.split_once(':').ok_or(Error::Format("sealed: no ':'"))?;
    let iv = unb64(iv)?;
    if iv.len() != 12 {
        return Err(Error::Format("sealed: iv length"));
    }
    let ct = unb64(ct)?;
    let cipher = Aes256Gcm::new(key.into());
    cipher
        .decrypt(Nonce::from_slice(&iv), Payload { msg: &ct, aad: aad.as_bytes() })
        .map(Zeroizing::new)
        .map_err(|_| Error::Auth)
}

/// Opens the identity envelope with the wrapKey from kdf::derive_argon2id (or derive_pbkdf2).
pub fn open_identity(wrap_key: &[u8; 32], enc_private_key: &str) -> Result<Identity, Error> {
    let bytes = open_sealed(wrap_key, enc_private_key)?;
    let (pkcs8, seed): (&[u8], Option<&[u8]>) = match bytes.first() {
        Some(0x30) => (&bytes[..], None),
        Some(0x48) => {
            if bytes.len() < 5 || bytes[1] != 0x51 || bytes[2] != 0x01 {
                return Err(Error::Invalid("envelope header"));
            }
            let n = u16::from_be_bytes([bytes[3], bytes[4]]) as usize;
            if bytes.len() != 5 + n + 64 {
                return Err(Error::Invalid("envelope length"));
            }
            (&bytes[5..5 + n], Some(&bytes[5 + n..]))
        }
        _ => return Err(Error::Invalid("envelope contents")),
    };
    let secret = SecretKey::from_pkcs8_der(pkcs8).map_err(|_| Error::Invalid("PKCS#8"))?;
    let spki = secret.public_key().to_public_key_der().map_err(|_| Error::Invalid("SPKI"))?;
    let pq_seed = seed.map(|s| {
        let mut out = Zeroizing::new([0u8; 64]);
        out.copy_from_slice(s);
        out
    });
    Ok(Identity { secret, public_key_b64: b64(spki.as_bytes()), pq_seed })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{kdf, tests::vectors};

    #[test]
    fn opens_an_envelope_made_by_e2ee_js() {
        let v = vectors("kdf.json");
        let e = &v["envelope"];
        let keys = kdf::derive_argon2id(e["password"].as_str().unwrap(), e["salt"].as_str().unwrap()).unwrap();
        let id = open_identity(&keys.wrap_key, e["encPrivateKey"].as_str().unwrap()).unwrap();
        assert_eq!(id.public_key_b64, e["publicKey"].as_str().unwrap());
        assert_eq!(id.public_key_b64.len(), 124, "91-byte SPKI");
        assert!(id.pq_seed.is_some());
    }

    #[test]
    fn a_wrong_password_does_not_open_it() {
        let v = vectors("kdf.json");
        let e = &v["envelope"];
        let keys = kdf::derive_argon2id("not the password", e["salt"].as_str().unwrap()).unwrap();
        assert!(matches!(open_identity(&keys.wrap_key, e["encPrivateKey"].as_str().unwrap()), Err(Error::Auth)));
    }
}
