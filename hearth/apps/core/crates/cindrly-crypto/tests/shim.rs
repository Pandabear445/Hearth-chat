//! The vector framework itself: in seeded mode the shim signs with RFC 6979 (apps/vectors/lib/rfc6979.mjs), and
//! Rust's p256 signer must give the same bytes, so signed formats can be compared byte for byte in every area.

mod common;

use common::{hex_array, s};
use p256::ecdsa::{signature::Signer, signature::Verifier, Signature, SigningKey, VerifyingKey};
use p256::pkcs8::DecodePublicKey;

#[test]
fn rust_signs_like_the_seeded_shim() {
    let v = common::vectors("shim");
    for k in v["signing"].as_array().unwrap() {
        let d: [u8; 32] = hex_array(k, "d");
        let sk = SigningKey::from_slice(&d).unwrap();
        let spki = cindrly_crypto::unb64(s(k, "signPublicKey")).unwrap();
        let vk = VerifyingKey::from_public_key_der(&spki).unwrap();
        assert_eq!(&vk, sk.verifying_key());
        for c in k["sigs"].as_array().unwrap() {
            let text = s(c, "text");
            let ours: Signature = sk.sign(text.as_bytes());
            assert_eq!(cindrly_crypto::b64(&ours.to_bytes()), s(c, "sig"), "signature of {text:?}");
            let theirs = Signature::from_slice(&cindrly_crypto::unb64(s(c, "sig")).unwrap()).unwrap();
            assert!(vk.verify(text.as_bytes(), &theirs).is_ok());
            assert_eq!(c["verifies"], true);
        }
    }
}
