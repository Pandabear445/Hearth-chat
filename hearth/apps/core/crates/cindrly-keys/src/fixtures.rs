//! Test fixtures: the vector files the real e2ee.js made (apps/vectors/out) and the people in them. Shared by the
//! unit tests (`crate::fixtures`) and the integration tests (`tests/common`).
#![allow(dead_code)]

use cindrly_crypto::group::{public_key_b64, sign_public_key_b64, signing_key_from_pkcs8, PqKeyPair, Recipient};
use cindrly_crypto::unb64;
use p256::ecdsa::SigningKey;
use p256::pkcs8::DecodePrivateKey;
use p256::SecretKey;
use serde_json::Value;

/// A vector file made by apps/vectors (committed under apps/vectors/out).
pub fn vectors(name: &str) -> Value {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../vectors/out").join(name);
    let text = std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
    serde_json::from_str(&text).unwrap()
}

pub fn s<'a>(v: &'a Value, k: &str) -> &'a str {
    v[k].as_str().unwrap_or_else(|| panic!("missing {k}"))
}

/// A person from a vector file: identity key, signing key, ML-KEM key pair.
pub struct Person {
    pub id: String,
    pub secret: SecretKey,
    pub public_key: String,
    pub sign_key: SigningKey,
    pub sign_public_key: String,
    pub pq: PqKeyPair,
    pub pq_seed: [u8; 64],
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
        pq_seed: seed,
    };
    assert_eq!(p.public_key, s(v, "publicKey"), "identity SPKI as WebCrypto exports it");
    assert_eq!(p.sign_public_key, s(v, "signPublicKey"), "signing SPKI as WebCrypto exports it");
    p
}

impl Person {
    pub fn me(&self) -> Recipient<'_> {
        Recipient { id: &self.id, secret: &self.secret, public_key_b64: &self.public_key, pq: Some(&self.pq) }
    }
}
