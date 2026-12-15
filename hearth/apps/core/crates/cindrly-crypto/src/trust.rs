//! The trust rules the web client keeps on this device, as pure functions over explicit state (no storage, no
//! network, no clock: the caller passes `now` in ms and stores the state in its own database).
//!
//! - Pins, trust on first use (e2ee.js judgePin, checkPin, checkPins, acceptPin, pinnedKeys, pinnedUntil,
//!   retiredPins, listedPastKeys): the identity and signing keys this device saw as someone's, the keys they had
//!   before a change this device accepted, and when this device first saw a change.
//! - Post-quantum pins (e2ee.js listPq, notePqListed, pinPq, pinnedPq; secure.js pqKeyOf): once this device has seen a
//!   post-quantum key for someone, a server that stops listing it is refused rather than allowed to fall back to
//!   P-256 alone.
//! - Which keys vouch for what someone wrote (secure.js keysOf, signKeysFor): 'now', 'new', 'pinned', 'listed'.
//! - Group keys (secure.js applyState, rolledBack, currentKey): who may hand out which epoch's key, which signing keys
//!   may vouch for it, the key check, and refusing a server that goes back to an older epoch.
//!
//! The web client keeps pins in localStorage; a native app starts with none (the plan's "known gap": first use
//! pins again, safety numbers and key-change warnings as on a new browser).

use crate::group::{self, canonical_key, PqPublicKey, Unwrapped, WrapFormat, BAD_SIGNATURE, NO_PQ};
use crate::Error;
use std::collections::{BTreeMap, BTreeSet};

/// How far this device's clock may be off against the server's dates (e2ee.js PIN_SKEW), ms.
pub const PIN_SKEW: f64 = 10.0 * 60.0 * 1000.0;
/// How many replaced keys a pin keeps, and how many past keys a server listing is read for.
pub const MAX_OLD: usize = 10;

// ---------------------------------------------------------------- records

/// A key field as the server's record of someone gives it: left out entirely, or given (None: null, not a string).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub enum KeyField {
    #[default]
    Absent,
    Given(Option<String>),
}

impl KeyField {
    /// The field as written (JavaScript `user.publicKey`): None when absent, null or not a string.
    pub fn raw(&self) -> Option<&str> {
        match self {
            KeyField::Given(Some(s)) => Some(s),
            _ => None,
        }
    }
    /// e2ee.js keyIn(): the key when it is spelled the one way a key is, else None.
    pub fn key(&self) -> Option<&str> {
        self.raw().filter(|k| canonical_key(k))
    }
    fn present(&self) -> bool {
        matches!(self, KeyField::Given(_))
    }
}

/// A key the server lists as someone's before a password reset (user.pastKeys).
#[derive(Debug, Clone, PartialEq)]
pub struct PastKey {
    pub public_key: Option<String>,
    pub sign_public_key: Option<String>,
    /// JavaScript's Number(retiredAt) (NaN when not a number).
    pub retired_at: f64,
}

/// What the server says about someone (the fields the trust rules read).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct UserRecord {
    pub id: String,
    pub public_key: KeyField,
    pub sign_public_key: KeyField,
    pub deleted: bool,
    /// The post-quantum key's fingerprint the server lists (user.pq), when it is a string.
    pub pq: Option<String>,
    pub past_keys: Vec<PastKey>,
}

impl UserRecord {
    /// secure.js cleanKeys(): a key not spelled the one way a key is counts as none listed (null). Every record goes
    /// through this as it comes in, before any rule here looks at it.
    pub fn clean_keys(mut self) -> Self {
        for f in [&mut self.public_key, &mut self.sign_public_key] {
            if let KeyField::Given(Some(k)) = f
                && !k.is_empty()
                && !canonical_key(k)
            {
                *f = KeyField::Given(None);
            }
        }
        self
    }
    fn field(&self, which: Which) -> Option<&str> {
        match which {
            Which::E => self.public_key.raw(),
            Which::S => self.sign_public_key.raw(),
        }
    }
}

/// Identity keys (e: ECDH, to open DMs) or signing keys (s: to check signatures).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Which {
    E,
    S,
}

/// A key someone had before, as the pin keeps it.
#[derive(Debug, Clone, PartialEq)]
pub struct OldPin {
    pub e: String,
    pub s: Option<String>,
    /// When it stopped being theirs (ms).
    pub until: f64,
    /// `until` is by this device's clock (PIN_SKEW is allowed for it).
    pub clock: bool,
}

/// What this device pinned for someone.
#[derive(Debug, Clone, PartialEq)]
pub struct Pin {
    pub e: String,
    pub s: Option<String>,
    /// Compared by safety number (acceptPin).
    pub verified: bool,
    /// The post-quantum key fingerprint seen for them next to this identity key.
    pub q: Option<String>,
    /// Oldest first, at most MAX_OLD.
    pub old: Vec<OldPin>,
}

/// When this device first saw someone's keys listed as changed (kept for the identity key it pinned).
#[derive(Debug, Clone, PartialEq)]
pub struct Seen {
    pub e: String,
    pub t: f64,
}

/// All pins of one account on this device (e2ee.js hearth.pins.<me> and hearth.pinseen.<me>).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct PinStore {
    pub pins: BTreeMap<String, Pin>,
    pub seen: BTreeMap<String, Seen>,
}

/// e2ee.js validUntil(): a real moment, not in the future.
fn valid_until(t: f64, now: f64) -> bool {
    t.is_finite() && t > 0.0 && t <= now
}

struct Listed<'a> {
    e: &'a str,
    s: Option<&'a str>,
    until: f64,
}

/// e2ee.js listedOf().
fn listed_of(user: &UserRecord, now: f64) -> Vec<Listed<'_>> {
    user.past_keys
        .iter()
        .take(MAX_OLD)
        .filter_map(|k| {
            let e = k.public_key.as_deref().filter(|e| canonical_key(e))?;
            let s = k.sign_public_key.as_deref().filter(|s| canonical_key(s));
            Some(Listed { e, s, until: k.retired_at })
        })
        .filter(|k| valid_until(k.until, now))
        .collect()
}

/// A pair of keys someone had: (identity key, signing key).
pub type KeyPair = (String, Option<String>);

