//! Password -> account keys, as e2ee.js deriveKeys() does it.
//!
//! - Argon2id (64 MiB, 3 passes, 1 lane, 32 bytes) over the NFKC-normalised password and the account's 16-byte salt
//!   gives a master secret. HKDF-SHA256 with a zero salt turns it into authKey ("hearth-auth-v2", sent to the server
//!   in hex to log in) and wrapKey ("hearth-wrap-v2", seals the identity envelope; it never leaves the device).
//! - Older accounts use PBKDF2-SHA256 (310,000 rounds) salted with the lower-case username. Those are upgraded to
//!   Argon2id at their next login, so this is only needed to log in once.

use crate::{unb64, Error};
use hkdf::Hkdf;
use sha2::Sha256;
use unicode_normalization::UnicodeNormalization;
use zeroize::{Zeroize, Zeroizing};

/// The Argon2id cost, the same numbers as e2ee.js ARGON2.
pub const ARGON2_MEMORY_KIB: u32 = 64 * 1024;
pub const ARGON2_ITERATIONS: u32 = 3;
pub const ARGON2_PARALLELISM: u32 = 1;
/// PBKDF2 rounds for accounts made before Argon2id.
pub const PBKDF2_ROUNDS: u32 = 310_000;

/// What a password gives. `auth_key_hex` goes to the server; `wrap_key` stays on the device. Both are wiped on drop:
/// the auth key is password-equivalent for logging in.
pub struct AccountKeys {
    pub auth_key_hex: Zeroizing<String>,
    pub wrap_key: Zeroizing<[u8; 32]>,
}

impl std::fmt::Debug for AccountKeys {
    // Never print either key, even in a debug log: the auth key logs in as this account.
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("AccountKeys").finish_non_exhaustive()
    }
}

fn hkdf_expand(master: &[u8], info: &[u8]) -> [u8; 32] {
    let mut out = [0u8; 32];
    Hkdf::<Sha256>::new(Some(&[0u8; 32]), master)
        .expand(info, &mut out)
        .expect("32 bytes is a valid HKDF-SHA256 length");
    out
}

/// Argon2id account keys. `salt_b64` is the account's kdf salt as the server stores it (base64 of 16 bytes).
pub fn derive_argon2id(password: &str, salt_b64: &str) -> Result<AccountKeys, Error> {
    let salt = unb64(salt_b64)?;
    // argon2 needs at least 8 bytes of salt; e2ee.js always makes 16.
    if salt.len() < 8 {
        return Err(Error::Format("kdf salt too short"));
    }
    let password = Zeroizing::new(password.nfkc().collect::<String>());
    let params = argon2::Params::new(ARGON2_MEMORY_KIB, ARGON2_ITERATIONS, ARGON2_PARALLELISM, Some(32))
        .expect("fixed Argon2 parameters are valid");
    let argon = argon2::Argon2::new(argon2::Algorithm::Argon2id, argon2::Version::V0x13, params);
    let mut master = Zeroizing::new([0u8; 32]);
    argon
        .hash_password_into(password.as_bytes(), &salt, master.as_mut())
        .map_err(|_| Error::Invalid("argon2 input"))?;
    let mut auth = hkdf_expand(master.as_ref(), b"hearth-auth-v2");
    let keys = AccountKeys {
        auth_key_hex: Zeroizing::new(hex::encode(auth)),
        wrap_key: Zeroizing::new(hkdf_expand(master.as_ref(), b"hearth-wrap-v2")),
    };
    auth.zeroize();
    Ok(keys)
}

/// PBKDF2 account keys for accounts made before Argon2id. Like e2ee.js, the password is used as typed (no NFKC) and
/// the username is lower-cased.
pub fn derive_pbkdf2(username: &str, password: &str) -> AccountKeys {
    let user = username.to_lowercase();
    let run = |label: &str| {
        let mut out = [0u8; 32];
        pbkdf2::pbkdf2_hmac::<Sha256>(
            password.as_bytes(),
            format!("{label}{user}").as_bytes(),
            PBKDF2_ROUNDS,
            &mut out,
        );
        out
    };
    let mut auth = run("hearth-auth:");
    let keys =
        AccountKeys { auth_key_hex: Zeroizing::new(hex::encode(auth)), wrap_key: Zeroizing::new(run("hearth-wrap:")) };
    auth.zeroize();
    keys
}

/// e2ee.js newKdfSalt(): a new account's (or an upgraded account's) Argon2id salt, base64 of 16 random bytes.
pub fn new_kdf_salt() -> String {
    use rand_core::RngCore;
    let mut salt = [0u8; 16];
    rand_core::OsRng.fill_bytes(&mut salt);
    crate::b64(&salt)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::vectors;

    #[test]
    fn argon2id_matches_e2ee_js() {
        let v = vectors("kdf.json");
        for case in v["argon2id"].as_array().unwrap() {
            let keys = derive_argon2id(case["password"].as_str().unwrap(), case["salt"].as_str().unwrap()).unwrap();
            assert_eq!(*keys.auth_key_hex, case["authKey"].as_str().unwrap(), "case {}", case["name"]);
        }
    }

    #[test]
    fn pbkdf2_matches_e2ee_js() {
        let v = vectors("kdf.json");
        for case in v["pbkdf2"].as_array().unwrap() {
            let keys = derive_pbkdf2(case["username"].as_str().unwrap(), case["password"].as_str().unwrap());
            assert_eq!(*keys.auth_key_hex, case["authKey"].as_str().unwrap(), "case {}", case["name"]);
        }
    }

    #[test]
    fn nfkc_makes_fullwidth_and_ascii_the_same() {
        let salt = "AAAAAAAAAAAAAAAAAAAAAA==";
        let a = derive_argon2id("ＢＡＴＴＥＲＹ", salt).unwrap();
        let b = derive_argon2id("BATTERY", salt).unwrap();
        assert_eq!(a.auth_key_hex, b.auth_key_hex);
    }

    #[test]
    fn debug_prints_neither_key() {
        let k = derive_argon2id("pw", "AAAAAAAAAAAAAAAAAAAAAA==").unwrap();
        let shown = format!("{k:?}");
        assert!(!shown.contains(k.auth_key_hex.as_str()) && !shown.contains(&hex::encode(*k.wrap_key)), "{shown}");
    }

    #[test]
    fn refuses_a_bad_salt() {
        assert_eq!(derive_argon2id("pw", "not base64!").unwrap_err(), Error::Format("base64"));
        assert_eq!(derive_argon2id("pw", "AAAA").unwrap_err(), Error::Format("kdf salt too short"));
    }
}
