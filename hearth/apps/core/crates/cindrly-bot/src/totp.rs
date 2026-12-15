//! RFC 6238 codes (SHA-1, 6 digits, 30-second steps), as an authenticator app shows them for the secret the server
//! hands out at POST /me/2fa/setup. Only the bot needs this: in the app a person types the code.

use hmac::{Hmac, Mac};

/// RFC 4648 base32 (spaces and lower case ignored, no padding needed).
pub fn base32_decode(s: &str) -> Vec<u8> {
    const A: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
    let (mut bits, mut value, mut out) = (0u32, 0u32, Vec::new());
    for c in s.to_ascii_uppercase().bytes() {
        let Some(i) = A.iter().position(|&x| x == c) else { continue };
        value = (value << 5) | i as u32;
        bits += 5;
        if bits >= 8 {
            out.push((value >> (bits - 8)) as u8);
            bits -= 8;
        }
    }
    out
}

/// The code for a 30-second step.
pub fn code_at_step(secret_b32: &str, step: u64) -> String {
    let mut mac = Hmac::<sha1::Sha1>::new_from_slice(&base32_decode(secret_b32)).expect("any key length");
    mac.update(&step.to_be_bytes());
    let h = mac.finalize().into_bytes();
    let o = (h[19] & 15) as usize;
    let n = u32::from_be_bytes([h[o], h[o + 1], h[o + 2], h[o + 3]]) & 0x7fff_ffff;
    format!("{:06}", n % 1_000_000)
}

pub fn step_now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() / 30).unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rfc6238_sha1_vectors() {
        // RFC 6238 appendix B: the secret "12345678901234567890" (base32 below), times 59 and 1111111109.
        let secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        assert_eq!(code_at_step(secret, 59 / 30), "287082");
        assert_eq!(code_at_step(secret, 1_111_111_109 / 30), "081804");
        assert_eq!(code_at_step("gezd gnbv gy3t qojq gezd gnbv gy3t qojq", 59 / 30), "287082");
    }
}