/// e2ee.js listedPastKeys(): server-listed past keys (with the date they were replaced) that could have made
/// something written at `at` (none for something undated). Use them only to open history, as "older key, not
/// verified".
pub fn listed_past_keys(user: &UserRecord, at: f64, now: f64) -> Vec<(KeyPair, f64)> {
    if at <= 0.0 || at.is_nan() {
        return vec![];
    }
    listed_of(user, now)
        .into_iter()
        .filter(|k| at <= k.until)
        .map(|k| ((k.e.to_owned(), k.s.map(str::to_owned)), k.until))
        .collect()
}

fn listed_retired_at(user: &UserRecord, e: &str, now: f64) -> f64 {
    listed_of(user, now).into_iter().find(|k| k.e == e).map_or(0.0, |k| k.until)
}

/// How someone's keys as the server tells them now compare with the pin (e2ee.js judgePin).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Verdict {
    /// First sight: pin these keys.
    Pin,
    /// Pinned before they had a signing key, and they have one now: add it.
    Fill,
    Ok,
    /// Not the keys this device holds as theirs.
    Changed,
}

pub fn judge_pin(p: Option<&Pin>, user: &UserRecord) -> Verdict {
    let e = user.public_key.key();
    let s = user.sign_public_key.key();
    let Some(p) = p else { return if e.is_some() { Verdict::Pin } else { Verdict::Ok } };
    let Some(e) = e else {
        if user.deleted && s.is_none() {
            return Verdict::Ok;
        }
        return if user.public_key.present() || user.sign_public_key.present() {
            Verdict::Changed
        } else {
            Verdict::Ok
        };
    };
    if p.e != e {
        return Verdict::Changed;
    }
    if let Some(ps) = &p.s {
        let changed = match s {
            Some(s) => s != ps,
            None => user.sign_public_key.present(),
        };
        return if changed { Verdict::Changed } else { Verdict::Ok };
    }
    if s.is_some() {
        return if p.verified { Verdict::Changed } else { Verdict::Fill };
    }
    Verdict::Ok
}

/// What pinned_keys gives: the keys pinned now, and the old ones still theirs at the time asked about (newest first).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct PinnedKeys {
    pub e: Option<String>,
    pub s: Option<String>,
    pub old: Vec<KeyPair>,
}

/// e2ee.js PQ_FP: `^[A-Za-z0-9+/=_-]{8,128}$`.
fn pq_fp_ok(fp: &str) -> bool {
    (8..=128).contains(&fp.len()) && fp.bytes().all(|b| b.is_ascii_alphanumeric() || b"+/=_-".contains(&b))
}

/// e2ee.js listPq(): notes a listed post-quantum fingerprint at first sight next to the pinned identity key.
fn list_pq(p: Option<&mut Pin>, user: &UserRecord) -> bool {
    let Some(p) = p else { return false };
    if Some(p.e.as_str()) != user.public_key.raw() || p.q.is_some() {
        return false;
    }
    match user.pq.as_deref().filter(|fp| pq_fp_ok(fp)) {
        Some(fp) => {
            p.q = Some(fp.to_owned());
            true
        }
        None => false,
    }
}

impl PinStore {
    fn note_change_seen(&mut self, id: &str, now: f64) {
        let Some(pin) = self.pins.get(id) else { return };
        if let Some(x) = self.seen.get(id)
            && x.e == pin.e
            && valid_until(x.t, now)
        {
            return;
        }
        let e = pin.e.clone();
        self.seen.insert(id.to_owned(), Seen { e, t: now });
    }

    fn seen_for(&self, id: &str, now: f64) -> f64 {
        match (self.pins.get(id), self.seen.get(id)) {
            (Some(p), Some(x)) if x.e == p.e && valid_until(x.t, now) => x.t,
            _ => 0.0,
        }
    }

    /// e2ee.js changeSeenAt(): when this device first saw this person's keys listed as changed (0: not seen).
    pub fn change_seen_at(&self, user: &UserRecord, now: f64) -> f64 {
        self.seen_for(&user.id, now)
    }

    /// e2ee.js checkPin(): pins new people (their current keys only), fills in a first signing key, and answers
    /// whether their keys changed. Returns true for 'changed'.
    pub fn check_pin(&mut self, my_id: &str, user: &UserRecord, now: f64) -> bool {
        if user.id == my_id {
            return false;
        }
        match judge_pin(self.pins.get(&user.id), user) {
            Verdict::Pin => {
                let pin = Pin {
                    e: user.public_key.key().expect("judged canonical").to_owned(),
                    s: user.sign_public_key.key().map(str::to_owned),
                    verified: false,
                    q: None,
                    old: vec![],
                };
                self.pins.insert(user.id.clone(), pin);
                false
            }
            Verdict::Fill => {
                if let Some(p) = self.pins.get_mut(&user.id) {
                    p.s = user.sign_public_key.key().map(str::to_owned);
                }
                false
            }
            Verdict::Changed => {
                self.note_change_seen(&user.id, now);
                true
            }
            Verdict::Ok => false,
        }
    }

    /// e2ee.js checkPins(): checkPin for a whole member list, plus noting listed post-quantum keys. Returns the ids
    /// whose keys changed.
    pub fn check_pins(&mut self, my_id: &str, users: &[UserRecord], now: f64) -> BTreeSet<String> {
        let mut changed = BTreeSet::new();
        for user in users.iter().filter(|u| u.id != my_id) {
            if self.check_pin(my_id, user, now) {
                changed.insert(user.id.clone());
                continue;
            }
            list_pq(self.pins.get_mut(&user.id), user);
        }
        changed
    }

    /// e2ee.js notePqListed().
    pub fn note_pq_listed(&mut self, my_id: &str, user: &UserRecord) {
        if user.id == my_id || user.pq.as_deref().is_none_or(str::is_empty) {
            return;
        }
        list_pq(self.pins.get_mut(&user.id), user);
    }

    /// e2ee.js pinPq(): after this device checked someone's post-quantum key (signature and fingerprint).
    pub fn pin_pq(&mut self, my_id: &str, user: &UserRecord, fp: &str) {
        if user.id == my_id || fp.is_empty() {
            return;
        }
        if let Some(p) = self.pins.get_mut(&user.id)
            && Some(p.e.as_str()) == user.public_key.raw()
            && p.q.as_deref() != Some(fp)
        {
            p.q = Some(fp.to_owned());
        }
    }

