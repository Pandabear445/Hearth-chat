//! Milestone M0: proves the app can call the Rust core on every platform.

use cindrly_crypto::kdf;

/// Called once when the app starts the bridge.
#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// "cindrly-core 0.1.0", so the app can show which core it carries.
#[flutter_rust_bridge::frb(sync)]
pub fn core_version() -> String {
    format!("cindrly-core {}", env!("CARGO_PKG_VERSION"))
}

/// What deriving the account keys gave, for the hello screen and the tests.
pub struct DerivedKeys {
    /// authKey in hex, exactly what the web client sends to log in.
    pub auth_key_hex: String,
    /// How long Argon2id took on this device, in milliseconds.
    pub millis: u32,
}

/// Derives the account keys from a password and kdf salt (Argon2id, as e2ee.js deriveKeys()). It takes a moment, so
/// flutter_rust_bridge runs it on a worker thread and Dart gets a Future. The wrapKey stays in Rust and is wiped.
pub fn derive_account_keys(password: String, salt_b64: String) -> Result<DerivedKeys, String> {
    // The password as it came over the bridge is wiped when this returns, not only the NFKC copy kdf makes.
    let password = zeroize::Zeroizing::new(password);
    let start = std::time::Instant::now();
    let mut keys = kdf::derive_argon2id(&password, &salt_b64).map_err(|e| e.to_string())?;
    Ok(DerivedKeys {
        // Moved, not copied: the only other copy is the one Dart receives.
        auth_key_hex: std::mem::take(&mut *keys.auth_key_hex),
        millis: start.elapsed().as_millis().min(u32::MAX as u128) as u32,
    })
}
