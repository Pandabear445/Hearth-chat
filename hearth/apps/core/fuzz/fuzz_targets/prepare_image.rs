//! prepare_image (package MESSAGES; SHELL phase A stub): never panics on any bytes, whatever type they claim.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|bytes: &[u8]| {
    for mime in ["image/jpeg", "image/png", "image/webp", "image/gif"] {
        let _ = cindrly_ffi::api::media::prepare_image(bytes.to_vec(), mime.into());
    }
});