    /// e2ee.js pinnedPq(): whether this device holds a post-quantum pin for them (next to the identity key listed).
    pub fn pinned_pq(&self, user: &UserRecord) -> bool {
        self.pins.get(&user.id).is_some_and(|p| {
            p.q.as_deref().is_some_and(|q| !q.is_empty()) && Some(p.e.as_str()) == user.public_key.raw()
        })
    }

    /// e2ee.js pinnedUntil(): until when the key pinned for someone whose keys changed (not accepted yet) counts:
    /// when this device first saw the change (+ PIN_SKEW), or when the server says it happened if that's earlier.
    /// `local`: false for something undated (only the server's date says anything then).
    pub fn pinned_until(&self, user: &UserRecord, local: bool, now: f64) -> f64 {
        let Some(p) = self.pins.get(&user.id) else { return 0.0 };
        let seen = if local { self.seen_for(&user.id, now) } else { 0.0 };
        let local = if seen != 0.0 { seen + PIN_SKEW } else { 0.0 };
        let listed = listed_retired_at(user, &p.e, now);
        if local != 0.0 && listed != 0.0 {
            local.min(listed)
        } else if local != 0.0 {
            local
        } else {
            listed
        }
    }

    /// e2ee.js acceptPin(): trust someone's new keys (after comparing safety numbers). The keys pinned until now go
    /// on record for what was written before they were replaced. False (nothing changes) for a record with no
    /// identity key.
    pub fn accept_pin(&mut self, user: &UserRecord, now: f64) -> bool {
        let Some(e) = user.public_key.key() else { return false };
        let cur_s = user.sign_public_key.key().map(str::to_owned);
        let prev = self.pins.get(&user.id).cloned();
        let seen = self.seen_for(&user.id, now);
        let local = if seen != 0.0 { seen } else { now };
        let listed = prev.as_ref().map_or(0.0, |p| listed_retired_at(user, &p.e, now));
        let until = if listed != 0.0 && listed < local { listed } else { local };
        let by_clock = until == local;
        let mut old: Vec<OldPin> = vec![];
        // The replaced keys so far plus the one replaced now, each kept once: e2ee.js finds the first copy in the
        // whole list (before filtering), so a copy is dropped when an earlier one was, even one filtered out.
        if let Some(p) = &prev {
            let all: Vec<OldPin> = p
                .old
                .iter()
                .cloned()
                .chain([OldPin { e: p.e.clone(), s: p.s.clone(), until, clock: by_clock }])
                .collect();
            old = all
                .iter()
                .enumerate()
                .filter(|(i, k)| {
                    !k.e.is_empty()
                        && valid_until(k.until, now)
                        && !(k.e == e && k.s == cur_s)
                        && all.iter().position(|x| x.e == k.e && x.s == k.s) == Some(*i)
                })
                .map(|(_, k)| k.clone())
                .collect();
        }
        let q = prev.as_ref().filter(|p| p.e == e).and_then(|p| p.q.clone()).filter(|q| !q.is_empty());
        let keep = old.len().saturating_sub(MAX_OLD);
        self.pins
            .insert(user.id.clone(), Pin { e: e.to_owned(), s: cur_s, verified: true, q, old: old.split_off(keep) });
        true
    }

    /// e2ee.js retiredPins(): every key this device pinned for them and has since replaced, whatever the date.
    pub fn retired_pins(&self, user: &UserRecord) -> Vec<KeyPair> {
        self.pins.get(&user.id).map_or(vec![], |p| p.old.iter().map(|k| (k.e.clone(), k.s.clone())).collect())
    }

    /// e2ee.js pinnedKeys(): the keys pinned for someone, and the replaced ones still theirs at `at` (ms; 0 for
    /// undated: none), newest first.
    pub fn pinned_keys(&self, user: &UserRecord, at: f64, now: f64) -> PinnedKeys {
        let Some(p) = self.pins.get(&user.id) else { return PinnedKeys::default() };
        let old = if at > 0.0 {
            p.old
                .iter()
                .rev()
                .filter(|k| valid_until(k.until, now) && at <= k.until + if k.clock { PIN_SKEW } else { 0.0 })
                .map(|k| (k.e.clone(), k.s.clone()))
                .collect()
        } else {
            vec![]
        };
        PinnedKeys { e: Some(p.e.clone()).filter(|e| !e.is_empty()), s: p.s.clone(), old }
    }

    /// secure.js keyChanged().
    pub fn key_changed(&mut self, my_id: &str, user: &UserRecord, now: f64) -> bool {
        user.id != my_id && self.check_pin(my_id, user, now)
    }

    /// secure.js keysOf(): someone's keys to open (Which::E) or check (Which::S) what they wrote at `at` (ms; 0 if
    /// unknown), best first, each with how far it is trusted. `proven`: this account's own keys as proven on this
    /// device (identity, signing), used when `user` is this account.
    pub fn keys_of(
        &mut self,
        my_id: &str,
        user: &UserRecord,
        which: Which,
        at: f64,
        now: f64,
        proven: Option<(&str, &str)>,
    ) -> Vec<TrustedKey> {
        let mut out: Vec<TrustedKey> = vec![];
        let mut add = |key: Option<&str>, trust: Trust| {
            if let Some(key) = key.filter(|k| !k.is_empty())
                && !out.iter().any(|x| x.key == key)
            {
                out.push(TrustedKey { key: key.to_owned(), trust });
            }
        };
        if user.id == my_id {
            if let Some((e, s)) = proven {
                add(Some(if which == Which::E { e } else { s }), Trust::Now);
            }
            return out;
        }
        let changed = self.key_changed(my_id, user, now);
        let p = self.pinned_keys(user, at, now);
        let field = user.field(which);
        if !changed && p.e.is_some() && user.public_key.raw() == p.e.as_deref() {
            add(field, Trust::Now);
        }
        let pinned = if which == Which::E { p.e.clone() } else { p.s.clone() };
        if let Some(k) = pinned {
            if !changed {
                add(Some(&k), Trust::Now);
            } else {
                let gone = self.pinned_until(user, at > 0.0, now);
                if gone == 0.0 || (at > 0.0 && at <= gone) {
                    add(Some(&k), Trust::Pinned);
                }
            }
        }
        if changed && !self.retired_pins(user).iter().any(|k| pick(k, which) == field && field.is_some()) {
            add(field, Trust::New);
        }
        for k in &p.old {
            add(pick(k, which), Trust::Pinned);
        }
        for (k, _) in listed_past_keys(user, at, now) {
            add(pick(&k, which), Trust::Listed);
        }
        out
    }

