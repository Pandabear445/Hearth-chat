//! Published ML-KEM public keys: the base64 parser never panics, and on raw bytes our explicit FIPS 203 modulus check
//! (e2ee.js pqModulusOk), libcrux's validate_public_key and PqPublicKey::from_bytes always agree. Anything accepted
//! can be encapsulated to.
#![no_main]
use cindrly_crypto::mlkem::{modulus_ok, PqPublicKey, PUBLIC_BYTES};
use libfuzzer_sys::fuzz_target;

fuzz_target!(|input: &[u8]| {
    // Half the inputs are forced to 1184 bytes, so the modulus check sees full keys, not only wrong lengths.
    let mut fixed = input.to_vec();
    let data: &[u8] = if input.first().is_some_and(|b| b & 1 == 0) {
        fixed.resize(PUBLIC_BYTES, 0);
        &fixed
    } else {
        input
    };
    if let Ok(text) = std::str::from_utf8(data) {
        if let Ok(k) = PqPublicKey::from_b64(text) {
            assert!(modulus_ok(k.as_bytes()));
        }
    }
    let ours = modulus_ok(data);
    assert_eq!(ours, PqPublicKey::from_bytes(data).is_ok());
    if data.len() == PUBLIC_BYTES {
        let arr: [u8; PUBLIC_BYTES] = data.try_into().unwrap();
        let lib =
            libcrux_ml_kem::mlkem768::validate_public_key(&libcrux_ml_kem::mlkem768::MlKem768PublicKey::from(arr));
        assert_eq!(ours, lib, "explicit modulus check and libcrux disagree");
    }
    if let Ok(k) = PqPublicKey::from_bytes(data) {
        let (ct, _ss) = k.encapsulate();
        assert_eq!(ct.len(), 1088);
    }
});
