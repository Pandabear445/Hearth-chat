//! Safety numbers and key fingerprints, as e2ee.js makes them and the web app shows them (map-crypto.md section 10).
//!
//! - Each person is `identityPub|signPub` (an empty signing key if there is none). The two strings are sorted in
//!   JavaScript's order (UTF-16 code units), then `SHA-512("hearth-safety-v2|" + x + "||" + y)` gives 12 groups of
//!   5 digits: 3 bytes each, big-endian, modulo 100000, zero-padded.
//! - The web app shows the 12 groups in a grid of 4 per row (3 per row on narrow screens): [`display_rows`].
//! - A key fingerprint is the first 40 hex digits of SHA-256(`identityPub|signPub`), in groups of 4 with spaces.

use sha2::{Digest, Sha256, Sha512};

/// One person's keys as the safety number covers them.
#[derive(Debug, Clone, Copy)]
pub struct PersonKeys<'a> {
    pub public_key: &'a str,
    /// None and Some("") are the same (e2ee.js `signPublicKey || ''`).
    pub sign_public_key: Option<&'a str>,
}

fn joined(k: &PersonKeys<'_>) -> String {
    format!("{}|{}", k.public_key, k.sign_public_key.unwrap_or(""))
}

/// e2ee.js safetyNumber(a, b): the 12 five-digit groups, the same for both people whichever way round.
pub fn safety_number(a: &PersonKeys<'_>, b: &PersonKeys<'_>) -> [String; 12] {
    let (ka, kb) = (joined(a), joined(b));
    // Array.prototype.sort() with no comparator: UTF-16 code unit order.
    let (x, y) = if ka.encode_utf16().cmp(kb.encode_utf16()).is_le() { (ka, kb) } else { (kb, ka) };
    let d = Sha512::digest(format!("hearth-safety-v2|{x}||{y}").as_bytes());
    std::array::from_fn(|i| {
        let n = (u32::from(d[i * 3]) << 16) | (u32::from(d[i * 3 + 1]) << 8) | u32::from(d[i * 3 + 2]);
        format!("{:05}", n % 100_000)
    })
}

/// The groups laid out as the web app's grid: `per_row` groups per line (4, or 3 on a narrow screen), separated by
/// spaces, lines by '\n'.
pub fn display_rows(groups: &[String; 12], per_row: usize) -> String {
    groups.chunks(per_row.max(1)).map(|row| row.join(" ")).collect::<Vec<_>>().join("\n")
}

/// e2ee.js keyFingerprint(user): "xxxx xxxx ..." (10 groups of 4 lowercase hex digits).
pub fn key_fingerprint(k: &PersonKeys<'_>) -> String {
    let h = hex::encode(Sha256::digest(joined(k).as_bytes()));
    h.as_bytes()[..40].chunks(4).map(|c| std::str::from_utf8(c).expect("hex is ASCII")).collect::<Vec<_>>().join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::vectors;
    use serde_json::Value;

    fn keys(v: &Value) -> PersonKeys<'_> {
        PersonKeys { public_key: v["publicKey"].as_str().unwrap(), sign_public_key: v["signPublicKey"].as_str() }
    }

    #[test]
    fn safety_numbers_match_e2ee_js() {
        let v = vectors("safety.json");
        for c in v["numbers"].as_array().unwrap() {
            let want: Vec<&str> = c["groups"].as_array().unwrap().iter().map(|g| g.as_str().unwrap()).collect();
            assert_eq!(safety_number(&keys(&c["a"]), &keys(&c["b"])).to_vec(), want, "{}", c["name"]);
            assert_eq!(safety_number(&keys(&c["b"]), &keys(&c["a"])).to_vec(), want, "{} (swapped)", c["name"]);
        }
    }

    #[test]
    fn fingerprints_match_e2ee_js() {
        let v = vectors("safety.json");
        for c in v["fingerprints"].as_array().unwrap() {
            assert_eq!(key_fingerprint(&keys(&c["user"])), c["fingerprint"].as_str().unwrap(), "{}", c["name"]);
        }
    }

    #[test]
    fn grid_like_the_web_app() {
        let g: [String; 12] = std::array::from_fn(|i| format!("{i:05}"));
        assert_eq!(display_rows(&g, 4).lines().count(), 3);
        assert_eq!(display_rows(&g, 3).lines().next().unwrap(), "00000 00001 00002");
        assert_eq!(display_rows(&g, 0).lines().count(), 12);
    }
}
