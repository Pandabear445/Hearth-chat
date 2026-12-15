//! unb64 (e2ee.js unb64, which is atob) on any text: never panics; whatever it accepts is the bytes whose standard
//! encoding it reads back the same; once white space, missing padding and the bits atob drops are taken away, the
//! text is that standard encoding; and standard base64 always reads.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|text: &str| {
    if let Ok(bytes) = cindrly_crypto::unb64(text) {
        let canonical = cindrly_crypto::b64(&bytes);
        assert_eq!(cindrly_crypto::unb64(&canonical).unwrap(), bytes);
        // The same characters up to the last one, which may differ only in bits atob drops.
        let squeezed: String = text.chars().filter(|c| !matches!(c, '\t' | '\n' | '\x0c' | '\r' | ' ')).collect();
        let (a, b) = (squeezed.trim_end_matches('='), canonical.trim_end_matches('='));
        assert_eq!(a.len(), b.len(), "{text:?}");
        if !a.is_empty() {
            assert_eq!(a[..a.len() - 1], b[..b.len() - 1], "{text:?}");
        }
    }
    let bytes = text.as_bytes();
    assert_eq!(cindrly_crypto::unb64(&cindrly_crypto::b64(bytes)).unwrap(), bytes);
});
