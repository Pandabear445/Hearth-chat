//! unb64 (e2ee.js unb64) on any text: never panics, and whatever it accepts re-encodes to the same text.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|text: &str| {
    if let Ok(bytes) = cindrly_crypto::unb64(text) {
        assert_eq!(cindrly_crypto::b64(&bytes), text);
    }
});