    /// secure.js signKeysFor(): the signing keys that vouch for what someone signed: their current key (unless it
    /// changed and isn't verified yet) and, for the past (`past`), the keys this device trusted for them back then.
    pub fn sign_keys_for(&mut self, my_id: &str, user: &UserRecord, past: bool, at: f64, now: f64) -> Vec<String> {
        self.keys_of(my_id, user, Which::S, at, now, None)
            .into_iter()
            .filter(|k| k.trust == Trust::Now || (past && k.trust == Trust::Pinned))
            .map(|k| k.key)
            .collect()
    }
}

fn pick(k: &KeyPair, which: Which) -> Option<&str> {
    if which == Which::E {
        Some(k.0.as_str())
    } else {
        k.1.as_deref()
    }
}

/// How far a key is trusted (secure.js keysOf).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Trust {
    /// Their current key, or the one pinned for them (the same unless it changed).
    Now,
    /// Their current key when it changed and isn't verified yet.
    New,
    /// A key this device trusted for them before they changed keys, for what was written back then.
    Pinned,
    /// A key the server lists as theirs before a reset that this device never saw: nothing vouches for it.
    Listed,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrustedKey {
    pub key: String,
    pub trust: Trust,
}

// ---------------------------------------------------------------- post-quantum keys of others

/// Whether a group key or DM may be written to someone with P-256 alone, or needs their post-quantum key.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RecipientPq {
    /// No post-quantum key listed and none ever seen: P-256 alone (w1, d2).
    None,
    /// The server lists one with this fingerprint: fetch it and check it (check_pq_key) before writing.
    Fetch(String),
    /// The server stopped listing a key this device has seen for them: a downgrade, nothing is written to them.
    Refuse,
}

/// secure.js pqKeyOf(), the part that needs no network (for someone else; your own goes by myPqForWriting).
pub fn recipient_pq(store: &PinStore, user: &UserRecord) -> RecipientPq {
    match user.pq.as_deref().filter(|fp| !fp.is_empty()) {
        Some(fp) => RecipientPq::Fetch(fp.to_owned()),
        None if store.pinned_pq(user) => RecipientPq::Refuse,
        None => RecipientPq::None,
    }
}

/// The server's answer to GET /users/:id/pq-key.
#[derive(Debug, Clone, Default)]
pub struct PqKeyRecord {
    pub public_key: Option<String>,
    pub pq_public_key: Option<String>,
    pub pq_sig: Option<String>,
}

/// e2ee.js verifyPqKey(): which signing key (index) signed this post-quantum key for this account and identity key.
pub fn verify_pq_key(
    sign_pubs: &[&str],
    user_id: &str,
    public_key: &str,
    pq_public_key: &str,
    sig: &str,
) -> Option<usize> {
    if PqPublicKey::from_b64(pq_public_key).is_err() || public_key.is_empty() {
        return None;
    }
    group::verify_any(sign_pubs, &format!("hearth-pq-key-v1|{user_id}|{public_key}|{pq_public_key}"), sig)
}

/// secure.js pqKeyOf(), the check of what the server answered for a listed fingerprint `fp`: the record is for the
/// identity key listed now, its fingerprint is the one listed, and a signing key this device trusts for them now signed
/// it. Pins the fingerprint (pin_pq) and gives the key; None means refuse (nothing is written to them).
pub fn check_pq_key(
    store: &mut PinStore,
    my_id: &str,
    user: &UserRecord,
    fp: &str,
    r: &PqKeyRecord,
    now: f64,
) -> Option<PqPublicKey> {
    let signs = store.sign_keys_for(my_id, user, false, 0.0, now);
    let user_pub = user.public_key.raw()?;
    if r.public_key.as_deref() != Some(user_pub) || signs.is_empty() {
        return None;
    }
    let pq_b64 = r.pq_public_key.as_deref()?;
    let pq = PqPublicKey::from_b64(pq_b64).ok()?;
    if group::pq_fingerprint(&pq) != fp {
        return None;
    }
    let refs: Vec<&str> = signs.iter().map(String::as_str).collect();
    verify_pq_key(&refs, &user.id, user_pub, pq_b64, r.pq_sig.as_deref()?)?;
    store.pin_pq(my_id, user, fp);
    Some(pq)
}

// ---------------------------------------------------------------- group keys

/// What the server says about a server's keys (GET /servers/:id/keys), the parts the rules read.
#[derive(Debug, Clone, Default)]
pub struct KeyState {
    /// The epoch everyone writes with now (0: none yet).
    pub key_epoch: u64,
    pub needs_rotation: bool,
}

/// secure.js rolledBack(): the server says the current key is older than one this device already holds. Only a
/// server that was rolled back (or is up to something, e.g. bringing back a key a removed member has) does that:
/// nothing is written then.
pub fn rolled_back(state: &KeyState, held: &BTreeSet<u64>) -> bool {
    state.key_epoch != 0 && held.last().is_some_and(|max| state.key_epoch < *max)
}

/// secure.js currentKey(): the epoch to write with, if this device holds it and may use it. `read_only` are epochs
/// only a server-listed past key vouched for (never written with).
pub fn current_epoch(state: &KeyState, held: &BTreeSet<u64>, read_only: &BTreeSet<u64>) -> Option<u64> {
    if state.needs_rotation || state.key_epoch == 0 || rolled_back(state, held) || read_only.contains(&state.key_epoch)
    {
        return None;
    }
    held.contains(&state.key_epoch).then_some(state.key_epoch)
}

/// One key the server hands this device (an entry of state.keys).
#[derive(Debug, Clone)]
pub struct OfferedKey<'a> {
    pub epoch: u64,
    pub wrapped: &'a str,
    pub wrapper_id: &'a str,
    /// The keyCheck the server stores beside it.
    pub check: &'a str,
    /// Number(createdAt) || 0: when it was handed out.
    pub created_at: f64,
}

