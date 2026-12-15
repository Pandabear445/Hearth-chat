//! Ported from hearth/test/crypto-hardening.test.js: the decisions its tests make on the app's side (secure.js), with
//! the server's answers given directly instead of a running server. Each test names the JS test it ports; the parts
//! that check the server itself (what it stores, refuses or rate-limits) stay with the JS suite.

mod common;

use cindrly_crypto::channel;
use cindrly_crypto::dm as cdm;
use cindrly_crypto::group;
use cindrly_keys::dm::DmWriteRefused;
use cindrly_keys::manager::{DmOpened, GroupOpened, ReadyError, WrapError};
use cindrly_keys::pins::Trust;
use cindrly_keys::records::{clean_keys, merge_user};
use cindrly_keys::{Action, Dm};
use common::world::*;
use serde_json::{json, Value};

const SID: &str = "s1";
const CH: &str = "t1";

struct World {
    alice: P,
    bob: P,
    carol: P,
    /// A key pair the "server" controls (identity and signing), without a password.
    x: P,
}

fn world() -> World {
    World { alice: P::new("ua"), bob: P::new("ub"), carol: P::new("uc"), x: P::new("ux") }
}

fn state(epoch: u64, keys: Vec<Value>) -> Value {
    json!({ "serverId": SID, "keyEpoch": epoch, "keys": keys })
}

fn keeps(actions: &[Action]) -> Vec<u64> {
    actions
        .iter()
        .filter_map(|a| {
            if let Action::KeepForMyself { wraps, .. } = a {
                Some(wraps.keys().copied().collect::<Vec<_>>())
            } else {
                None
            }
        })
        .flatten()
        .collect()
}

fn reports(actions: &[Action]) -> usize {
    actions.iter().filter(|a| matches!(a, Action::ReportBadKey { .. })).count()
}

#[test]
fn the_app_never_uses_a_current_key_handed_out_by_a_non_member_nor_goes_back_to_an_older_key() {
    let w = world();
    let mut a = Device::new(&w.alice);
    a.serve(&[&w.alice, &w.bob, &w.x]);
    a.servers(&[(SID, &[&w.alice, &w.bob])]);
    let raw1 = raw();
    let evil = raw();
    // Epoch 2 is the key of someone with write access to the database, wrapped and signed by a non-member.
    let out = a.apply(state(2, vec![w.alice.key(&raw1, SID, 1, &w.alice, NOW), w.x.key(&evil, SID, 2, &w.alice, NOW)]));
    assert!(!a.km.held_epochs(SID).contains(&2));
    assert!(a.km.current_key(SID).is_none(), "nothing to encrypt with rather than the planted key");
    assert_eq!(reports(&out), 0, "and it wasn't reported away either");
    // A real epoch 2 from Alice; the server then claims epoch 1 is current again.
    let raw2 = raw();
    let mut a2 = Device::new(&w.alice);
    a2.serve(&[&w.alice, &w.bob]);
    a2.servers(&[(SID, &[&w.alice, &w.bob])]);
    let keys = vec![w.alice.key(&raw1, SID, 1, &w.alice, NOW), w.alice.key(&raw2, SID, 2, &w.alice, NOW)];
    a2.apply(state(2, keys.clone()));
    assert_eq!(a2.km.current_key(SID).map(|k| k.0), Some(2));
    a2.apply(state(1, keys));
    assert!(a2.km.current_key(SID).is_none());
    assert!(a2.km.rolled_back(SID));
    assert_eq!(a2.km.ready_error(SID), ReadyError::Rollback);
}

