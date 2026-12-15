//! Your own keys (secure.js "your own keys" and "your post-quantum key"): proving that the keys the server lists for
//! you are the ones your password unlocked, the identity keys this device proved per account, and what to do about
//! your post-quantum key (ensurePqKey's decision tree). The network steps (uploading a signing key, publishing a
//! post-quantum key, re-locking the envelope) are the app's; this decides.

use crate::records::{str_of, Json};
use cindrly_crypto::group::{canonical_key, PqKeyPair};
use cindrly_crypto::identity::owns_public_key;
use cindrly_crypto::sign::{signs_for, unwrap_signing_key, verify_pq_key};
use p256::ecdsa::SigningKey;
use p256::SecretKey;
use serde::{Deserialize, Serialize};

/// How many identity keys the account map keeps (secure.js rememberAccount: the 50 most recent).
pub const MAX_ACCOUNTS: usize = 50;

/// C-4, secure.js hearth.accounts: which account each identity key this device proved is, kept through sign-outs,
/// in the order they were last proved (oldest first). Device-wide, not per account.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DeviceAccounts {
    /// (identity key, account id), oldest first.
    pub list: Vec<(String, String)>,
}

impl DeviceAccounts {
    pub fn known_as(&self, e: &str) -> Option<&str> {
        self.list.iter().find(|(k, _)| k == e).map(|(_, id)| id.as_str())
    }
    /// secure.js rememberAccount(): (re)records `e` as `id`, newest last, keeping the 50 most recent.
    pub fn remember(&mut self, e: &str, id: &str) {
        if self.known_as(e) == Some(id) {
            return;
        }
        self.list.retain(|(k, _)| k != e);
        self.list.push((e.to_owned(), id.to_owned()));
        let extra = self.list.len().saturating_sub(MAX_ACCOUNTS);
        self.list.drain(..extra);
    }
}

/// Why a start-up's record of you is refused (both are secure.js code `own_key_mismatch`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum OwnKeyError {
    /// The keys the server lists for you aren't the ones your password unlocks (ownKeysMismatch).
    Mismatch,
    /// The server answered as another account than the one signed in, or named your keys by another id (otherAccount).
    OtherAccount,
}

/// What proving a start-up's record of you gave.
pub enum ProveOutcome {
    /// Your identity and signing keys, proven: take them.
    Proven { e: String, s: String, sign_key: SigningKey },
    /// C-9: the account has no signing key yet (or no locked copy of it): make one (cindrly_crypto::sign::
    /// create_signing_key), upload it with proof (POST /me/sign-key), then call [`adopt_new_signing_key`].
    NeedsSigningKey { e: String },
}

/// C-5..C-8, C-10, secure.js proveOwnKeys() up to the signing key: the record is for the account this session started
/// as (`account`), its identity key is canonical, yours, and not one this device proved for another id; the signing
/// key comes from its locked copy and must sign for its public key.
pub fn prove_own_keys(
    me: &Json,
    enc_sign_private_key: Option<&str>,
    account: Option<&str>,
    identity: &SecretKey,
    accounts: &DeviceAccounts,
) -> Result<ProveOutcome, OwnKeyError> {
    let id = str_of(me, "id").ok_or(OwnKeyError::OtherAccount)?;
    if account.is_some_and(|a| !a.is_empty() && a != id) {
        return Err(OwnKeyError::OtherAccount);
    }
    let e = me.get("publicKey").and_then(|v| v.as_str()).unwrap_or_default();
    if !canonical_key(e) || !owns_public_key(identity, e) {
        return Err(OwnKeyError::Mismatch);
    }
    if accounts.known_as(e).is_some_and(|k| k != id) {
        return Err(OwnKeyError::OtherAccount);
    }
    let (Some(s), Some(enc)) = (str_of(me, "signPublicKey"), enc_sign_private_key.filter(|x| !x.is_empty())) else {
        return Ok(ProveOutcome::NeedsSigningKey { e: e.to_owned() });
    };
    if !canonical_key(s) {
        return Err(OwnKeyError::Mismatch);
    }
    let sign_key = unwrap_signing_key(identity, e, enc).map_err(|_| OwnKeyError::Mismatch)?;
    if !signs_for(s, &sign_key, id) {
        return Err(OwnKeyError::Mismatch);
    }
    Ok(ProveOutcome::Proven { e: e.to_owned(), s: s.to_owned(), sign_key })
}

