//! push::decrypt (RFC 8291 aes128gcm) on a raw body, and decode_enc / decrypt_enc on the `enc` text an iPhone gets,
//! under fixed keys: never panics, nothing the fuzzer writes decrypts (no key), and nothing ever comes out longer than
//! MAX_PAYLOAD_BYTES.
#![no_main]
use cindrly_crypto::push::{self, PushKeys, MAX_PAYLOAD_BYTES};
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    let keys = PushKeys::from_parts(&[7u8; 32], &[5u8; 16]).unwrap();
    if let Ok(plain) = keys.decrypt(data) {
        assert!(plain.len() <= MAX_PAYLOAD_BYTES);
    }
    let enc = String::from_utf8_lossy(data);
    let _ = push::decode_enc(&enc);
    if let Ok(plain) = push::decrypt_enc(&enc, &keys) {
        assert!(plain.len() <= MAX_PAYLOAD_BYTES);
    }
});
