//! ML-KEM-768: libcrux (what cindrly-crypto uses) and RustCrypto ml-kem must both give exactly what noble 0.7.1 gives
//! in the web client (apps/vectors/out/mlkem.json, made by the real e2ee.js and ml-kem.js), and agree with each
//! other on random keys.

mod common;

use cindrly_crypto::mlkem::{self, PqKeyPair, PqPublicKey, CIPHERTEXT_BYTES, PUBLIC_BYTES};
use common::{hex, hex_array, s};
use kem::Decapsulate;
use ml_kem::{kem::Encapsulate as _, Ciphertext, EncapsulateDeterministic, EncodedSizeUser, KemCore, MlKem768, B32};
use proptest::prelude::*;

type RcDk = <MlKem768 as KemCore>::DecapsulationKey;
type RcEk = <MlKem768 as KemCore>::EncapsulationKey;

fn rustcrypto_keys(seed: &[u8; 64]) -> (RcDk, RcEk) {
    let d = B32::try_from(&seed[..32]).unwrap();
    let z = B32::try_from(&seed[32..]).unwrap();
    MlKem768::generate_deterministic(&d, &z)
}

fn rustcrypto_encaps(ek: &RcEk, m: &[u8; 32]) -> (Vec<u8>, Vec<u8>) {
    let (ct, ss) = ek.encapsulate_deterministic(&B32::try_from(&m[..]).unwrap()).unwrap();
    (ct.to_vec(), ss.to_vec())
}

fn rustcrypto_decaps(dk: &RcDk, ct: &[u8]) -> Vec<u8> {
    let ct = Ciphertext::<MlKem768>::try_from(ct).unwrap();
    dk.decapsulate(&ct).unwrap().to_vec()
}

#[test]
fn keygen_matches_noble() {
    let v = common::vectors("mlkem");
    let cases = v["keygen"].as_array().unwrap();
    assert!(cases.len() >= 8);
    for (i, c) in cases.iter().enumerate() {
        let seed: [u8; 64] = hex_array(c, "seed");
        let kp = PqKeyPair::from_seed(&seed);
        assert_eq!(kp.public_key().to_b64(), s(c, "publicKey"), "libcrux public key, case {i}");
        assert_eq!(kp.secret_bytes().to_vec(), hex(c, "secretKey"), "libcrux secret key, case {i}");
        assert_eq!(kp.public_key().fingerprint(), s(c, "fingerprint"), "fingerprint, case {i}");

        let (dk, ek) = rustcrypto_keys(&seed);
        assert_eq!(cindrly_crypto::b64(&ek.as_bytes()), s(c, "publicKey"), "RustCrypto public key, case {i}");
        assert_eq!(dk.as_bytes().to_vec(), hex(c, "secretKey"), "RustCrypto secret key, case {i}");
    }
}

#[test]
fn encapsulation_and_decapsulation_match_noble() {
    let v = common::vectors("mlkem");
    let keygen = v["keygen"].as_array().unwrap();
    for (i, c) in v["encaps"].as_array().unwrap().iter().enumerate() {
        let seed: [u8; 64] = hex_array(&keygen[c["key"].as_u64().unwrap() as usize], "seed");
        let m: [u8; 32] = hex_array(c, "m");
        let kp = PqKeyPair::from_seed(&seed);
        let (ct, ss) = kp.public_key().encapsulate_with_m(m);
        assert_eq!(ct.to_vec(), hex(c, "ciphertext"), "libcrux ciphertext, case {i}");
        assert_eq!(ss.to_vec(), hex(c, "sharedSecret"), "libcrux shared secret, case {i}");
        assert_eq!(
            kp.decapsulate(&hex(c, "ciphertext")).unwrap().to_vec(),
            hex(c, "sharedSecret"),
            "libcrux decaps {i}"
        );

        let (dk, ek) = rustcrypto_keys(&seed);
        let (rct, rss) = rustcrypto_encaps(&ek, &m);
        assert_eq!(rct, hex(c, "ciphertext"), "RustCrypto ciphertext, case {i}");
        assert_eq!(rss, hex(c, "sharedSecret"), "RustCrypto shared secret, case {i}");
        assert_eq!(rustcrypto_decaps(&dk, &hex(c, "ciphertext")), hex(c, "sharedSecret"), "RustCrypto decaps {i}");
    }
}

#[test]
fn implicit_rejection_matches_noble() {
    let v = common::vectors("mlkem");
    let keygen = v["keygen"].as_array().unwrap();
    for c in v["reject"].as_array().unwrap() {
        let seed: [u8; 64] = hex_array(&keygen[c["key"].as_u64().unwrap() as usize], "seed");
        let ct = hex(c, "ciphertext");
        let kp = PqKeyPair::from_seed(&seed);
        assert_eq!(kp.decapsulate(&ct).unwrap().to_vec(), hex(c, "sharedSecret"), "libcrux, {}", c["changed"]);
        let (dk, _) = rustcrypto_keys(&seed);
        assert_eq!(rustcrypto_decaps(&dk, &ct), hex(c, "sharedSecret"), "RustCrypto, {}", c["changed"]);
    }
}

