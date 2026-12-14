//! C ABI for the iOS Notification Service Extension (header: include/cindrly_nse.h).
//!
//! The extension runs outside the app, without Flutter, in about 24 MB of memory, so it links the static library and
//! calls these directly. Never call Argon2id from it: 64 MiB is more than the extension may use. It only needs keys
//! the app already derived and stored in the shared Keychain.

use std::ffi::{c_char, CStr};

/// The core's version as a C string (static, never freed).
#[unsafe(no_mangle)]
pub extern "C" fn cindrly_core_version() -> *const c_char {
    concat!("cindrly-core ", env!("CARGO_PKG_VERSION"), "\0").as_ptr().cast()
}

/// Opens base64(iv):base64(ct) sealed with a 32-byte AES-256-GCM key (e2ee.js openBytes, no associated data).
/// Writes the plaintext to `out` and returns its length; -1 if it does not open, -2 if `out` is too small,
/// -3 if an argument is null or not UTF-8.
///
/// # Safety
/// `key` must point to 32 readable bytes, `sealed` to a NUL-terminated string, `out` to `out_len` writable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cindrly_open_sealed(
    key: *const u8,
    sealed: *const c_char,
    out: *mut u8,
    out_len: usize,
) -> isize {
    if key.is_null() || sealed.is_null() || out.is_null() {
        return -3;
    }
    // SAFETY: the caller promises 32 readable bytes at `key` and a NUL-terminated string at `sealed`.
    let key: &[u8; 32] = unsafe { &*(key.cast::<[u8; 32]>()) };
    let Ok(sealed) = (unsafe { CStr::from_ptr(sealed) }).to_str() else { return -3 };
    let Ok(plain) = cindrly_crypto::keys::open_sealed(key, sealed) else { return -1 };
    if plain.len() > out_len {
        return -2;
    }
    // SAFETY: the caller promises `out_len` writable bytes at `out`, and plain.len() <= out_len.
    unsafe { std::ptr::copy_nonoverlapping(plain.as_ptr(), out, plain.len()) };
    plain.len() as isize
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    #[test]
    fn version_is_a_c_string() {
        let v = unsafe { CStr::from_ptr(cindrly_core_version()) }.to_str().unwrap();
        assert!(v.starts_with("cindrly-core "));
    }

    #[test]
    fn open_sealed_round_trip_and_errors() {
        let key = [1u8; 32];
        let sealed = CString::new(cindrly_crypto::keys::seal_with_iv(&key, &[2u8; 12], b"hi")).unwrap();
        let mut out = [0u8; 8];
        let n = unsafe { cindrly_open_sealed(key.as_ptr(), sealed.as_ptr(), out.as_mut_ptr(), out.len()) };
        assert_eq!(&out[..n as usize], b"hi");
        let mut small = [0u8; 1];
        assert_eq!(unsafe { cindrly_open_sealed(key.as_ptr(), sealed.as_ptr(), small.as_mut_ptr(), 1) }, -2);
        let wrong = [9u8; 32];
        assert_eq!(unsafe { cindrly_open_sealed(wrong.as_ptr(), sealed.as_ptr(), out.as_mut_ptr(), 8) }, -1);
        assert_eq!(unsafe { cindrly_open_sealed(std::ptr::null(), sealed.as_ptr(), out.as_mut_ptr(), 8) }, -3);
    }
}