/// C-9/C-10: a signing key this device just made and uploaded for `id`: taken only if it signs for its public key.
pub fn adopt_new_signing_key(id: &str, e: &str, s: &str, sign_key: SigningKey) -> Result<ProveOutcome, OwnKeyError> {
    if !signs_for(s, &sign_key, id) {
        return Err(OwnKeyError::Mismatch);
    }
    Ok(ProveOutcome::Proven { e: e.to_owned(), s: s.to_owned(), sign_key })
}

/// D-1/D-9, secure.js listedPqIsMine(): the post-quantum key listed for you counts only if your proven signing key
/// signed it for your id and proven identity key.
pub fn listed_pq_is_mine(proven: Option<(&str, &str)>, my_id: &str, pq: Option<&str>, sig: Option<&str>) -> bool {
    let (Some((e, s)), Some(pq)) = (proven, pq.filter(|p| !p.is_empty())) else { return false };
    verify_pq_key(&[s], my_id, e, pq, sig.unwrap_or_default()).is_some()
}

/// Why this device needs the password once (secure.js pqNeed).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PqNeed {
    /// It doesn't hold the seed of the key the account has.
    Seed,
    /// It holds a seed that was never published.
    Publish,
    /// The account has no post-quantum key yet.
    Upgrade,
}

/// Where a seed comes from.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SeedSource {
    /// The password envelope just opened (sign-in, password change, this device's unlock).
    Envelope,
    /// The seed this device holds.
    Device,
    /// The seed stored on this device by another session (secure.js loadPqSeed: another tab).
    Stored,
}

/// D-7, what secure.js ensurePqKey() does next.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PqPlan {
    /// Your own keys aren't proven (or there's no signing key yet): nothing.
    Nothing,
    /// Take this seed as the account's (its public key is the one listed, signed by you). `fresh`: the one-time
    /// upgrade just made it (onPqUpgraded).
    Adopt { from: SeedSource },
    /// The envelope lost the seed this device has: lock the device's seed into it again (replace), publish the
    /// listed key with it, then adopt the device's seed.
    RepublishDevice,
    /// Nothing listed: hold this seed (read-only meanwhile), publish its public key (with the envelope re-locked
    /// around it when `into_envelope`), then adopt it.
    PublishSeed { from: SeedSource, into_envelope: bool },
    /// The one-time upgrade: a new seed locked in the envelope, its public key published (`replace` when a key is
    /// listed that nobody holds), then adopted (fresh).
    Upgrade { replace: bool },
    /// Ask for the password (`why`). `pin_listed`: remember first that the account has the listed key;
    /// `drop_seed`: forget the seed held here (it isn't the listed key's).
    NeedPassword { why: PqNeed, pin_listed: bool, drop_seed: bool },
}

/// What ensurePqKey looks at.
pub struct PqInputs<'a> {
    /// Your own keys are proven and a signing key is held (secure.js: S.signKey && ownKeysOk()).
    pub ready: bool,
    /// The post-quantum key listed for you, if you signed it (listedPqIsMine).
    pub listed_mine: Option<&'a str>,
    /// Whether the server lists any post-quantum key for you (signed by you or not).
    pub listed_any: bool,
    /// With the password: Some(the envelope's seed, if it has one).
    pub password: Option<Option<&'a [u8; 64]>>,
    pub device: Option<&'a [u8; 64]>,
    pub stored: Option<&'a [u8; 64]>,
    /// accountHasPq() (D-2), asked only where secure.js asks it.
    pub account_has_pq: bool,
}

