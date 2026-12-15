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

/// Room for any output of cindrly_open_push and cindrly_open_push_notification: neither ever writes more, so with an
/// `out` this big they never return -2 (header: CINDRLY_PUSH_OUT_MAX). A push's plaintext is at most
/// push::MAX_PAYLOAD_BYTES (decrypt refuses more), and the notification JSON is bounded by display()'s limits (title
/// 120, body and public text 240 characters each, at most 6 bytes per character escaped; tag 107 and url 74 bytes),
/// about 3.9 KB.
pub const PUSH_OUT_MAX: usize = cindrly_crypto::push::MAX_PAYLOAD_BYTES;

/// Copies `bytes` to `out` and returns the length, or -2 if `out_len` is too small.
///
/// # Safety
/// `out` must point to `out_len` writable bytes.
unsafe fn write_out(bytes: &[u8], out: *mut u8, out_len: usize) -> isize {
    if bytes.len() > out_len {
        return -2;
    }
    // SAFETY: the caller promises `out_len` writable bytes at `out`, and bytes.len() <= out_len.
    unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), out, bytes.len()) };
    bytes.len() as isize
}

/// The phone's push keys and the decrypted push, or the C error code.
///
/// # Safety
/// As for cindrly_open_push.
unsafe fn open_push(
    private_key: *const u8,
    auth: *const u8,
    enc: *const c_char,
) -> Result<cindrly_crypto::push::Plaintext, isize> {
    use cindrly_crypto::push::{self, PushError, PushKeys};
    if private_key.is_null() || auth.is_null() || enc.is_null() {
        return Err(-3);
    }
    // SAFETY: the caller promises 32 and 16 readable bytes and a NUL-terminated string.
    let (private_key, auth) =
        unsafe { (std::slice::from_raw_parts(private_key, 32), std::slice::from_raw_parts(auth, 16)) };
    let Ok(enc) = (unsafe { CStr::from_ptr(enc) }).to_str() else { return Err(-3) };
    let keys = PushKeys::from_parts(private_key, auth).map_err(|_| -5isize)?;
    push::decrypt_enc(enc, &keys).map_err(|e| match e {
        PushError::Decrypt | PushError::Padding => -1,
        PushError::Base64 | PushError::Header | PushError::Key | PushError::TooLong => -4,
        PushError::Auth => -5,
    })
}

/// Decrypts a push the server encrypted to this phone (RFC 8291, aes128gcm; server/apns.js): `enc` is the `enc` of the
/// APNs payload (standard base64; base64url and missing padding are accepted), `private_key` the phone's raw 32-byte
/// P-256 push key and `auth` its 16-byte auth secret. Writes the plaintext (the push JSON) to `out` and returns its
/// length; -1 if it does not decrypt (wrong keys or changed on the way), -2 if `out` is too small (never with
/// PUSH_OUT_MAX bytes), -3 if an argument is null or not UTF-8, -4 if `enc` is not base64, not an aes128gcm body or
/// longer than PUSH_OUT_MAX once decrypted, -5 if the keys are not valid.
///
/// # Safety
/// `private_key` must point to 32 readable bytes, `auth` to 16, `enc` to a NUL-terminated string, `out` to
/// `out_len` writable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cindrly_open_push(
    private_key: *const u8,
    auth: *const u8,
    enc: *const c_char,
    out: *mut u8,
    out_len: usize,
) -> isize {
    if out.is_null() {
        return -3;
    }
    // SAFETY: passed on from this function's own contract.
    match unsafe { open_push(private_key, auth, enc) } {
        // SAFETY: the caller promises `out_len` writable bytes at `out`.
        Ok(plain) => unsafe { write_out(&plain, out, out_len) },
        Err(code) => code,
    }
}

