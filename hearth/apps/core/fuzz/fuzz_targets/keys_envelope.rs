//! keys::open_identity past the AES-GCM layer: the fuzzer's bytes are sealed with the wrap key first, so the
//! envelope parser itself ('H''Q'0x01 | u16 length | PKCS#8 | 64-byte ML-KEM seed, or bare PKCS#8) sees hostile
//! plaintext. It must never panic, and must refuse anything whose lengths don't add up.
#![no_main]
use aes_gcm::{
    aead::{Aead, KeyInit},
    Aes256Gcm, Nonce,
};
use libfuzzer_sys::fuzz_target;

fuzz_target!(|plain: &[u8]| {
    let key = [7u8; 32];
    let iv = [9u8; 12];
    let ct = Aes256Gcm::new_from_slice(&key).unwrap().encrypt(Nonce::from_slice(&iv), plain).unwrap();
    let sealed = format!("{}:{}", cindrly_crypto::b64(&iv), cindrly_crypto::b64(&ct));
    if let Ok(id) = cindrly_crypto::keys::open_identity(&key, &sealed) {
        assert_eq!(id.public_key_b64.len(), 124);
        match plain[0] {
            0x30 => assert!(id.pq_seed.is_none()),
            0x48 => {
                let n = u16::from_be_bytes([plain[3], plain[4]]) as usize;
                assert_eq!(plain.len(), 5 + n + 64);
                assert!(id.pq_seed.is_some());
            }
            _ => panic!("opened an envelope with an unknown first byte"),
        }
    }
});
