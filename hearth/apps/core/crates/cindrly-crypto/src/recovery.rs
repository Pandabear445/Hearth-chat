//! The recovery key, as e2ee.js and settings.js make and use it (map-crypto.md section 9).
//!
//! - A code is 20 random bytes in RFC 4648 base32 (`A-Z2-7`), 32 characters shown in groups of 4 joined by '-'.
//! - What people type is normalised: upper-cased (full Unicode, like JavaScript's toUpperCase), 0 -> O, 1 -> I, then
//!   everything but `A-Z2-7` dropped; it must leave exactly 32 characters.
//! - `recWrapKey = HKDF(ikm = "hearth-recovery|" + code, salt = the 16-byte recovery salt, info "hearth-recovery-v1")`.
//! - The recovery envelope is the password envelope's bytes (PQ seed included) sealed with recWrapKey, no AAD.

use crate::identity::{hkdf32, os_fill, rewrap_rng};
use crate::{b64, keys, unb64, Error};
use zeroize::Zeroizing;

const B32: &[u8; 32] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

/// e2ee.js newRecoveryCode(): "XXXX-XXXX-..." (8 groups of 4).
pub fn new_recovery_code() -> Zeroizing<String> {
    let mut bytes = Zeroizing::new([0u8; 20]);
    os_fill(bytes.as_mut());
    code_from_bytes(&bytes)
}

fn code_from_bytes(bytes: &[u8; 20]) -> Zeroizing<String> {
    let mut out = Zeroizing::new(String::with_capacity(39));
    let (mut bits, mut value) = (0u32, 0u32);
    for &b in bytes {
        value = (value << 8) | u32::from(b);
        bits += 8;
        while bits >= 5 {
            if !out.is_empty() && (out.len() + 1).is_multiple_of(5) {
                out.push('-');
            }
            out.push(B32[((value >> (bits - 5)) & 31) as usize] as char);
            bits -= 5;
        }
        value &= (1 << bits) - 1;
    }
    out
}

/// e2ee.js normRecovery(): what is left of a typed code once normalised (32 characters for a valid code).
pub fn normalize_recovery_code(code: &str) -> Zeroizing<String> {
    let upper = Zeroizing::new(code.to_uppercase());
    let out: String = upper
        .chars()
        .map(|c| match c {
            '0' => 'O',
            '1' => 'I',
            c => c,
        })
        .filter(|c| c.is_ascii_uppercase() || ('2'..='7').contains(c))
        .collect();
    Zeroizing::new(out)
}

/// e2ee.js recoveryWrapKey(code, salt). Refuses a code that does not normalise to 32 characters.
pub fn recovery_wrap_key(code: &str, salt_b64: &str) -> Result<Zeroizing<[u8; 32]>, Error> {
    let n = normalize_recovery_code(code);
    if n.len() != 32 {
        return Err(Error::Invalid("a recovery key has 32 letters and numbers"));
    }
    let salt = unb64(salt_b64)?;
    let ikm = Zeroizing::new(format!("hearth-recovery|{}", n.as_str()));
    Ok(hkdf32(ikm.as_bytes(), &salt, b"hearth-recovery-v1"))
}

/// A new recovery key for the account, as settings.js makes it: what goes to the server (`PUT /me/recovery`) and the
/// code, shown to the person once.
pub struct RecoverySetup {
    pub code: Zeroizing<String>,
    pub recovery_salt: String,
    pub enc_private_key_recovery: String,
    /// e2ee.js envelopeHash of the password envelope it was made from.
    pub from_envelope: String,
}

impl std::fmt::Debug for RecoverySetup {
    // Never print the code.
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("RecoverySetup").field("recovery_salt", &self.recovery_salt).finish_non_exhaustive()
    }
}

/// settings.js makeRecovery: a code, a salt (e2ee.js newKdfSalt) and the envelope sealed again with the code's key.
pub fn create_recovery(wrap_key: &[u8; 32], enc_private_key: &str) -> Result<RecoverySetup, Error> {
    create_recovery_rng(wrap_key, enc_private_key, &mut os_fill)
}