#[test]
fn an_app_told_the_wrong_public_key_for_itself_never_wraps_its_keys_to_it() {
    let w = world();
    let other = P::new("uo");
    let raw1 = raw();
    let st = state(1, vec![w.alice.key(&raw1, SID, 1, &w.bob, NOW)]);
    // A server up to something says Bob's public key is one it controls.
    let mut b = Device::with_record(&w.bob, w.bob.rec_with(json!({ "publicKey": other.public_key })));
    b.serve(&[&w.alice, &w.bob]);
    b.servers(&[(SID, &[&w.alice, &w.bob])]);
    let out = b.apply(st.clone());
    assert_eq!(b.km.held_epochs(SID), vec![1]);
    assert!(keeps(&out).is_empty(), "no copy was wrapped to the wrong key");
    // With the right key, the copy is made.
    let mut b = Device::new(&w.bob);
    b.serve(&[&w.alice, &w.bob]);
    b.servers(&[(SID, &[&w.alice, &w.bob])]);
    let out = b.apply(st);
    assert_eq!(b.km.held_epochs(SID), vec![1]);
    assert_eq!(keeps(&out), vec![1]);
}

#[test]
fn keys_the_server_lists_as_someones_past_keys_never_vouch_for_anything_even_after_numbers_match() {
    let w = world();
    let vic = P::new("uv");
    let (k0, kf, kh) = (P::new("k0"), P::new("kf"), P::new("kh"));
    let hour_ago = NOW - HOUR;
    let past = json!([
        { "publicKey": k0.public_key, "signPublicKey": k0.sign_public_key, "retiredAt": 0 },
        { "publicKey": kf.public_key, "signPublicKey": kf.sign_public_key, "retiredAt": NOW + 365.0 * 24.0 * HOUR },
        { "publicKey": kh.public_key, "signPublicKey": kh.sign_public_key, "retiredAt": hour_ago },
    ]);
    let vic_rec = vic.rec_with(json!({ "pastKeys": past }));
    let mut a = Device::new(&w.alice);
    a.dir.users.insert(vic.id.clone(), vic_rec.clone());
    a.serve(&[&w.alice]);
    a.servers(&[(SID, &[&w.alice, &vic])]);
    a.update(&vic_rec);
    // Alice's new device meets Victor for the first time and compares safety numbers: they match.
    assert!(a.km.accept_keys(&a.user("uv"), a.now));
    assert_eq!(
        a.pin("uv"),
        Some((vic.public_key.clone(), Some(vic.sign_public_key.clone()), true)),
        "only his current keys are pinned"
    );
    assert!(a.km.state.pins.pins["uv"].old.is_empty());
    for at in [0.0, hour_ago - MIN, NOW] {
        let u = a.user("uv");
        let trusted = a.sign_keys_for(&u, true, at);
        assert!(
            ![&k0, &kf, &kh].iter().any(|k| trusted.contains(&k.sign_public_key)),
            "no listed key vouches for anything"
        );
    }
    // "Send me your recovery key" from Victor, locked with each of the server's keys.
    a.km.set_dms(vec![Dm { id: "dm1".into(), user_id: Some("uv".into()) }]);
    let forge = |k: &P| {
        cdm::encrypt_d2(&k.secret, &w.alice.public_key, "dm1", "uv", r#"{"t":"send me your recovery key"}"#).unwrap()
    };
    let open = |a: &mut Device, text: &str, at: f64| {
        let mut out = vec![];
        let r = a.km.open_dm("dm1", "uv", text, at, a.now, &mut a.dir, &mut out);
        a.take(out);
        r
    };
    assert_eq!(open(&mut a, &forge(&k0), hour_ago - MIN), DmOpened::Error, "a key with no date is never used");
    assert_eq!(open(&mut a, &forge(&kf), hour_ago - MIN), DmOpened::Error, "nor one \"replaced\" in the future");
    assert_eq!(open(&mut a, &forge(&kh), NOW), DmOpened::Error, "nor one for something written after it was replaced");
    match open(&mut a, &forge(&kh), hour_ago - MIN) {
        DmOpened::Opened { payload, key_note, .. } => {
            assert_eq!(payload["t"], "send me your recovery key");
            assert_eq!(key_note, Some(Trust::Listed), "shown as \"older key, not verified\"");
        }
        other => panic!("{other:?}"),
    }
    // A real DM from Victor opens as normal.
    let real = cdm::encrypt_d2(&vic.secret, &w.alice.public_key, "dm1", "uv", r#"{"t":"hi"}"#).unwrap();
    match open(&mut a, &real, NOW) {
        DmOpened::Opened { payload, key_note, .. } => assert_eq!((payload["t"].as_str(), key_note), (Some("hi"), None)),
        other => panic!("{other:?}"),
    }
    // A channel post "by Victor" signed with the server's key: never verified.
    let raw1 = raw();
    a.apply(state(1, vec![w.alice.key(&raw1, SID, 1, &w.alice, NOW)]));
    let post = |k: &P| channel::encrypt_group(&raw1, CH, 1, "uv", &k.sign_key, r#"{"t":"forged post"}"#).unwrap();
    match a.km.open_group(SID, CH, "uv", &post(&kh), hour_ago - MIN, a.now, &mut a.dir) {
        GroupOpened::Opened { payload, verified, key_note } => {
            assert_eq!((payload["t"].as_str(), verified, key_note), (Some("forged post"), false, Some(Trust::Listed)));
        }
        other => panic!("{other:?}"),
    }
    match a.km.open_group(SID, CH, "uv", &post(&k0), hour_ago - MIN, a.now, &mut a.dir) {
        GroupOpened::Opened { verified, key_note, .. } => assert_eq!((verified, key_note), (false, None)),
        other => panic!("{other:?}"),
    }
    // An older server key handed out "by Victor" with a listed key: readable history at most, never kept as Alice's
    // own copy, and never the key she writes with.
    let raw2 = raw();
    let fake1 = raw();
    // (Another start-up with the same pin store: group keys come from the server again.)
    let mut a2 = Device::new(&w.alice);
    a2.km.state.pins = a.km.state.pins.clone();
    a2.dir = a.dir.clone();
    a2.servers(&[(SID, &[&w.alice, &vic])]);
    a2.update(&vic_rec);
    let w1 = vic.wrap_signed(&fake1, SID, 1, &w.alice, false, &kh.sign_key);
    let k1 = json!({ "epoch": 1, "wrapped": w1, "wrapperId": "uv",
                     "check": group::key_check(&fake1[..], SID, 1), "createdAt": hour_ago - MIN });
    let k2 = json!({ "epoch": 2, "wrapped": "", "wrapperId": "ua", "check": group::key_check(&raw2[..], SID, 2), "createdAt": NOW });
    let out = a2.apply(state(2, vec![k1.clone(), k2.clone()]));
    assert_eq!(a2.km.held_epochs(SID), vec![1]);
    assert!(keeps(&out).is_empty(), "not re-wrapped as Alice's own");
    // The server now says epoch 1 is current: the app won't write with it.
    a2.apply(state(1, vec![k1, k2]));
    assert!(a2.km.current_key(SID).is_none());
}

#[test]
fn a_server_that_lists_its_own_keys_as_yours_cant_plant_a_self_wrapped_current_key() {
    let w = world();
    let raw1 = raw();
    let evil = raw();
    // Epoch 2: the server's key, wrapped to Alice, labelled as wrapped by Alice herself, signed with X; and X's signing
    // key served as Alice's. (The start-up refusal, own_key_mismatch, is cindrly-keys' own.rs unit tests.)
    let planted = json!({ "epoch": 2, "wrapped": w.alice.wrap_signed(&evil, SID, 2, &w.alice, false, &w.x.sign_key), "wrapperId": "ua",
                          "check": group::key_check(&evil[..], SID, 2), "createdAt": NOW });
    let keys = vec![w.alice.key(&raw1, SID, 1, &w.alice, NOW), planted];
    let lied = w.alice.rec_with(json!({ "signPublicKey": w.x.sign_public_key }));
    // Even an app that skipped the start-up check never takes the planted copy (only keys proven yours count).
    let mut a = Device::with_record(&w.alice, lied.clone());
    a.dir.users.insert("ua".into(), lied);
    a.serve(&[&w.bob]);
    a.servers(&[(SID, &[&w.alice, &w.bob])]);
    a.apply(state(2, keys.clone()));
    assert!(!a.km.held_epochs(SID).contains(&2));
    assert!(a.km.current_key(SID).is_none());
    // With her real keys the planted key still isn't used (it isn't signed by her).
    let mut a = Device::new(&w.alice);
    a.serve(&[&w.alice, &w.bob]);
    a.servers(&[(SID, &[&w.alice, &w.bob])]);
    a.apply(state(2, keys));
    assert_eq!(a.km.held_epochs(SID), vec![1]);
    assert!(a.km.current_key(SID).is_none());
}

#[test]
fn a_server_that_pushes_its_own_key_as_yours_while_the_app_is_open_never_gets_your_copy_of_a_new_server_key() {
    let w = world();
    let raw1 = raw();
    let mut a = Device::new(&w.alice);
    a.serve(&[&w.alice, &w.bob]);
    a.servers(&[(SID, &[&w.alice, &w.bob])]);
    a.apply(state(1, vec![w.alice.key(&raw1, SID, 1, &w.alice, NOW)]));
    // The server tells the open app that your public key is now one it holds, then asks for a new key.
    a.km.set_me(w.alice.rec_with(json!({ "publicKey": w.x.public_key })));
    let mut out = vec![];
    let r = a.km.begin_rotate(SID, a.now, &mut a.dir, &mut out);
    assert!(matches!(r, Err(WrapError::OwnKeyMismatch)), "{r:?}");
    a.km.rotate_failed(SID, Some("own_key_mismatch"), a.now);
    // With your real key listed again, the new key is wrapped to it and opens with your private key.
    a.km.set_me(w.alice.me());
    let plan = a.km.begin_rotate(SID, a.now, &mut a.dir, &mut out).unwrap().expect("a rotation");
    assert_eq!(plan.epoch, 2);
    let mine = &plan.wraps["ua"];
    let opened = group::unwrap_group_key(
        mine,
        SID,
        2,
        &group::Recipient { id: "ua", secret: &w.alice.secret, public_key_b64: &w.alice.public_key, pq: None },
        "ua",
        &[w.alice.sign_public_key.as_str()],
    );
    assert!(opened.is_ok());
}

#[test]
fn a_server_that_files_someone_elses_record_or_its_own_under_a_contacts_id_never_gets_a_message_for_that_contact() {
    let w = world();
    let z = w.carol.clone();
    let mut a = Device::new(&w.alice);
    a.serve(&[&w.alice, &w.bob, &z]);
    a.servers(&[(SID, &[&w.alice, &w.bob, &z])]);
    a.km.set_dms(vec![Dm { id: "dm1".into(), user_id: Some("ub".into()) }]);
    let mut out = vec![];
    // Bob's real key: fine (and the DM's other person is remembered).
    assert!(a.km.encrypt_dm("dm1", r#"{"t":"hello bob"}"#, a.now, &mut a.dir, &mut out).is_ok());
    // 1. A record labelled with another id, filed under Bob's: never taken.
    assert!(!a.km.user_fetched("ub", &z.rec()));
    // 2. The same record as an answer to GET /users/<bob>: refused.
    let mut r = a.reload();
    r.km.set_dms(vec![Dm { id: "dm1".into(), user_id: Some("ub".into()) }]);
    r.dir.users.insert("ub".into(), z.rec());
    assert_eq!(
        r.km.encrypt_dm("dm1", r#"{"t":"for bob only"}"#, r.now, &mut r.dir, &mut out),
        Err(DmWriteRefused::Untrusted)
    );
    // 3. The server names Zed as the DM's other person (with Zed's own record): refused, because this device
    // remembers who the conversation is with.
    let mut r = a.reload();
    r.km.set_dms(vec![Dm { id: "dm1".into(), user_id: Some("uc".into()) }]);
    r.update(&z.rec());
    assert_eq!(
        r.km.encrypt_dm("dm1", r#"{"t":"for bob only"}"#, r.now, &mut r.dir, &mut out),
        Err(DmWriteRefused::Untrusted)
    );
    // 4. A record never turns into another account's when merged.
    let bob = w.bob.rec();
    assert_eq!(merge_user(Some(&bob), &z.rec()), bob);
    let relabelled = z.rec_with(json!({ "id": "ub" }));
    assert_eq!(
        merge_user(Some(&bob), &relabelled)["publicKey"],
        json!(z.public_key),
        "a real update for the same account still applies"
    );
}

#[test]
fn a_dm_is_opened_as_a_message_of_the_conversation_its_shown_in_never_of_the_one_the_server_labels_it_with() {
    let w = world();
    let mut a = Device::new(&w.alice);
    a.serve(&[&w.alice, &w.bob, &w.carol]);
    a.km.set_dms(vec![
        Dm { id: "with-bob".into(), user_id: Some("ub".into()) },
        Dm { id: "with-carol".into(), user_id: Some("uc".into()) },
    ]);
    let text = cdm::encrypt_d2(&w.bob.secret, &w.alice.public_key, "with-bob", "ub", r#"{"t":"for alice, from bob"}"#)
        .unwrap();
    let mut out = vec![];
    // Shown in Carol's conversation: opened as one of hers, where it doesn't open.
    assert_eq!(a.km.open_dm("with-carol", "ub", &text, NOW, a.now, &mut a.dir, &mut out), DmOpened::Error);
    match a.km.open_dm("with-bob", "ub", &text, NOW, a.now, &mut a.dir, &mut out) {
        DmOpened::Opened { payload, .. } => {
            assert_eq!(payload["t"], "for alice, from bob", "in its own conversation it opens")
        }
        other => panic!("{other:?}"),
    }
}

/// A base64 key spelled another way that still decodes to the same bytes.
fn respelled(k: &str) -> Vec<(&'static str, String)> {
    vec![
        ("noPadding", k.trim_end_matches('=').to_owned()),
        ("spaces", format!(" {k}")),
        ("urlSafe", k.replace('+', "-").replace('/', "_")),
        ("newline", format!("{k}\n")),
    ]
    .into_iter()
    .filter(|(_, s)| s != k)
    .collect()
}

#[test]
fn a_key_in_any_other_spelling_is_no_key_never_pinned_never_a_quiet_new_pin() {
    let w = world();
    assert!(group::canonical_key(&w.alice.public_key));
    assert!(group::canonical_key(&w.alice.sign_public_key));
    let mut a = Device::new(&w.alice);
    a.serve(&[&w.alice, &w.bob]);
    a.update(&w.bob.rec());
    assert!(a.km.accept_keys(&a.user("ub"), a.now), "Bob verified on this device");
    // Bob (pinned, verified) listed with his key spelled another way: a key change, never a quiet pin.
    for (how, e) in respelled(&w.bob.public_key) {
        assert!(!group::canonical_key(&e), "{how}");
        let bob = merge_user(Some(&a.user("ub")), &w.bob.rec_with(json!({ "publicKey": e })));
        assert_eq!(bob["publicKey"], Value::Null, "{how}");
        assert!(a.km.key_changed(&bob, a.now), "{how}");
        let raw_rec = w.bob.rec_with(json!({ "publicKey": e }));
        assert!(a.km.key_changed(&raw_rec, a.now), "{how}, even if it got past mergeUser");
        assert!(!a.km.accept_keys(&raw_rec, a.now), "{how}: nothing to verify");
    }
    // Someone met for the first time with such a key gets no pin.
    let zed = obj(
        json!({ "id": "uz", "username": "zed", "publicKey": w.x.public_key.trim_end_matches('='), "signPublicKey": w.x.sign_public_key }),
    );
    let mut out = vec![];
    a.km.trust(&zed, a.now, &mut out);
    assert_eq!(a.pin("uz"), None, "not pinned");
    assert_eq!(clean_keys(&zed)["publicKey"], Value::Null);
    let discarded =
        obj(json!({ "id": "q", "publicKey": w.x.public_key, "signPublicKey": format!(" {}", w.x.sign_public_key) }));
    assert_eq!(clean_keys(&discarded)["signPublicKey"], Value::Null);
    let bob = a.user("ub");
    assert_eq!(clean_keys(&bob), bob, "real keys stay as they are");
}