/// cindrly_open_push, then reads the push by the app's rules (PushPayload, PushPolicy) at `now_ms` (the phone's clock,
/// ms since 1970) and writes what the notification shows as UTF-8 JSON:
/// `{"title","body","tag","url","ring","missedCall","publicText"}`. An empty title means: keep the alert's own.
/// `url` is always an address inside the app. Returns the JSON's length (never more than PUSH_OUT_MAX), the codes of
/// cindrly_open_push, or -6 if it decrypted but is not a Cindrly push (then show the alert as it came).
///
/// # Safety
/// As for cindrly_open_push.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cindrly_open_push_notification(
    private_key: *const u8,
    auth: *const u8,
    enc: *const c_char,
    now_ms: i64,
    out: *mut u8,
    out_len: usize,
) -> isize {
    if out.is_null() {
        return -3;
    }
    // SAFETY: passed on from this function's own contract.
    let plain = match unsafe { open_push(private_key, auth, enc) } {
        Ok(p) => p,
        Err(code) => return code,
    };
    let Some(payload) = cindrly_crypto::push::PushPayload::parse(&plain) else { return -6 };
    // SAFETY: the caller promises `out_len` writable bytes at `out`.
    unsafe { write_out(payload.display(now_ms).to_json().as_bytes(), out, out_len) }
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
        let sealed = CString::new(cindrly_crypto::keys::seal(&key, b"hi")).unwrap();
        let mut out = [0u8; 8];
        let n = unsafe { cindrly_open_sealed(key.as_ptr(), sealed.as_ptr(), out.as_mut_ptr(), out.len()) };
        assert_eq!(&out[..n as usize], b"hi");
        let mut small = [0u8; 1];
        assert_eq!(unsafe { cindrly_open_sealed(key.as_ptr(), sealed.as_ptr(), small.as_mut_ptr(), 1) }, -2);
        let wrong = [9u8; 32];
        assert_eq!(unsafe { cindrly_open_sealed(wrong.as_ptr(), sealed.as_ptr(), out.as_mut_ptr(), 8) }, -1);
        assert_eq!(unsafe { cindrly_open_sealed(std::ptr::null(), sealed.as_ptr(), out.as_mut_ptr(), 8) }, -3);
    }

    #[test]
    fn open_push_with_the_apns_fixture() {
        use cindrly_crypto::push::PushKeys;
        let path =
            std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../../test/fixtures/apns-enc-vector.json");
        let v: serde_json_lite::Fixture = serde_json_lite::read(&path);
        let keys = PushKeys::from_parts(&v.private_key, &v.auth).unwrap();
        let enc = CString::new(v.enc.clone()).unwrap();
        let mut out = vec![0u8; 4096];
        let n = unsafe {
            cindrly_open_push(v.private_key.as_ptr(), keys.auth.as_ptr(), enc.as_ptr(), out.as_mut_ptr(), out.len())
        };
        assert_eq!(std::str::from_utf8(&out[..n as usize]).unwrap(), v.plaintext);
        let n = unsafe {
            cindrly_open_push_notification(
                v.private_key.as_ptr(),
                v.auth.as_ptr(),
                enc.as_ptr(),
                0,
                out.as_mut_ptr(),
                out.len(),
            )
        };
        let shown = std::str::from_utf8(&out[..n as usize]).unwrap();
        assert!(shown.contains(r#""title":"Alex""#) && shown.contains(r#""url":"/#m/42""#), "{shown}");
        let mut small = [0u8; 4];
        let p = v.private_key.as_ptr();
        let a = v.auth.as_ptr();
        assert_eq!(unsafe { cindrly_open_push(p, a, enc.as_ptr(), small.as_mut_ptr(), 4) }, -2);
        let wrong_auth = [0u8; 16];
        assert_eq!(unsafe { cindrly_open_push(p, wrong_auth.as_ptr(), enc.as_ptr(), out.as_mut_ptr(), 4096) }, -1);
        let zero = [0u8; 32];
        assert_eq!(unsafe { cindrly_open_push(zero.as_ptr(), a, enc.as_ptr(), out.as_mut_ptr(), 4096) }, -5);
        let junk = CString::new("not base64!").unwrap();
        assert_eq!(unsafe { cindrly_open_push(p, a, junk.as_ptr(), out.as_mut_ptr(), 4096) }, -4);
        assert_eq!(unsafe { cindrly_open_push(p, a, std::ptr::null(), out.as_mut_ptr(), 4096) }, -3);
        assert_eq!(unsafe { cindrly_open_push(p, a, enc.as_ptr(), std::ptr::null_mut(), 4096) }, -3);
        // A push that decrypts but is not a Cindrly one (no tag).
        let other = cindrly_crypto::push::encrypt(b"{}", &keys.public_bytes(), &v.auth, 4096).unwrap();
        let other = CString::new(cindrly_crypto::b64(&other)).unwrap();
        assert_eq!(unsafe { cindrly_open_push_notification(p, a, other.as_ptr(), 0, out.as_mut_ptr(), 4096) }, -6);
    }

    #[test]
    fn push_out_max_is_always_enough_room() {
        use cindrly_crypto::push::{encrypt, PushKeys};
        let keys = PushKeys::from_parts(&[7u8; 32], &[5u8; 16]).unwrap();
        let (p, a) = ([7u8; 32], [5u8; 16]);
        let seal = |plain: &[u8]| {
            CString::new(cindrly_crypto::b64(&encrypt(plain, &keys.public_bytes(), &a, 4096).unwrap())).unwrap()
        };
        let mut out = vec![0u8; PUSH_OUT_MAX];
        let mut shown = 0;
        // The longest notification JSON: every text at its limit in the characters that take the most bytes.
        // (the character as JSON text in the push)
        for unit in ["\\u0001", "\\\"", "\\\\", "🔥", "\u{2028}", "é", "x"] {
            let long = |n: usize| unit.repeat(n);
            let tag = format!("c:{}", "a".repeat(98));
            for (t, b, g) in [(200, 400, 0), (120, 240, 80), (60, 200, 60)] {
                let push = format!(
                    r#"{{"title":"{}","body":"{}","generic":"{}","tag":"{tag}","url":"/#call/dm:abc","at":0}}"#,
                    long(t),
                    long(b),
                    long(g)
                );
                let plain = push.into_bytes();
                let Some(_) = cindrly_crypto::push::PushPayload::parse(&plain) else { continue };
                let enc = seal(&plain);
                for now in [0, i64::MAX] {
                    let n = unsafe {
                        cindrly_open_push_notification(
                            p.as_ptr(),
                            a.as_ptr(),
                            enc.as_ptr(),
                            now,
                            out.as_mut_ptr(),
                            out.len(),
                        )
                    };
                    assert!(n > 0, "{unit}: {n}");
                    shown += 1;
                }
            }
        }
        assert!(shown >= 30, "{shown}");
        // A push that decrypts to more than that is refused (-4), never answered with -2.
        let enc = seal(&vec![b' '; PUSH_OUT_MAX + 1]);
        assert_eq!(unsafe { cindrly_open_push(p.as_ptr(), a.as_ptr(), enc.as_ptr(), out.as_mut_ptr(), out.len()) }, -4);
        let enc = seal(&vec![b' '; PUSH_OUT_MAX]);
        assert_eq!(
            unsafe { cindrly_open_push(p.as_ptr(), a.as_ptr(), enc.as_ptr(), out.as_mut_ptr(), out.len()) },
            PUSH_OUT_MAX as isize
        );
    }
}

/// Reads the one fixture file the FFI tests use without another dependency: the four fields are plain strings.
#[cfg(test)]
mod serde_json_lite {
    pub struct Fixture {
        pub private_key: Vec<u8>,
        pub auth: Vec<u8>,
        pub enc: String,
        pub plaintext: String,
    }
    fn field(text: &str, key: &str) -> String {
        let start = text.find(&format!("\"{key}\": \"")).unwrap() + key.len() + 5;
        let mut out = String::new();
        let mut chars = text[start..].chars();
        while let Some(c) = chars.next() {
            match c {
                '"' => return out,
                '\\' => out.push(chars.next().unwrap()),
                c => out.push(c),
            }
        }
        panic!("{key}")
    }
    fn b64url(s: &str) -> Vec<u8> {
        cindrly_crypto::jscompat::atob(&s.replace('-', "+").replace('_', "/")).unwrap()
    }
    pub fn read(path: &std::path::Path) -> Fixture {
        let t = std::fs::read_to_string(path).unwrap();
        Fixture {
            private_key: b64url(&field(&t, "privateKey")),
            auth: b64url(&field(&t, "auth")),
            enc: field(&t, "enc"),
            plaintext: field(&t, "plaintext"),
        }
    }
}
