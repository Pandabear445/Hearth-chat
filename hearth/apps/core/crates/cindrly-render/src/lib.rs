//! cindrly-render (M4 spec §6): what of a sender's text and payload a reader sees. Owned by package MESSAGES.
//!
//! - markdown.rs: public/js/markdown.js render(), isJumbo, mentionsUser, linkedUrls, readableText; doc.rs: renderDoc.
//! - tree.rs: markdown.js's HTML read back into the tree a browser builds (what Dart draws; never HTML).
//! - link.rs: linkpreview.js (cleanLinks and friends) and the app's link filter.
//! - payload.rs: what a reader keeps of a payload (secure.js) and the payload a message carries (app.js, binding.js).
//! - web.rs: the HTML the web client writes, for the vector tests.
//!
//! RULES.md lists where the port differs from the JavaScript and why.
pub mod doc;
mod emoji;
pub mod js;
pub mod link;
pub mod markdown;
pub mod payload;
pub mod tree;
pub mod web;

/// What a ciphertext is, before trying to open it (M4 spec §2.4).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Ciphertext {
    /// A format this core reads: c2 (channels), d2 and d3 (DMs), v1 (the first DMs).
    Known(&'static str),
    /// Shaped like ciphertext (`<letters><digits>:` then base64 and colons) with a prefix this core does not read.
    Unknown(String),
    NotCiphertext,
}

pub const KNOWN_FORMATS: [&str; 4] = ["c2", "d2", "d3", "v1"];

pub fn classify_ciphertext(text: &str) -> Ciphertext {
    let Some((prefix, rest)) = text.split_once(':') else { return Ciphertext::NotCiphertext };
    if let Some(k) = KNOWN_FORMATS.iter().find(|k| **k == prefix) {
        return Ciphertext::Known(k);
    }
    let letters = prefix.bytes().take_while(u8::is_ascii_lowercase).count();
    let digits = prefix.len() - letters;
    let shaped = (1..=4).contains(&letters)
        && (1..=3).contains(&digits)
        && prefix[letters..].bytes().all(|b| b.is_ascii_digit())
        && !rest.is_empty()
        && rest.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'/' | b'=' | b':' | b'-' | b'_'));
    if shaped {
        Ciphertext::Unknown(format!("{prefix}:"))
    } else {
        Ciphertext::NotCiphertext
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classify() {
        assert_eq!(classify_ciphertext("c2:1:AA:BB:CC:DD"), Ciphertext::Known("c2"));
        assert_eq!(classify_ciphertext("d3:a:b"), Ciphertext::Known("d3"));
        assert_eq!(classify_ciphertext("c3:1:AAAA"), Ciphertext::Unknown("c3:".into()));
        assert_eq!(classify_ciphertext("hello: world"), Ciphertext::NotCiphertext);
        assert_eq!(classify_ciphertext(""), Ciphertext::NotCiphertext);
    }
}
