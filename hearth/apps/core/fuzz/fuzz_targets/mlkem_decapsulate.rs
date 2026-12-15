//! ML-KEM decapsulation of hostile ciphertexts: never panics; the wrong length is an error, the right length always
//! gives a secret (implicit rejection), the same one every time.
#![no_main]
use cindrly_crypto::mlkem::{PqKeyPair, CIPHERTEXT_BYTES};
use libfuzzer_sys::fuzz_target;
use std::sync::OnceLock;

static KEY: OnceLock<PqKeyPair> = OnceLock::new();

fuzz_target!(|data: &[u8]| {
    // Half the inputs are forced to the real length, so the decapsulation itself is fuzzed, not only the length check.
    let mut fixed = data.to_vec();
    let ct: &[u8] = if data.first().is_some_and(|b| b & 1 == 0) {
        fixed.resize(CIPHERTEXT_BYTES, 0);
        &fixed
    } else {
        data
    };
    let kp = KEY.get_or_init(|| PqKeyPair::from_seed(&[5u8; 64]));
    match kp.decapsulate(ct) {
        Ok(ss) => {
            assert_eq!(ct.len(), CIPHERTEXT_BYTES);
            assert_eq!(*ss, *kp.decapsulate(ct).unwrap());
        }
        Err(_) => assert_ne!(ct.len(), CIPHERTEXT_BYTES),
    }
});
