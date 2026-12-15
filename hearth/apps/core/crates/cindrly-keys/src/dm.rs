//! The DM rules of secure.js that need no keys: which format a new DM is written in, the post-quantum downgrade
//! flag, and how a message dates a DM going post-quantum. (Moved here from cindrly-crypto's dm.rs in M2: they are
//! policy, not wire format.)

use serde::{Deserialize, Serialize};

/// secure.js PQ_SKEW: how far a d2 from the peer may be dated after the DM went post-quantum before it is flagged.
pub const PQ_SKEW_MS: i64 = 10 * 60 * 1000;

/// Which format a new DM is written in (secure.js encryptDm).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum DmWrite {
    D2,
    D3,
}

/// Why nothing may be written (secure.js encryptDm's errors, by their `code`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum DmWriteRefused {
    /// `need_password`: the account has a post-quantum key and this device doesn't hold its seed yet.
    NeedPassword,
    /// `untrusted`: the DM is post-quantum and the peer's checked post-quantum key isn't available; or their key
    /// changed and isn't accepted; or the server names someone else as the peer.
    Untrusted,
    /// `own_key_mismatch`: the keys the server lists for you aren't the ones this device proved.
    OwnKeyMismatch,
    /// The peer's account was deleted.
    Deleted,
    /// The conversation isn't known, or the peer has no identity key (`Missing key`).
    MissingKey,
    /// The peer's record couldn't be looked up.
    LookupFailed,
}

/// What this device can write for itself (secure.js myPqForWriting): its post-quantum key, none (a P-256-only
/// account), or a refusal.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MyPq {
    Key,
    None,
    Refused(DmWriteRefused),
}

/// L-5, secure.js encryptDm (lines 1136-1147), in its order: d2 while neither the peer has a checked post-quantum
/// key nor the DM ever went post-quantum on this device; d3 once both sides have one; and once a DM went post-quantum
/// (`dm_seen_pq`, e2ee.js dmPqSeen), never d2 again, whatever the server lists. `mine` is only asked for when the
/// first test passes (secure.js calls myPqForWriting only then).
pub fn dm_write_format(
    peer_pq: bool,
    mine: impl FnOnce() -> MyPq,
    dm_seen_pq: bool,
) -> Result<DmWrite, DmWriteRefused> {
    if !peer_pq && !dm_seen_pq {
        return Ok(DmWrite::D2);
    }
    let mine = match mine() {
        MyPq::Refused(r) => return Err(r),
        MyPq::Key => true,
        MyPq::None => false,
    };
    if !mine && !dm_seen_pq {
        return Ok(DmWrite::D2);
    }
    if !mine {
        return Err(DmWriteRefused::NeedPassword);
    }
    if !peer_pq {
        return Err(DmWriteRefused::Untrusted);
    }
    Ok(DmWrite::D3)
}

/// L-9, secure.js d2AfterPq(): a d2 from the peer dated (by its own authenticated `ts`) more than 10 minutes after
/// this DM went post-quantum (`first_pq_at`, e2ee.js dmFirstAt; 0 if never) is a downgrade and is flagged.
pub fn d2_after_pq(first_pq_at: i64, payload_ts: i64) -> bool {
    first_pq_at > 0 && payload_ts > 0 && payload_ts > first_pq_at.saturating_add(PQ_SKEW_MS)
}

/// The largest integer JavaScript holds exactly (Number.MAX_SAFE_INTEGER).
const MAX_SAFE: f64 = 9_007_199_254_740_991.0;

/// L-8, secure.js tsOf(): a payload's own time (`ts`, a safe positive integer), else 0.
pub fn ts_of(payload: &serde_json::Value) -> i64 {
    match payload.get("ts").and_then(serde_json::Value::as_f64) {
        Some(t) if t > 0.0 && t.fract() == 0.0 && t <= MAX_SAFE => t as i64,
        _ => 0,
    }
}

/// L-8, secure.js writtenAt(): when a d3 dates the DM going post-quantum: a new message's own time; an edit
/// (`v > 0`) dates nothing (0).
pub fn written_at(payload: &serde_json::Value) -> i64 {
    let v = payload.get("v").map_or(0.0, crate::records::js_number);
    if v > 0.0 {
        0
    } else {
        ts_of(payload)
    }
}

/// What this device saw of one DM going post-quantum (e2ee.js hearth.dmpq.<me>): `pq`, and `first`, the earliest
/// time a trusted d3 there says it was written (0: none).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DmPq {
    pub pq: bool,
    pub first: i64,
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn l5_downgrade_policy() {
        use DmWrite::*;
        use DmWriteRefused::*;
        let key = || MyPq::Key;
        let none = || MyPq::None;
        // secure.js encryptDm, branch by branch.
        assert_eq!(dm_write_format(false, || panic!("not asked"), false), Ok(D2));
        assert_eq!(dm_write_format(true, none, false), Ok(D2), "your account has no PQ key");
        assert_eq!(dm_write_format(true, key, false), Ok(D3));
        assert_eq!(dm_write_format(true, key, true), Ok(D3));
        assert_eq!(dm_write_format(false, key, true), Err(Untrusted), "their key went missing in a PQ DM");
        assert_eq!(dm_write_format(true, none, true), Err(NeedPassword));
        assert_eq!(dm_write_format(false, none, true), Err(NeedPassword));
        // myPqForWriting throws before anything else is decided.
        assert_eq!(dm_write_format(true, || MyPq::Refused(NeedPassword), false), Err(NeedPassword));
        assert_eq!(dm_write_format(true, || MyPq::Refused(OwnKeyMismatch), true), Err(OwnKeyMismatch));
    }

    #[test]
    fn l9_d2_after_pq() {
        let first = 1_765_700_000_000;
        assert!(!d2_after_pq(0, first));
        assert!(!d2_after_pq(first, 0));
        assert!(!d2_after_pq(first, first + PQ_SKEW_MS));
        assert!(d2_after_pq(first, first + PQ_SKEW_MS + 1));
        assert!(!d2_after_pq(i64::MAX, i64::MAX));
    }

    #[test]
    fn l8_message_times() {
        assert_eq!(ts_of(&json!({ "ts": 5 })), 5);
        assert_eq!(ts_of(&json!({ "ts": 5.5 })), 0);
        assert_eq!(ts_of(&json!({ "ts": -1 })), 0);
        assert_eq!(ts_of(&json!({ "ts": "5" })), 0);
        assert_eq!(ts_of(&json!({ "ts": 9_007_199_254_740_992.0_f64 })), 0, "not a safe integer");
        assert_eq!(written_at(&json!({ "ts": 7 })), 7);
        assert_eq!(written_at(&json!({ "ts": 7, "v": 2 })), 0, "an edit dates nothing");
        assert_eq!(written_at(&json!({ "ts": 7, "v": "1" })), 0, "Number('1') > 0");
    }
}