/// The same, drawing in settings.js's order: the code (20), the salt (16), the envelope's IV (12).
fn create_recovery_rng(
    wrap_key: &[u8; 32],
    enc_private_key: &str,
    rng: &mut dyn FnMut(&mut [u8]),
) -> Result<RecoverySetup, Error> {
    let mut bytes = Zeroizing::new([0u8; 20]);
    rng(bytes.as_mut());
    let code = code_from_bytes(&bytes);
    let mut salt = [0u8; 16];
    rng(&mut salt);
    let recovery_salt = b64(&salt);
    let rec_key = recovery_wrap_key(&code, &recovery_salt)?;
    let enc_private_key_recovery = rewrap_rng(wrap_key, &rec_key, enc_private_key, rng)?;
    Ok(RecoverySetup {
        code,
        recovery_salt,
        enc_private_key_recovery,
        from_envelope: crate::identity::envelope_hash(enc_private_key),
    })
}

/// Opens the recovery envelope with a typed code (app.js reset flow: recoveryWrapKey, then unwrapIdentity).
pub fn open_with_recovery(code: &str, salt_b64: &str, enc_private_key_recovery: &str) -> Result<keys::Identity, Error> {
    let key = recovery_wrap_key(code, salt_b64)?;
    crate::identity::open_identity(&key, enc_private_key_recovery)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::identity::tests::{key32, s, tape};
    use crate::tests::vectors;

    #[test]
    fn codes_like_e2ee_js() {
        let v = vectors("recovery.json");
        for c in v["codes"].as_array().unwrap() {
            let mut bytes = [0u8; 20];
            tape(&c["rand"])(&mut bytes);
            assert_eq!(code_from_bytes(&bytes).as_str(), s(c, "code"));
        }
        let fresh = new_recovery_code();
        assert_eq!(fresh.len(), 39);
        assert_eq!(normalize_recovery_code(&fresh).len(), 32);
    }

    #[test]
    fn every_spelling_gives_e2ee_js_s_key() {
        let v = vectors("recovery.json");
        for c in v["keys"].as_array().unwrap() {
            assert_eq!(normalize_recovery_code(s(c, "code")).as_str(), s(c, "normalized"), "{}", s(c, "name"));
            let rk = recovery_wrap_key(s(c, "code"), s(c, "salt")).unwrap();
            let sealed =
                rewrap_rng(&key32(s(c, "wrapKey")), &rk, s(c, "encPrivateKey"), &mut tape(&c["rand"])).unwrap();
            assert_eq!(sealed, s(c, "encPrivateKeyRecovery"), "{}", s(c, "name"));
            assert!(open_with_recovery(s(c, "code"), s(c, "salt"), s(c, "encPrivateKeyRecovery")).is_ok());
        }
    }

    #[test]
    fn setup_like_settings_js() {
        let v = vectors("recovery.json");
        let st = &v["setup"];
        // settings.js draws the code, then the salt, then the IV: the recorded tapes, in that order.
        let mut draws = vec![v["codes"][0]["rand"][0].clone(), v["salt"]["rand"][0].clone()];
        draws.push(v["keys"][0]["rand"][0].clone());
        let made =
            create_recovery_rng(&key32(s(st, "wrapKey")), s(st, "encPrivateKey"), &mut tape(&draws.into())).unwrap();
        assert_eq!(made.code.as_str(), s(st, "code"));
        assert_eq!(made.recovery_salt, s(st, "salt"));
        assert_eq!(made.enc_private_key_recovery, s(st, "encPrivateKeyRecovery"));
        assert_eq!(made.from_envelope, s(st, "fromEnvelope"));
        let fresh = create_recovery(&key32(s(st, "wrapKey")), s(st, "encPrivateKey")).unwrap();
        let id = open_with_recovery(&fresh.code, &fresh.recovery_salt, &fresh.enc_private_key_recovery).unwrap();
        assert!(id.pq_seed.is_some());
    }

    #[test]
    fn refuses_what_e2ee_js_refuses() {
        let v = vectors("recovery.json");
        for c in v["negative"].as_array().unwrap() {
            let r = match c["encPrivateKeyRecovery"].as_str() {
                Some(enc) => open_with_recovery(s(c, "code"), s(c, "salt"), enc).map(|_| ()),
                None => recovery_wrap_key(s(c, "code"), s(c, "salt")).map(|_| ()),
            };
            assert!(r.is_err(), "{}", s(c, "name"));
        }
    }
}