#[test]
fn published_keys_are_judged_as_e2ee_js_judges_them() {
    let v = common::vectors("mlkem");
    let cases = v["keys"].as_array().unwrap();
    let mut rejected = 0;
    for c in cases {
        let name = s(c, "name");
        let parsed = PqPublicKey::from_b64(s(c, "publicKey"));
        let rust = if parsed.is_ok() { "accepted" } else { "rejected" };
        assert_eq!(rust, s(c, "js"), "verdict differs from e2ee.js isPqPublicKey: {name}");
        match (&parsed, c["fingerprint"].as_str()) {
            (Ok(k), Some(fp)) => assert_eq!(k.fingerprint(), fp, "{name}"),
            (Err(_), None) => {}
            _ => panic!("fingerprint presence differs: {name}"),
        }
        // The modulus check on the raw bytes, wherever they decode.
        if let (Some(ok), Ok(bytes)) = (c["modulusOk"].as_bool(), cindrly_crypto::unb64(s(c, "publicKey"))) {
            assert_eq!(mlkem::modulus_ok(&bytes), ok, "pqModulusOk differs: {name}");
            if bytes.len() == PUBLIC_BYTES {
                let lib = libcrux_validate(&bytes);
                assert_eq!(lib, ok, "libcrux validate_public_key differs: {name}");
            }
        }
        if parsed.is_err() {
            rejected += 1;
        }
    }
    assert!(rejected >= 10, "the negative vectors are there");
}

#[test]
fn wrong_length_ciphertexts_are_refused_like_noble() {
    let v = common::vectors("mlkem");
    let keygen = v["keygen"].as_array().unwrap();
    for c in v["ciphertextLength"].as_array().unwrap() {
        let seed: [u8; 64] = hex_array(&keygen[c["key"].as_u64().unwrap() as usize], "seed");
        let kp = PqKeyPair::from_seed(&seed);
        let n = c["length"].as_u64().unwrap() as usize;
        let rust = if kp.decapsulate(&vec![0u8; n]).is_ok() { "accepted" } else { "rejected" };
        assert_eq!(rust, s(c, "js"), "length {n}");
    }
}

fn libcrux_validate(bytes: &[u8]) -> bool {
    let arr: [u8; PUBLIC_BYTES] = bytes.try_into().unwrap();
    libcrux_ml_kem::mlkem768::validate_public_key(&libcrux_ml_kem::mlkem768::MlKem768PublicKey::from(arr))
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(64))]

    /// Random seeds and m: libcrux and RustCrypto give the same keys, ciphertexts and secrets, and decapsulate each
    /// other's ciphertexts.
    #[test]
    fn libcrux_and_rustcrypto_agree(seed in prop::array::uniform32(any::<u8>()), seed2 in prop::array::uniform32(any::<u8>()),
                                    m in prop::array::uniform32(any::<u8>())) {
        let mut full = [0u8; 64];
        full[..32].copy_from_slice(&seed);
        full[32..].copy_from_slice(&seed2);
        let kp = PqKeyPair::from_seed(&full);
        let (dk, ek) = rustcrypto_keys(&full);
        prop_assert_eq!(&kp.public_key().as_bytes()[..], &ek.as_bytes()[..]);
        prop_assert_eq!(&kp.secret_bytes()[..], &dk.as_bytes()[..]);
        let (ct, ss) = kp.public_key().encapsulate_with_m(m);
        let (rct, rss) = rustcrypto_encaps(&ek, &m);
        prop_assert_eq!(&ct[..], &rct[..]);
        prop_assert_eq!(&ss[..], &rss[..]);
        prop_assert_eq!(rustcrypto_decaps(&dk, &ct[..]), ss.to_vec());
        // Random-m encapsulation by RustCrypto opens with libcrux.
        let (rct2, rss2) = ek.encapsulate(&mut rand_core::OsRng).unwrap();
        prop_assert_eq!(kp.decapsulate(&rct2).unwrap().to_vec(), rss2.to_vec());
    }

    /// Any 1184 bytes: the explicit modulus check, libcrux's check and the parser agree.
    #[test]
    fn modulus_checks_agree(bytes in prop::collection::vec(any::<u8>(), PUBLIC_BYTES), force_valid in any::<bool>()) {
        let mut b = bytes;
        if force_valid {
            // Clamp every number below q so the valid branch is exercised too.
            for c in b[..1152].chunks_exact_mut(3) {
                c[1] &= 0x7f;
                c[2] &= 0x7f;
                c[1] &= 0xf7;
            }
        }
        let ours = mlkem::modulus_ok(&b);
        prop_assert_eq!(ours, libcrux_validate(&b));
        prop_assert_eq!(ours, PqPublicKey::from_bytes(&b).is_ok());
    }

    /// Any ciphertext of the right length decapsulates (implicit rejection), to the same bytes in both libraries.
    #[test]
    fn hostile_ciphertexts(ct in prop::collection::vec(any::<u8>(), CIPHERTEXT_BYTES)) {
        let seed = [3u8; 64];
        let kp = PqKeyPair::from_seed(&seed);
        let (dk, _) = rustcrypto_keys(&seed);
        prop_assert_eq!(kp.decapsulate(&ct).unwrap().to_vec(), rustcrypto_decaps(&dk, &ct));
    }

    /// Any string as a published key: never a panic, and only 1580-character base64 of an in-range key passes.
    #[test]
    fn hostile_public_key_text(text in ".{0,1700}") {
        if let Ok(k) = PqPublicKey::from_b64(&text) {
            prop_assert_eq!(text.len(), 1580);
            prop_assert!(mlkem::modulus_ok(k.as_bytes()));
        }
    }
}
