//! The iOS extension's C interface (cindrly_open_push, cindrly_open_push_notification) on hostile plaintext sealed
//! to the phone's keys, and on hostile `enc` text: never panics (a panic would abort the extension), and with
//! PUSH_OUT_MAX bytes of room it never answers -2.
#![no_main]
use cindrly_crypto::push::{self, PushKeys};
use cindrly_ffi::nse::{cindrly_open_push, cindrly_open_push_notification, PUSH_OUT_MAX};
use libfuzzer_sys::fuzz_target;
use std::ffi::CString;

fuzz_target!(|data: &[u8]| {
    let (private, auth) = ([7u8; 32], [5u8; 16]);
    let keys = PushKeys::from_parts(&private, &auth).unwrap();
    let mut out = vec![0u8; PUSH_OUT_MAX];
    let sealed = push::encrypt(data, &keys.public_bytes(), &auth, 4096).map(|b| cindrly_crypto::b64(&b)).ok();
    let raw = String::from_utf8_lossy(data).replace('\0', "");
    for enc in sealed.into_iter().chain([raw]) {
        let enc = CString::new(enc).unwrap();
        // SAFETY: valid keys, a NUL-terminated string and PUSH_OUT_MAX writable bytes.
        let n =
            unsafe { cindrly_open_push(private.as_ptr(), auth.as_ptr(), enc.as_ptr(), out.as_mut_ptr(), out.len()) };
        assert_ne!(n, -2);
        let n = unsafe {
            cindrly_open_push_notification(
                private.as_ptr(),
                auth.as_ptr(),
                enc.as_ptr(),
                1_765_700_000_000,
                out.as_mut_ptr(),
                out.len(),
            )
        };
        assert_ne!(n, -2);
        if n > 0 {
            assert!(std::str::from_utf8(&out[..n as usize]).is_ok());
        }
    }
});