/// What this device knows around one offered key.
pub struct KeyContext<'a> {
    pub server_id: &'a str,
    pub my_id: &'a str,
    pub state: &'a KeyState,
    /// The server's member ids, or None when this device does not know the server (then membership isn't checked,
    /// as in secure.js).
    pub member_ids: Option<&'a [String]>,
    /// Whether the keys the server lists as this account's are proven to be its own (secure.js ownKeysOk).
    pub own_keys_ok: bool,
    /// This account's proven keys (identity, signing): its own copies are checked with these.
    pub proven: Option<(&'a str, &'a str)>,
    pub now: f64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum KeyRefusal {
    /// secure.js 'untrusted sharer': not from someone this device trusts for this key. Waits (e.g. for a safety
    /// number comparison); never reported as a bad key.
    UntrustedSharer,
    /// Locked to the ML-KEM seed this device does not have yet: looked at again once it arrives.
    NoPq,
    /// Opened, but not the key the server's check says (moved to another server or epoch).
    CheckMismatch,
    /// Could not be opened (damaged, or for keys this account no longer has).
    Failed(Error),
}

impl KeyRefusal {
    /// Whether secure.js asks for this key to be shared again (POST keys/bad): only for the current key, and not
    /// for an untrusted sharer or a missing seed.
    pub fn report_bad(&self, offered: &OfferedKey, state: &KeyState) -> bool {
        offered.epoch == state.key_epoch && !matches!(self, KeyRefusal::UntrustedSharer | KeyRefusal::NoPq)
    }
}

/// An accepted group key.
#[derive(Debug)]
pub struct AcceptedKey {
    pub key: Unwrapped,
    /// Only a key the server lists as the sharer's past key vouched for it: read history with it, never write.
    pub read_only: bool,
}

/// secure.js applyState(), for one offered key: who may hand it out, which of the sharer's signing keys may vouch for
/// it, then the unwrap (signature first) and the key check. `wrapper` is the sharer's record (for this account, its
/// own record); `unwrap` opens the wrapped key with the signing keys it is given (group::unwrap_group_key).
pub fn accept_group_key(
    store: &mut PinStore,
    cx: &KeyContext,
    k: &OfferedKey,
    wrapper: &UserRecord,
    unwrap: impl Fn(&[&str]) -> Result<Unwrapped, Error>,
) -> Result<AcceptedKey, KeyRefusal> {
    let st = cx.state;
    let current = k.epoch == st.key_epoch;
    // A key "newer" than the current one: nobody made it through the server's rotation.
    if k.epoch > st.key_epoch {
        return Err(KeyRefusal::UntrustedSharer);
    }
    let own = k.wrapper_id == cx.my_id;
    // The key everyone writes with must come from a member.
    if current
        && !st.needs_rotation
        && !own
        && let Some(members) = cx.member_ids
        && !members.iter().any(|m| m == k.wrapper_id)
    {
        return Err(KeyRefusal::UntrustedSharer);
    }
    if own && !cx.own_keys_ok {
        return Err(KeyRefusal::UntrustedSharer);
    }
    if wrapper.id != k.wrapper_id {
        return Err(KeyRefusal::UntrustedSharer); // a record for someone else (secure.js wrongAccount)
    }
    if !own {
        store.check_pin(cx.my_id, wrapper, cx.now); // trust(): pins on first sight, notes a change
    }
    let keys = store.keys_of(cx.my_id, wrapper, Which::S, k.created_at, cx.now, cx.proven);
    let trusted: Vec<&str> = keys
        .iter()
        .filter(|x| x.trust == Trust::Now || (!current && x.trust == Trust::Pinned))
        .map(|x| x.key.as_str())
        .collect();
    let listed: Vec<&str> = if current {
        vec![]
    } else {
        keys.iter().filter(|x| x.trust == Trust::Listed).map(|x| x.key.as_str()).collect()
    };
    if trusted.is_empty() && listed.is_empty() {
        return Err(KeyRefusal::UntrustedSharer);
    }
    let fail = |e: Error| if e == NO_PQ { KeyRefusal::NoPq } else { KeyRefusal::Failed(e) };
    let first = if trusted.is_empty() { Err(BAD_SIGNATURE) } else { unwrap(&trusted) };
    let (key, read_only) = match first {
        Ok(key) => (key, false),
        Err(e) if e == BAD_SIGNATURE => {
            if !listed.is_empty() {
                (unwrap(&listed).map_err(fail)?, true)
            } else if store.key_changed(cx.my_id, wrapper, cx.now) {
                // Signed by a new key of theirs this device hasn't verified: wait for that.
                return Err(KeyRefusal::UntrustedSharer);
            } else {
                return Err(KeyRefusal::Failed(e));
            }
        }
        Err(e) => return Err(fail(e)),
    };
    if !group::key_check_matches(&key.raw[..], cx.server_id, k.epoch, k.check) {
        return Err(KeyRefusal::CheckMismatch);
    }
    Ok(AcceptedKey { key, read_only })
}

