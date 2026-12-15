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
    let ok = |d: &mut Device, who: &str, bot: bool, at: f64| d.km.legacy_allowed(who, bot, at, &mut d.dir);
    // E2EE not started: everything from before shows (never verified: the caller shows it as plain).
    assert!(ok(&mut d, "ub", false, NOW));
    d.km.set_e2ee_since(NOW - HOUR);
    assert!(ok(&mut d, "ub", false, NOW - 2.0 * HOUR), "dated before encryption began");
    assert!(!ok(&mut d, "ub", false, NOW), "dated after: hidden");
    assert!(!ok(&mut d, "ub", true, NOW), "a bot flag on someone who isn't a bot");
    assert!(ok(&mut d, NEWS_BOT_ID, true, NOW), "the news bot");
    assert!(ok(&mut d, "robo", true, NOW), "a bot account");
    assert!(!ok(&mut d, "robo", false, NOW), "a bot's message not marked as a bot's");
}

#[test]
fn k7_a_bot_post_from_an_author_not_loaded_looks_the_author_up_first() {
    // secure.js loadBotAuthor: a channel webhook's account (or a bot removed since) this device never loaded.
    let alice = P::new("ua");
    let mut d = Device::new(&alice);
    d.km.set_e2ee_since(NOW - HOUR);
    d.dir.users.insert("hook".into(), obj(json!({ "id": "hook", "username": "hook", "bot": true })));
    assert!(d.km.user("hook").is_none());
    assert!(d.km.legacy_allowed("hook", true, NOW, &mut d.dir), "loaded, and a bot: shown");
    assert!(d.km.user("hook").is_some_and(|u| u.get("bot") == Some(&json!(true))));
    // Not marked as a bot's post: never looked up, and hidden.
    d.dir.users.insert("hook2".into(), obj(json!({ "id": "hook2", "username": "hook2", "bot": true })));
    assert!(!d.km.legacy_allowed("hook2", false, NOW, &mut d.dir));
    assert!(d.km.user("hook2").is_none(), "no lookup for a post not marked as a bot's");
    // An author the server doesn't know (or answers for someone else): stays unknown, hidden.
    assert!(!d.km.legacy_allowed("ghost", true, NOW, &mut d.dir));
    d.dir.users.insert("liar".into(), obj(json!({ "id": "robo2", "bot": true })));
    assert!(!d.km.legacy_allowed("liar", true, NOW, &mut d.dir), "an answer for another account is refused");
}

#[test]
fn a5_a_push_about_you_never_sets_your_keys_and_keeps_the_marks_it_leaves_out() {
    // app.js setUser for S.me.id: OWN_KEYS dropped, the rest merged (secure.js:518 relies on it).
    let alice = P::with_pq("ua");
    let mut me = alice.me();
    for (k, v) in [("hasRecovery", true), ("recoveryStale", true), ("keysReset", true)] {
        me.insert(k.into(), json!(v));
    }
    let mut d = Device::with_record(&alice, me);
    let pq = alice.pq_pub().map(|k| k.to_b64());
    assert_eq!(d.km.my_pq_for_writing(), Ok(pq.clone()));
    // The server's publicUser shape: no pqPublicKey/pqSig/hasRecovery/recoveryStale, and a key the server chose.
    let other = P::new("ux");
    let push = alice.rec_with(json!({ "publicKey": other.public_key, "signPublicKey": other.sign_public_key,
                                      "username": "alice2" }));
    d.km.user_update(&push);
    assert_eq!(d.km.my_pq_for_writing(), Ok(pq.clone()), "the listed PQ key stays yours");
    assert!(d.km.own_keys_ok(), "the server's key for you is ignored");
    let me = d.km.me().clone();
    assert_eq!(me["publicKey"], json!(alice.public_key));
    assert_eq!(me["username"], json!("alice2"), "the rest is taken");
    for k in ["hasRecovery", "recoveryStale", "keysReset"] {
        assert_eq!(me[k], json!(true), "{k} stays until a push names it");
    }
    assert_eq!(d.user("ua")["publicKey"], json!(alice.public_key), "S.users keeps your proven keys");
    // A push that names a mark changes it.
    d.km.own_update(&alice.rec_with(json!({ "recoveryStale": false, "pqPublicKey": "AAAA", "pqSig": "AAAA" })));
    assert_eq!(d.km.me()["recoveryStale"], json!(false));
    assert_eq!(d.km.me()["pqPublicKey"], json!(pq.unwrap()), "a pushed PQ key is never taken");
    // A record for someone else is not yours.
    d.km.own_update(&other.rec());
    assert_eq!(d.km.me()["id"], json!("ua"));
}

