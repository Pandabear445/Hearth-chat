//! Hostile input on stable Rust (cargo test): the same properties as the cargo-fuzz targets in core/fuzz, as
//! property tests, so every PR checks them even where no nightly compiler is around. Nothing may panic; everything
//! returns an error or a value.

use aes_gcm::{
    aead::{Aead, KeyInit},
    Aes256Gcm, Nonce,
};
use cindrly_crypto::{b64, keys, unb64};
use proptest::prelude::*;

fn seal(key: &[u8; 32], plain: &[u8]) -> String {
    let iv = [1u8; 12];
    let ct = Aes256Gcm::new_from_slice(key).unwrap().encrypt(Nonce::from_slice(&iv), plain).unwrap();
    format!("{}:{}", b64(&iv), b64(&ct))
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(512))]

    #[test]
    fn base64_any_text(text in ".{0,200}") {
        // Decoding is atob's (jscompat::atob): whitespace, missing padding and leftover bits are accepted, so the
        // text need not be canonical. What it decodes to must survive a canonical round trip.
        if let Ok(bytes) = unb64(&text) {
            let canonical = b64(&bytes);
            prop_assert_eq!(unb64(&canonical).unwrap(), bytes);
            prop_assert_eq!(b64(&unb64(&canonical).unwrap()), canonical);
        }
    }

    #[test]
    fn sealed_any_text(text in "[A-Za-z0-9+/=:]{0,120}|.{0,120}") {
        prop_assert!(keys::open_sealed(&[3u8; 32], &text).is_err());
    }

    /// Hostile plaintext inside a correctly sealed envelope: the parser must refuse it without panicking.
    #[test]
    fn envelope_any_plaintext(plain in prop::collection::vec(any::<u8>(), 0..300), head in 0usize..4) {
        let mut p = plain;
        // Steer some cases into each branch: legacy PKCS#8, 'HQ'1 with a length, and garbage.
        match head {
            0 if !p.is_empty() => p[0] = 0x30,
            1 if p.len() >= 5 => { p[0] = 0x48; p[1] = 0x51; p[2] = 0x01; }
            _ => {}
        }
        let key = [4u8; 32];
        let _ = keys::open_identity(&key, &seal(&key, &p));
    }

    /// 'HQ'1 envelopes whose length field lies, with a real PKCS#8 inside.
    #[test]
    fn envelope_lying_length(n in any::<u16>(), seed_len in 0usize..130) {
        use p256::pkcs8::EncodePrivateKey;
        let der = p256::SecretKey::from_slice(&[1u8; 32]).unwrap().to_pkcs8_der().unwrap();
        let pkcs8 = der.as_bytes();
        let mut p = vec![0x48, 0x51, 0x01];
        p.extend_from_slice(&n.to_be_bytes());
        p.extend_from_slice(pkcs8);
        p.extend(std::iter::repeat_n(9u8, seed_len));
        let key = [5u8; 32];
        let r = keys::open_identity(&key, &seal(&key, &p));
        prop_assert_eq!(r.is_ok(), n as usize == pkcs8.len() && seed_len == 64);
    }
}