/// Whether an accepted key should be wrapped again to this account and stored back (secure.js keepForMyself):
/// keys someone else handed over (so history doesn't depend on them keeping their keys), and this account's own w1
/// copies once it has a post-quantum key, except while the recovery key is older than the post-quantum key (a
/// reset with it would then lose a key that only the seed opens).
pub fn keep_for_myself(accepted: &AcceptedKey, own: bool, can_keep: bool, have_pq: bool, stale_recovery: bool) -> bool {
    let w1 = accepted.key.format == WrapFormat::W1;
    if !own && !accepted.read_only && can_keep && !(stale_recovery && w1 && have_pq) {
        return true;
    }
    own && have_pq && w1 && !stale_recovery
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::vectors;
    use serde_json::{json, Value};

    fn field(u: &Value, k: &str) -> KeyField {
        match u.get(k) {
            None => KeyField::Absent,
            Some(v) => KeyField::Given(v.as_str().map(str::to_owned)),
        }
    }

    /// JavaScript's Number(x).
    fn js_number(v: &Value) -> f64 {
        match v {
            Value::Number(n) => n.as_f64().unwrap(),
            Value::Null => 0.0,
            Value::String(s) if s.trim().is_empty() => 0.0,
            Value::String(s) => s.trim().parse().unwrap_or(f64::NAN),
            Value::Bool(b) => f64::from(u8::from(*b)),
            _ => f64::NAN,
        }
    }

    pub fn user(u: &Value) -> UserRecord {
        UserRecord {
            id: u["id"].as_str().unwrap().into(),
            public_key: field(u, "publicKey"),
            sign_public_key: field(u, "signPublicKey"),
            deleted: u["deleted"] == true,
            pq: u["pq"].as_str().map(str::to_owned),
            past_keys: u["pastKeys"]
                .as_array()
                .map(|a| {
                    a.iter()
                        .map(|k| PastKey {
                            public_key: k["publicKey"].as_str().map(str::to_owned),
                            sign_public_key: k["signPublicKey"].as_str().map(str::to_owned),
                            retired_at: k.get("retiredAt").map_or(f64::NAN, js_number),
                        })
                        .collect()
                })
                .unwrap_or_default(),
        }
    }

    fn num(f: f64) -> Value {
        if f.fract() == 0.0 && f.abs() < 9e15 {
            json!(f as i64)
        } else {
            json!(f)
        }
    }

    fn pair(k: &KeyPair) -> Value {
        json!({ "e": k.0, "s": k.1 })
    }

    fn snapshot(st: &PinStore) -> Value {
        let pins: serde_json::Map<String, Value> = st
            .pins
            .iter()
            .map(|(id, p)| {
                let mut o = json!({ "e": p.e, "s": p.s });
                if p.verified {
                    o["verified"] = json!(true);
                }
                if let Some(q) = &p.q {
                    o["q"] = json!(q);
                }
                if !p.old.is_empty() {
                    o["old"] = p
                        .old
                        .iter()
                        .map(|k| {
                            let mut x = json!({ "e": k.e, "s": k.s, "until": num(k.until) });
                            if k.clock {
                                x["clock"] = json!(1);
                            }
                            x
                        })
                        .collect();
                }
                (id.clone(), o)
            })
            .collect();
        let seen: serde_json::Map<String, Value> =
            st.seen.iter().map(|(id, x)| (id.clone(), json!({ "e": x.e, "t": num(x.t) }))).collect();
        json!({ "pins": pins, "seen": seen })
    }

    #[test]
    fn the_story_replays_as_e2ee_js_and_secure_js_tell_it() {
        let v = vectors("trust.json");
        let me = v["me"].as_str().unwrap();
        let mut st = PinStore::default();
        for step in v["steps"].as_array().unwrap() {
            let name = step["name"].as_str().unwrap();
            let now = step["now"].as_f64().unwrap();
            let u = step.get("user").map(user);
            let at = step.get("at").map_or(0.0, |a| a.as_f64().unwrap());
            let got = match step["op"].as_str().unwrap() {
                "checkPin" => json!(if st.check_pin(me, u.as_ref().unwrap(), now) { "changed" } else { "ok" }),
                "checkPins" => {
                    let users: Vec<UserRecord> = step["users"].as_array().unwrap().iter().map(user).collect();
                    json!(st.check_pins(me, &users, now))
                }
                "acceptPin" => json!(st.accept_pin(u.as_ref().unwrap(), now)),
                "signKeysFor" => json!(st.sign_keys_for(me, u.as_ref().unwrap(), step["past"] == true, at, now)),
                "changeSeenAt" => num(st.change_seen_at(u.as_ref().unwrap(), now)),
                "pinnedUntil" => num(st.pinned_until(u.as_ref().unwrap(), step["local"] == true, now)),
                "listedPastKeys" => json!(listed_past_keys(u.as_ref().unwrap(), at, now)
                    .iter()
                    .map(|(k, until)| json!({ "e": k.0, "s": k.1, "until": num(*until) }))
                    .collect::<Vec<_>>()),
                "pinnedKeys" => {
                    let p = st.pinned_keys(u.as_ref().unwrap(), at, now);
                    json!({ "e": p.e, "s": p.s, "old": p.old.iter().map(pair).collect::<Vec<_>>() })
                }
                "retiredPins" => json!(st.retired_pins(u.as_ref().unwrap()).iter().map(pair).collect::<Vec<_>>()),
                "pinnedPq" => json!(st.pinned_pq(u.as_ref().unwrap())),
                "pinPq" => {
                    st.pin_pq(me, u.as_ref().unwrap(), step["fp"].as_str().unwrap());
                    Value::Null
                }
                "notePqListed" => {
                    st.note_pq_listed(me, u.as_ref().unwrap());
                    Value::Null
                }
                "pqKeyOf" => {
                    let u = u.as_ref().unwrap();
                    match recipient_pq(&st, u) {
                        RecipientPq::None => Value::Null,
                        RecipientPq::Refuse => json!({ "error": "untrusted" }),
                        RecipientPq::Fetch(fp) => {
                            let r = &step["record"];
                            let rec = PqKeyRecord {
                                public_key: r["publicKey"].as_str().map(str::to_owned),
                                pq_public_key: r["pqPublicKey"].as_str().map(str::to_owned),
                                pq_sig: r["pqSig"].as_str().map(str::to_owned),
                            };
                            match check_pq_key(&mut st, me, u, &fp, &rec, now) {
                                Some(pq) => json!(pq.to_b64()),
                                None => json!({ "error": "untrusted" }),
                            }
                        }
                    }
                }
                op => panic!("unknown op {op}"),
            };
            assert_eq!(got, step["out"], "{name}: answer");
            let snap = snapshot(&st);
            assert_eq!(snap["pins"], step["pins"], "{name}: pins after");
            assert_eq!(snap["seen"], step["seen"], "{name}: change-seen times after");
        }
    }
}

/// secure.js applyState's rules for one offered key, with real w2 wraps made by e2ee.js (vectors/out/group.json).
/// secure.js needs a server and a signed-in account to run, so these cases follow its code (cited in each comment)
/// rather than being recorded from it; the pin and key-trust rules they sit on are recorded from the real JS above.
#[cfg(test)]
mod group_key_tests {
    use super::*;
    use crate::group::tests::{person, s, Person};
    use crate::tests::vectors;
    use serde_json::Value;

    struct Fixture {
        v: Value,
        bob: Person,
        alice: Person,
        carol: Person,
    }