fn fits(seed: Option<&[u8; 64]>, listed: Option<&str>) -> bool {
    match (seed, listed) {
        (Some(seed), Some(pub_)) => PqKeyPair::from_seed(seed).public_key().to_b64() == pub_,
        _ => false,
    }
}

/// D-7, secure.js ensurePqKey() lines 430-492, branch by branch.
pub fn ensure_pq_plan(i: &PqInputs) -> PqPlan {
    if !i.ready {
        return PqPlan::Nothing;
    }
    let listed = i.listed_mine;
    if let Some(env) = i.password {
        if listed.is_some() {
            if fits(env, listed) {
                return PqPlan::Adopt { from: SeedSource::Envelope };
            }
            if fits(i.device, listed) {
                return PqPlan::RepublishDevice;
            }
        } else if env.is_some() {
            return PqPlan::PublishSeed { from: SeedSource::Envelope, into_envelope: false };
        } else if i.device.is_some() {
            return PqPlan::PublishSeed { from: SeedSource::Device, into_envelope: true };
        }
        return PqPlan::Upgrade { replace: i.listed_any };
    }
    if listed.is_some() && fits(i.device, listed) {
        return PqPlan::Adopt { from: SeedSource::Device };
    }
    if listed.is_some() {
        if fits(i.stored, listed) {
            return PqPlan::Adopt { from: SeedSource::Stored };
        }
        return PqPlan::NeedPassword { why: PqNeed::Seed, pin_listed: true, drop_seed: true };
    }
    if i.device.is_some() {
        return PqPlan::NeedPassword { why: PqNeed::Publish, pin_listed: false, drop_seed: false };
    }
    if i.account_has_pq {
        return PqPlan::NeedPassword { why: PqNeed::Seed, pin_listed: false, drop_seed: false };
    }
    PqPlan::NeedPassword { why: PqNeed::Upgrade, pin_listed: false, drop_seed: false }
}

/// D-8, secure.js ensurePqKey's failure path (lines 493-513) other than `pq_exists`: with the password, the bar
/// stays and says why. Without it, nothing changes (None).
pub fn ensure_pq_failed(with_password: bool, listed_any: bool, device_seed: bool) -> Option<PqNeed> {
    if !with_password {
        return None;
    }
    Some(if listed_any {
        PqNeed::Seed
    } else if device_seed {
        PqNeed::Publish
    } else {
        PqNeed::Upgrade
    })
}

