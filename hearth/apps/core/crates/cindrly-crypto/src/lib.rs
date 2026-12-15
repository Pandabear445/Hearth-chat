//! Cindrly's end-to-end encryption, written to match hearth/public/js/e2ee.js byte for byte.
//!
//! M0 has the account keys (password -> authKey / wrapKey) and opening the identity envelope. Milestone M1 adds the
//! rest of the formats (docs/NATIVE-APPS-PLAN.md section 2). Every format is checked against vectors made by the real
//! e2ee.js (apps/vectors).

pub mod binding;
pub mod blobs;
pub mod captcha;
pub mod channel;
pub mod dm;
pub mod files;
pub mod group;
pub mod identity;
pub mod jscompat;
pub mod kdf;
pub mod keys;
pub mod mlkem;
pub mod push;
pub mod recovery;
pub mod safety;
pub mod sign;
pub mod trust;

use base64::{engine::general_purpose::STANDARD, Engine};

/// Why something could not be decrypted or parsed. The messages are for logs, never shown as-is to people.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Error {
    /// Not valid base64, or the wrong number of parts.
    Format(&'static str),
    /// AES-GCM refused the key, IV, tag or associated data.
    Auth,
    /// The data decrypted but what is inside is not what the format allows.
    Invalid(&'static str),
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Error::Format(what) => write!(f, "bad format: {what}"),
            Error::Auth => write!(f, "decryption failed"),
            Error::Invalid(what) => write!(f, "invalid: {what}"),
        }
    }
}

impl std::error::Error for Error {}

/// Standard base64 with padding, as e2ee.js b64() writes it.
pub fn b64(bytes: &[u8]) -> String {
    STANDARD.encode(bytes)
}

/// e2ee.js unb64(): `atob`, which is forgiving (white space, missing padding and bits left over in the last character
/// are all accepted; jscompat::atob). It must be: much of what is decoded (signatures, and for unsigned formats the
/// spelling of every part) is not authenticated as text, so a server could respell it and a stricter reader would
/// refuse what the web client opens. Where e2ee.js insists on one spelling it checks that itself (canonicalKey,
/// isB64; here group::canonical_key and is_b64_text).
pub fn unb64(s: &str) -> Result<Vec<u8>, Error> {
    jscompat::atob(s)
}

/// The text test of e2ee.js isB64(): `/^[A-Za-z0-9+/]+={0,2}$/` (no white space, padding only at the end).
pub(crate) fn is_b64_text(x: &str) -> bool {
    let body = x.trim_end_matches('=');
    x.len() - body.len() <= 2
        && !body.is_empty()
        && body.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'+' || c == b'/')
}

#[cfg(test)]
pub(crate) mod tests {
    /// A vector file made by apps/vectors/gen.mjs from the real e2ee.js (committed under apps/vectors/out).
    pub fn vectors(name: &str) -> serde_json::Value {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../vectors/out").join(name);
        let text = std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
        serde_json::from_str(&text).unwrap()
    }
}
