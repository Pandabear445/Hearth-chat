//! Tests written from the secure.js lines POLICY.md cites, for the rules neither the differential run nor a ported
//! test reaches (each test names its rule ids).

mod common;

use cindrly_crypto::group::wrap_format;
use cindrly_crypto::group::WrapFormat;
use cindrly_crypto::sign::sign_pq_key;
use cindrly_keys::dm::DmWriteRefused;
use cindrly_keys::manager::NEWS_BOT_ID;
use cindrly_keys::own::PqNeed;
use cindrly_keys::{Action, Dm};
use common::world::*;
use serde_json::json;

const SID: &str = "s1";

#[test]
fn k3_plaintext_only_from_the_news_bot_or_a_bot_or_from_before_e2ee() {
    let alice = P::new("ua");
    let mut d = Device::new(&alice);
    d.km.user_update(&obj(json!({ "id": "robo", "username": "robo", "bot": true })));
    // E2EE not started: everything from before shows (never verified: the caller shows it as plain).
    assert!(d.km.legacy_allowed("ub", false, NOW));
    d.km.set_e2ee_since(NOW - HOUR);
    assert!(d.km.legacy_allowed("ub", false, NOW - 2.0 * HOUR), "dated before encryption began");
    assert!(!d.km.legacy_allowed("ub", false, NOW), "dated after: hidden");
    assert!(!d.km.legacy_allowed("ub", true, NOW), "a bot flag on someone who isn't a bot");
    assert!(d.km.legacy_allowed(NEWS_BOT_ID, true, NOW), "the news bot");
    assert!(d.km.legacy_allowed("robo", true, NOW), "a bot account");
    assert!(!d.km.legacy_allowed("robo", false, NOW), "a bot's message not marked as a bot's");
}

#[test]
fn k4_n1_a_new_key_bumps_the_generation_and_sign_out_forgets_the_session() {
    let alice = P::new("ua");
    let mut d = Device::new(&alice);
    d.serve(&[&alice]);
    d.servers(&[(SID, &[&alice])]);
    let g0 = d.km.generation(SID);
    let raw1 = raw();
    d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [alice.key(&raw1, SID, 1, &alice, NOW)] }));
    assert!(d.km.generation(SID) > g0, "a decrypt that raced it is retried");
    assert_eq!(d.km.current_key(SID).map(|k| k.0), Some(1));
    d.km.state.dm_peers.insert("dm1".into(), "ub".into());
    d.km.reset_session();
    assert!(d.km.current_key(SID).is_none());
    assert!(d.km.held_epochs(SID).is_empty());
    assert!(d.km.own_keys().is_none(), "proofs forgotten");
    assert!(d.km.user("ua").is_none_or(|u| u.get("publicKey").is_none()));
    assert_eq!(
        d.km.state.dm_peers.get("dm1").map(String::as_str),
        Some("ub"),
        "the stored record of who a DM is with stays"
    );
}

#[test]
fn m3_a_ring_for_an_unknown_dm_only_for_exactly_that_room_and_caller() {
    let alice = P::new("ua");
    let mut d = Device::new(&alice);
    let dm = Dm { id: "dm9".into(), user_id: Some("ub".into()) };
    assert!(d.km.dm_for_call("dm:other", "ub", &dm).is_err(), "another conversation than the one ringing");
    assert!(d.km.dm_for_call("room-1", "ub", &dm).is_err(), "not a DM room");
    assert_eq!(
        d.km.dm_for_call("dm:dm9", "uc", &dm),
        Err(DmWriteRefused::Untrusted),
        "with someone else than the caller"
    );
    assert_eq!(d.km.dm_for_call("dm:dm9", "ub", &dm), Ok(()));
    assert_eq!(d.km.state.dm_peers.get("dm9").map(String::as_str), Some("ub"), "remembered as theirs");
    // Once remembered, the server can't relabel it.
    let relabelled = Dm { id: "dm9".into(), user_id: Some("uc".into()) };
    assert!(d.km.dm_for_call("dm:dm9", "uc", &relabelled).is_err());
}

