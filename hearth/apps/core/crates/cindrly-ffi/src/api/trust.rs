//! Trust for display (M4 spec §8.3): the types KeyStore's display queries return. Owned by package TRUST.

/// How the app stands with a person's keys, as cindrly-keys decides it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UserTrust {
    /// Pinned and verified (safety number accepted), or pinned with no warning.
    Ok,
    /// Pinned on first sight, never compared.
    Unverified,
    /// Their identity key changed since it was pinned: warn, block sending in a DM until accepted.
    KeyChanged,
    /// Their keys came from a password reset without the recovery key: "Not verified".
    AwaitingVerify,
}
