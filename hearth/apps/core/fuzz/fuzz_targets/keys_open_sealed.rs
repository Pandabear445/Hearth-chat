//! keys::open_sealed (base64(iv):base64(ct), AES-256-GCM, e2ee.js openBytes) on any text: never panics, and nothing
//! the fuzzer can write without the key opens (GCM).
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|text: &str| {
    let key = [0x42u8; 32];
    assert!(cindrly_crypto::keys::open_sealed(&key, text).is_err());
});