    fn fixture() -> Fixture {
        let v = vectors("group.json");
        let (alice, bob, carol) =
            (person(&v["people"]["alice"]), person(&v["people"]["bob"]), person(&v["people"]["carol"]));
        Fixture { v, alice, bob, carol }
    }

    fn rec(id: &str, e: &str, s: &str) -> UserRecord {
        UserRecord {
            id: id.into(),
            public_key: KeyField::Given(Some(e.into())),
            sign_public_key: KeyField::Given(Some(s.into())),
            ..Default::default()
        }
    }

    const NOW: f64 = 1_900_000_000_000.0;

    /// Bob is offered the w2 alice wrapped for him (server s_1, epoch 3).
    #[allow(clippy::too_many_arguments)]
    fn offer<'a>(
        f: &'a Fixture,
        store: &mut PinStore,
        state: &KeyState,
        members: Option<&[String]>,
        wrapper: &UserRecord,
        created_at: f64,
        check: Option<&'a str>,
        pq: bool,
    ) -> Result<AcceptedKey, KeyRefusal> {
        let w = &f.v["wraps"][0];
        assert_eq!(s(w, "name"), "w2 alice to bob");
        let cx = KeyContext {
            server_id: "s_1",
            my_id: "bob",
            state,
            member_ids: members,
            own_keys_ok: true,
            proven: Some((&f.bob.public_key, &f.bob.sign_public_key)),
            now: NOW,
        };
        let k = OfferedKey {
            epoch: 3,
            wrapped: s(w, "wrapped"),
            wrapper_id: "alice",
            check: check.unwrap_or(s(w, "check")),
            created_at,
        };
        let mut me = f.bob.me();
        if !pq {
            me.pq = None;
        }
        accept_group_key(store, &cx, &k, wrapper, |pubs| {
            group::unwrap_group_key(k.wrapped, "s_1", k.epoch, &me, k.wrapper_id, pubs)
        })
    }

    fn members() -> Vec<String> {
        vec!["alice".into(), "bob".into()]
    }

    #[test]
    fn the_current_key_from_a_trusted_member() {
        let f = fixture();
        let alice = rec("alice", &f.alice.public_key, &f.alice.sign_public_key);
        let st = KeyState { key_epoch: 3, needs_rotation: false };
        let mut store = PinStore::default();
        let got = offer(&f, &mut store, &st, Some(&members()), &alice, 0.0, None, true).unwrap();
        assert!(!got.read_only);
        assert_eq!(got.key.format, WrapFormat::W2);
        assert_eq!(s(&f.v["wraps"][0], "raw"), crate::b64(&got.key.raw[..]));
        assert!(store.pins.contains_key("alice"), "the sharer is pinned on first sight (secure.js trust)");
        assert!(keep_for_myself(&got, false, true, true, false), "handed over by someone else: kept for myself");
        assert!(!keep_for_myself(&got, false, false, true, false), "not on a device that can't write for me");
    }

    #[test]
    fn a_newer_epoch_than_the_current_one_is_refused() {
        let f = fixture();
        let alice = rec("alice", &f.alice.public_key, &f.alice.sign_public_key);
        let st = KeyState { key_epoch: 2, needs_rotation: false };
        let r = offer(&f, &mut PinStore::default(), &st, Some(&members()), &alice, 0.0, None, true);
        assert_eq!(r.unwrap_err(), KeyRefusal::UntrustedSharer);
    }

    #[test]
    fn the_current_key_only_from_a_member_unless_a_rotation_is_due() {
        let f = fixture();
        let alice = rec("alice", &f.alice.public_key, &f.alice.sign_public_key);
        let st = KeyState { key_epoch: 3, needs_rotation: false };
        let others = vec!["bob".to_string(), "carol".to_string()];
        let r = offer(&f, &mut PinStore::default(), &st, Some(&others), &alice, 0.0, None, true);
        assert_eq!(r.unwrap_err(), KeyRefusal::UntrustedSharer);
        let due = KeyState { key_epoch: 3, needs_rotation: true };
        assert!(offer(&f, &mut PinStore::default(), &due, Some(&others), &alice, 0.0, None, true).is_ok());
        // A history key from a former member is fine.
        let later = KeyState { key_epoch: 4, needs_rotation: false };
        assert!(offer(&f, &mut PinStore::default(), &later, Some(&others), &alice, 0.0, None, true).is_ok());
    }

    #[test]
    fn a_changed_sharer_vouches_only_for_history_written_before_the_change() {
        let f = fixture();
        let alice = rec("alice", &f.alice.public_key, &f.alice.sign_public_key);
        // The server now lists other keys for alice (carol's, say): changed, not verified.
        let swapped = rec("alice", &f.carol.public_key, &f.carol.sign_public_key);
        let mut store = PinStore::default();
        store.check_pin("bob", &alice, NOW - 1000.0);
        let st = KeyState { key_epoch: 3, needs_rotation: false };
        let r = offer(&f, &mut store, &st, Some(&members()), &swapped, NOW - 500.0, None, true);
        assert_eq!(r.unwrap_err(), KeyRefusal::UntrustedSharer, "the current key: only from her current trusted key");
        let st = KeyState { key_epoch: 5, needs_rotation: false };
        let got = offer(&f, &mut store, &st, Some(&members()), &swapped, NOW - 500.0, None, true).unwrap();
        assert!(!got.read_only, "history: her pinned key, handed out before this device saw the change");
        let seen = store.change_seen_at(&swapped, NOW);
        let late = seen + PIN_SKEW + 1.0;
        let r = offer(&f, &mut store, &st, Some(&members()), &swapped, late, None, true);
        assert_eq!(r.unwrap_err(), KeyRefusal::UntrustedSharer, "handed out after the change: not her pinned key");
    }

    #[test]
    fn a_key_only_a_server_listed_past_key_vouches_for_is_read_only() {
        let f = fixture();
        // First sight: the server lists carol's keys as alice's now, and alice's real ones as her past keys.
        let mut swapped = rec("alice", &f.carol.public_key, &f.carol.sign_public_key);
        swapped.past_keys = vec![PastKey {
            public_key: Some(f.alice.public_key.clone()),
            sign_public_key: Some(f.alice.sign_public_key.clone()),
            retired_at: NOW - 100.0,
        }];
        let st = KeyState { key_epoch: 9, needs_rotation: false };
        let mut store = PinStore::default();
        let got = offer(&f, &mut store, &st, Some(&members()), &swapped, NOW - 200.0, None, true).unwrap();
        assert!(got.read_only, "read history with it, never write");
        assert!(!keep_for_myself(&got, false, true, true, false), "never kept as our own copy");
        let st = KeyState { key_epoch: 3, needs_rotation: false };
        let r = offer(&f, &mut PinStore::default(), &st, Some(&members()), &swapped, NOW - 200.0, None, true);
        let err = r.unwrap_err();
        assert_eq!(err, KeyRefusal::Failed(BAD_SIGNATURE), "listed keys never vouch for the current key");
        assert!(err.report_bad(&OfferedKey { epoch: 3, wrapped: "", wrapper_id: "", check: "", created_at: 0.0 }, &st));
    }

    #[test]
    fn the_key_check_and_the_seed() {
        let f = fixture();
        let alice = rec("alice", &f.alice.public_key, &f.alice.sign_public_key);
        let st = KeyState { key_epoch: 3, needs_rotation: false };
        let r = offer(
            &f,
            &mut PinStore::default(),
            &st,
            Some(&members()),
            &alice,
            0.0,
            Some("AAAAAAAAAAAAAAAAAAAAAAAA"),
            true,
        );
        assert_eq!(r.unwrap_err(), KeyRefusal::CheckMismatch);
        let r = offer(&f, &mut PinStore::default(), &st, Some(&members()), &alice, 0.0, None, false);
        let err = r.unwrap_err();
        assert_eq!(err, KeyRefusal::NoPq);
        let k = OfferedKey { epoch: 3, wrapped: "", wrapper_id: "", check: "", created_at: 0.0 };
        assert!(!err.report_bad(&k, &st), "waits for the seed instead");
        assert!(!KeyRefusal::UntrustedSharer.report_bad(&k, &st));
        assert!(KeyRefusal::CheckMismatch.report_bad(&k, &st));
    }

    #[test]
    fn a_record_for_someone_else_is_never_used() {
        let f = fixture();
        let st = KeyState { key_epoch: 3, needs_rotation: false };
        let carol = rec("carol", &f.alice.public_key, &f.alice.sign_public_key);
        let r = offer(&f, &mut PinStore::default(), &st, Some(&members()), &carol, 0.0, None, true);
        assert_eq!(r.unwrap_err(), KeyRefusal::UntrustedSharer);
    }

    #[test]
    fn own_copies_only_with_proven_keys() {
        let f = fixture();
        // A key bob wrapped for himself (w2 to self is carol's case in the vectors: carol to carol, epoch 0).
        let w = &f.v["wraps"][2];
        let st = KeyState { key_epoch: 1, needs_rotation: false };
        let mut cx = KeyContext {
            server_id: s(w, "serverId"),
            my_id: "carol",
            state: &st,
            member_ids: None,
            own_keys_ok: false,
            proven: Some((&f.carol.public_key, &f.carol.sign_public_key)),
            now: NOW,
        };
        let k = OfferedKey {
            epoch: 0,
            wrapped: s(w, "wrapped"),
            wrapper_id: "carol",
            check: s(w, "check"),
            created_at: 0.0,
        };
        let me = f.carol.me();
        let carol = rec("carol", "", "");
        let un = |pubs: &[&str]| group::unwrap_group_key(k.wrapped, cx_server(w), 0, &me, "carol", pubs);
        let r = accept_group_key(&mut PinStore::default(), &cx, &k, &carol, un);
        assert_eq!(r.unwrap_err(), KeyRefusal::UntrustedSharer, "own keys not proven");
        cx.own_keys_ok = true;
        let un = |pubs: &[&str]| group::unwrap_group_key(k.wrapped, cx_server(w), 0, &me, "carol", pubs);
        let got = accept_group_key(&mut PinStore::default(), &cx, &k, &carol, un).unwrap();
        assert!(!keep_for_myself(&got, true, true, true, false), "an own w2 copy stays as it is");
        cx.proven = None;
        let un = |pubs: &[&str]| group::unwrap_group_key(k.wrapped, cx_server(w), 0, &me, "carol", pubs);
        let r = accept_group_key(&mut PinStore::default(), &cx, &k, &carol, un);
        assert_eq!(r.unwrap_err(), KeyRefusal::UntrustedSharer, "no proven keys: nothing vouches");
    }

    fn cx_server(w: &Value) -> &str {
        s(w, "serverId")
    }

    #[test]
    fn rollback_and_the_key_to_write_with() {
        let held: BTreeSet<u64> = [1, 2, 5].into();
        let none = BTreeSet::new();
        let st = |e| KeyState { key_epoch: e, needs_rotation: false };
        assert!(rolled_back(&st(4), &held), "a lower epoch than one held");
        assert!(!rolled_back(&st(5), &held));
        assert!(!rolled_back(&st(6), &held));
        assert!(!rolled_back(&st(0), &held), "no key yet is not a rollback");
        assert!(!rolled_back(&st(1), &none));
        assert_eq!(current_epoch(&st(5), &held, &none), Some(5));
        assert_eq!(current_epoch(&st(4), &held, &none), None, "rolled back: nothing is written");
        assert_eq!(current_epoch(&st(6), &held, &none), None, "not held yet");
        assert_eq!(current_epoch(&st(5), &held, &[5].into()), None, "read-only key");
        assert_eq!(current_epoch(&KeyState { key_epoch: 5, needs_rotation: true }, &held, &none), None);
        assert_eq!(current_epoch(&st(0), &[0].into(), &none), None);
    }

    #[test]
    fn writing_to_someone_whose_pq_key_disappeared_is_refused() {
        let f = fixture();
        let mut store = PinStore::default();
        let mut alice = rec("alice", &f.alice.public_key, &f.alice.sign_public_key);
        alice.pq = Some(group::pq_fingerprint(f.alice.pq.public_key()));
        store.check_pins("bob", std::slice::from_ref(&alice), NOW);
        assert!(store.pinned_pq(&alice));
        alice.pq = None;
        assert_eq!(recipient_pq(&store, &alice), RecipientPq::Refuse, "w1 where w2 is required");
        let fresh = rec("dan", &f.carol.public_key, &f.carol.sign_public_key);
        assert_eq!(recipient_pq(&store, &fresh), RecipientPq::None);
    }
}