#[test]
fn d1_d9_your_listed_post_quantum_key_counts_only_if_your_proven_signing_key_signed_it() {
    let alice = P::with_pq("ua");
    let mut d = Device::new(&alice);
    assert_eq!(d.km.my_pq_for_writing(), Ok(alice.pq_pub().map(|k| k.to_b64())));
    assert_eq!(d.km.state.own_pq_pin, alice.fp(), "O-5: your own key pinned when written with");
    // Signed by someone else (the server's key): not yours; with the seed here the account still has one: read-only.
    let x = P::new("ux");
    let pq = alice.pq_pub().unwrap().to_b64();
    let forged = sign_pq_key(&x.sign_key, "ua", &alice.public_key, &pq);
    d.km.set_me(alice.rec_with(json!({ "pqPublicKey": pq, "pqSig": forged })));
    assert_eq!(d.km.my_pq_for_writing(), Err(DmWriteRefused::NeedPassword));
    // A P-256-only account with nothing saying otherwise writes P-256.
    let bob = P::new("ub");
    let mut b = Device::new(&bob);
    assert_eq!(b.km.my_pq_for_writing(), Ok(None));
}

#[test]
fn d3_d5_d6_the_password_need_is_reported_once_per_reason_and_cleared_by_a_seed() {
    let alice = P::new("ua");
    let mut d = Device::new(&alice);
    let mut out = vec![];
    d.km.need_password(Some(PqNeed::Upgrade), &mut out);
    d.km.need_password(Some(PqNeed::Upgrade), &mut out);
    assert_eq!(out, vec![Action::NeedPassword { why: Some(PqNeed::Upgrade) }], "once per reason");
    out.clear();
    d.km.note_pq_evidence(&mut out);
    assert_eq!(out, vec![Action::NeedPassword { why: Some(PqNeed::Seed) }], "D-3: evidence turns upgrade into seed");
    assert_eq!(d.km.needed_password(), Some(PqNeed::Seed));
    let seed = P::with_pq("ua").pq.unwrap();
    let out = d.km.adopt_pq(seed, true);
    assert!(out.contains(&Action::NeedPassword { why: None }));
    assert!(out.contains(&Action::PqUpgraded), "fresh: the upgrade is reported");
    assert!(out.contains(&Action::DmKeysArrived), "a changed seed looks again at DMs");
    assert_eq!(d.km.needed_password(), None);
    assert!(d.km.state.own_pq_pin.is_some());
    // The same seed again changes nothing more.
    let again = d.km.adopt_pq(seed, false);
    assert!(!again.contains(&Action::DmKeysArrived));
}

#[test]
fn g4_g5_own_copies_go_in_batches_of_100_and_a_failure_is_tried_again() {
    let (alice, bob) = (P::new("ua"), P::new("ub"));
    let mut d = Device::new(&alice);
    d.serve(&[&alice, &bob]);
    d.servers(&[(SID, &[&alice, &bob])]);
    let keys: Vec<_> = (1..=101u64).map(|e| bob.key(&raw(), SID, e, &alice, NOW)).collect();
    let out = d.apply(json!({ "serverId": SID, "keyEpoch": 101, "keys": keys }));
    let batches: Vec<usize> = out
        .iter()
        .filter_map(|a| if let Action::KeepForMyself { wraps, .. } = a { Some(wraps.len()) } else { None })
        .collect();
    assert_eq!(batches, vec![100, 1]);
    for a in &out {
        if let Action::KeepForMyself { wraps, .. } = a {
            assert!(
                wraps.values().all(|w| wrap_format(w) == Some(WrapFormat::W1)),
                "a P-256-only account keeps w1 copies"
            );
        }
    }
    // Once per key per session: the next key state asks for nothing more…
    let st = json!({ "serverId": SID, "keyEpoch": 101, "keys": [] });
    let again = d.apply(st.clone());
    assert!(!again.iter().any(|a| matches!(a, Action::KeepForMyself { .. })));
    // …unless storing them failed (G-5): then the next key state keeps those again.
    d.km.keep_failed(SID, &[1, 2]);
    let retry = d.apply(st.clone());
    let kept: Vec<u64> = retry
        .iter()
        .filter_map(|a| {
            if let Action::KeepForMyself { wraps, .. } = a {
                Some(wraps.keys().copied().collect::<Vec<_>>())
            } else {
                None
            }
        })
        .flatten()
        .collect();
    assert_eq!(kept, vec![1, 2]);
    // Stored: never asked for again, even after a restart.
    d.km.keep_done(SID, &(1..=101).collect::<Vec<_>>());
    let mut r = d.reload();
    r.servers(&[(SID, &[&alice, &bob])]);
    assert!(!r.apply(st).iter().any(|a| matches!(a, Action::KeepForMyself { .. })));
}