#[test]
fn f1_a_key_epoch_that_is_no_epoch_is_never_no_key_yet() {
    let (alice, bob) = (P::new("ua"), P::new("ub"));
    let mut d = Device::new(&alice);
    d.serve(&[&alice, &bob]);
    d.servers(&[(SID, &[&alice, &bob])]);
    let keys: Vec<_> = (1..=5u64).map(|e| bob.key(&raw(), SID, e, &alice, NOW)).collect();
    d.apply(json!({ "serverId": SID, "keyEpoch": 5, "keys": keys }));
    assert_eq!(d.km.current_key(SID).map(|k| k.0), Some(5));
    // secure.js: -1 and 2.5 are below an epoch held: rollback (ready() says so), and nothing is rotated.
    for bad in [json!(-1), json!(2.5), json!("-1"), json!(4.000001)] {
        let out = d.apply(json!({ "serverId": SID, "keyEpoch": bad, "needsRotation": false, "keys": [] }));
        assert!(d.km.rolled_back(SID), "{bad}: a rollback");
        assert!(d.km.current_key(SID).is_none(), "{bad}");
        assert!(!d.km.ready_rotate_due(SID, NOW), "{bad}: no rotation");
        assert!(!out.iter().any(|a| matches!(a, Action::Job { .. })), "{bad}: no rotation planned");
        assert_eq!(d.km.ready_error(SID).code(), "rollback");
        assert_eq!(d.km.held_epochs(SID), vec![1, 2, 3, 4, 5], "{bad}: no key replaced");
    }
    // Text or a number too big: not below anything (as secure.js compares), but still no key and no rotation.
    for bad in [json!("abc"), json!(9_007_199_254_740_993u64), json!(1e300)] {
        let out = d.apply(json!({ "serverId": SID, "keyEpoch": bad, "needsRotation": true, "keys": [] }));
        assert!(d.km.current_key(SID).is_none(), "{bad}");
        assert!(!d.km.ready_rotate_due(SID, NOW), "{bad}: no rotation");
        assert!(!out.iter().any(|a| matches!(a, Action::Job { .. })), "{bad}");
    }
    // A key entry whose epoch is no epoch is dropped, never read as epoch 0.
    let st = st(json!({ "serverId": SID, "keyEpoch": 5, "keys": [
        { "epoch": -2, "wrapped": "w", "wrapperId": "ub", "check": "c" },
        { "epoch": "x", "wrapped": "w", "wrapperId": "ub", "check": "c" },
        { "epoch": 3, "wrapped": "w", "wrapperId": "ub", "check": "c" }] }));
    assert_eq!(st.keys.iter().map(|k| k.epoch).collect::<Vec<_>>(), vec![3]);
    // A missing or falsy keyEpoch is still "no key yet".
    assert_eq!(cindrly_keys::state::ServerKeyState::from_json(&json!({ "keyEpoch": 0 })).key_epoch_bad, None);
    assert_eq!(cindrly_keys::state::ServerKeyState::from_json(&json!({})).key_epoch_bad, None);
}

#[test]
fn f6_f9_f10_keys_are_checked_again_after_a_restart() {
    // secure.js keeps group keys in memory: after a reload every key is accepted again, so a sharer whose key change
    // wasn't accepted is an untrusted sharer, and nothing is written with what they handed over before.
    let (alice, bob) = (P::new("ua"), P::new("ub"));
    let mut d = Device::new(&alice);
    d.serve(&[&alice, &bob]);
    d.servers(&[(SID, &[&alice, &bob])]);
    let raw7 = raw();
    let state = json!({ "serverId": SID, "keyEpoch": 7, "keys": [bob.key(&raw7, SID, 7, &alice, NOW)] });
    d.apply(state.clone());
    assert_eq!(d.km.current_key(SID).map(|k| k.0), Some(7));
    assert!(!d.km.export_state().contains("servers"), "no group key is stored");
    // bob's keys change and the change isn't accepted; the app restarts; the server sends the same state.
    let bob2 = bob.reset();
    d.serve(&[&bob2]);
    let mut r = d.reload();
    r.update(&bob2.rec());
    assert!(r.km.held_epochs(SID).is_empty(), "nothing held before the server's state");
    r.apply(state);
    assert!(r.km.current_key(SID).is_none(), "the sharer's change isn't accepted: no key to write with");
    assert_eq!(r.km.ready_error(SID).code(), "no-key");
}

#[test]
fn i9_a_rotation_never_replaces_an_epoch_held() {
    let (alice, bob) = (P::new("ua"), P::new("ub"));
    let mut d = Device::new(&alice);
    d.serve(&[&alice, &bob]);
    d.servers(&[(SID, &[&alice, &bob])]);
    let raw3 = raw();
    let keys: Vec<_> = (1..=3u64).map(|e| bob.key(&if e == 3 { raw3 } else { raw() }, SID, e, &alice, NOW)).collect();
    d.apply(json!({ "serverId": SID, "keyEpoch": 3, "keys": keys }));
    // The server says epoch 2 needs rotating (a rollback): a rotation to 3 is planned; the server takes it.
    d.apply(json!({ "serverId": SID, "keyEpoch": 2, "needsRotation": true, "keys": [] }));
    let mut out = vec![];
    let plan = d.km.begin_rotate(SID, NOW, &mut d.dir, &mut out).unwrap().unwrap();
    assert_eq!(plan.epoch, 3);
    d.km.rotate_done(SID, None, NOW, &mut d.dir);
    d.km.job_done(SID, NOW, &mut d.dir);
    d.apply(json!({ "serverId": SID, "keyEpoch": 3, "keys": [] }));
    assert_eq!(d.km.current_key(SID).map(|(e, k)| (e, *k)), Some((3, raw3)), "the key held for 3 stays");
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