/// D-8, `pq_exists` (another device published one meanwhile): take the key now listed only if you signed it
/// (`signed_by_you`), and its seed from the envelope that device saved when the password is here and it fits;
/// otherwise ask for the password for the seed.
pub fn pq_exists_plan(signed_by_you: bool, fresh_envelope_seed: Option<&[u8; 64]>, listed: &str) -> PqPlan {
    if !signed_by_you {
        return PqPlan::Nothing;
    }
    if fits(fresh_envelope_seed, Some(listed)) {
        return PqPlan::Adopt { from: SeedSource::Envelope };
    }
    PqPlan::NeedPassword { why: PqNeed::Seed, pin_listed: false, drop_seed: false }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn c4_fifty_most_recent() {
        let mut a = DeviceAccounts::default();
        for i in 0..60 {
            a.remember(&format!("k{i}"), &format!("u{i}"));
        }
        assert_eq!(a.list.len(), MAX_ACCOUNTS);
        assert_eq!(a.known_as("k9"), None);
        assert_eq!(a.known_as("k10"), Some("u10"));
        // Proving an old key again moves it to the newest.
        a.remember("k10", "u10b");
        a.remember("k61", "u61");
        assert_eq!(a.known_as("k10"), Some("u10b"));
        assert_eq!(a.known_as("k11"), None);
    }

    fn seed(b: u8) -> [u8; 64] {
        [b; 64]
    }

    #[test]
    fn d7_every_branch_of_ensure_pq_key() {
        let (a, b, c) = (seed(1), seed(2), seed(3));
        let pub_a = PqKeyPair::from_seed(&a).public_key().to_b64();
        let base = PqInputs {
            ready: true,
            listed_mine: None,
            listed_any: false,
            password: None,
            device: None,
            stored: None,
            account_has_pq: false,
        };
        use PqPlan::*;
        assert_eq!(ensure_pq_plan(&PqInputs { ready: false, ..base }), Nothing);
        // With the password, a key listed.
        let listed = PqInputs { listed_mine: Some(&pub_a), listed_any: true, ..base };
        assert_eq!(
            ensure_pq_plan(&PqInputs { password: Some(Some(&a)), ..listed }),
            Adopt { from: SeedSource::Envelope }
        );
        assert_eq!(
            ensure_pq_plan(&PqInputs { password: Some(Some(&b)), device: Some(&a), ..listed }),
            RepublishDevice,
            "the envelope lost the seed this device has"
        );
        assert_eq!(
            ensure_pq_plan(&PqInputs { password: Some(None), device: Some(&b), ..listed }),
            Upgrade { replace: true },
            "nobody holds the listed key's seed"
        );
        // With the password, nothing listed.
        assert_eq!(
            ensure_pq_plan(&PqInputs { password: Some(Some(&b)), device: Some(&c), ..base }),
            PublishSeed { from: SeedSource::Envelope, into_envelope: false }
        );
        assert_eq!(
            ensure_pq_plan(&PqInputs { password: Some(None), device: Some(&c), ..base }),
            PublishSeed { from: SeedSource::Device, into_envelope: true }
        );
        assert_eq!(ensure_pq_plan(&PqInputs { password: Some(None), ..base }), Upgrade { replace: false });
        assert_eq!(
            ensure_pq_plan(&PqInputs { password: Some(None), listed_any: true, ..base }),
            Upgrade { replace: true },
            "a listed key you didn't sign is replaced"
        );
        // Without the password.
        assert_eq!(ensure_pq_plan(&PqInputs { device: Some(&a), ..listed }), Adopt { from: SeedSource::Device });
        assert_eq!(
            ensure_pq_plan(&PqInputs { device: Some(&b), stored: Some(&a), ..listed }),
            Adopt { from: SeedSource::Stored }
        );
        assert_eq!(
            ensure_pq_plan(&PqInputs { device: Some(&b), ..listed }),
            NeedPassword { why: PqNeed::Seed, pin_listed: true, drop_seed: true }
        );
        assert_eq!(
            ensure_pq_plan(&PqInputs { device: Some(&b), ..base }),
            NeedPassword { why: PqNeed::Publish, pin_listed: false, drop_seed: false }
        );
        assert_eq!(
            ensure_pq_plan(&PqInputs { account_has_pq: true, ..base }),
            NeedPassword { why: PqNeed::Seed, pin_listed: false, drop_seed: false }
        );
        assert_eq!(ensure_pq_plan(&base), NeedPassword { why: PqNeed::Upgrade, pin_listed: false, drop_seed: false });
    }

    #[test]
    fn d8_failures() {
        assert_eq!(ensure_pq_failed(false, true, true), None);
        assert_eq!(ensure_pq_failed(true, true, true), Some(PqNeed::Seed));
        assert_eq!(ensure_pq_failed(true, false, true), Some(PqNeed::Publish));
        assert_eq!(ensure_pq_failed(true, false, false), Some(PqNeed::Upgrade));
        let a = seed(1);
        let pub_a = PqKeyPair::from_seed(&a).public_key().to_b64();
        assert_eq!(pq_exists_plan(false, Some(&a), &pub_a), PqPlan::Nothing);
        assert_eq!(pq_exists_plan(true, Some(&a), &pub_a), PqPlan::Adopt { from: SeedSource::Envelope });
        assert!(matches!(pq_exists_plan(true, None, &pub_a), PqPlan::NeedPassword { why: PqNeed::Seed, .. }));
    }
}
