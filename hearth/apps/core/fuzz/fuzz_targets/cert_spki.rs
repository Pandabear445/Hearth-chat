//! cert_spki_sha256 (M4 TLS pinning) on any bytes: never panics; whatever it accepts hashes the same twice.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|der: &[u8]| {
    if let Ok(h) = cindrly_ffi::api::net::cert_spki_sha256(der.to_vec()) {
        assert_eq!(h.len(), 64);
        assert_eq!(cindrly_ffi::api::net::cert_spki_sha256(der.to_vec()).unwrap(), h);
    }
});
