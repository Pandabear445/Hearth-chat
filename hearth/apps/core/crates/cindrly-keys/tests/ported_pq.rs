//! Ported from hearth/test/pq-keys.test.js: the app-side decisions about post-quantum keys (w1 or w2, d2 or d3, no
//! downgrade, deferred members), with the server's answers given directly. What the server itself refuses (stale w1
//! copies, junk w2, the publish proofs) stays with the JS suite.

mod common;

use cindrly_crypto::dm as cdm;
use cindrly_crypto::group::{wrap_format, WrapFormat};
use cindrly_keys::dm::DmWriteRefused;
use cindrly_keys::manager::{DmOpened, RotatePlan};
use cindrly_keys::records::UserRecord;
use cindrly_keys::{Action, Dm, Step};
use common::world::*;
use serde_json::{json, Value};
use std::collections::BTreeMap;

const SID: &str = "s1";

fn rotate(d: &mut Device) -> RotatePlan {
    let mut out = vec![];
    let plan = d.km.begin_rotate(SID, d.now, &mut d.dir, &mut out).unwrap().expect("a rotation");
    d.take(out);
    plan
}

/// The server's answer to a rotation (its new state), then the job's end.
fn rotated(d: &mut Device, plan: &RotatePlan, missing: Vec<&str>) {
    let st = st(json!({ "serverId": SID, "keyEpoch": plan.epoch, "keys": [], "missing": missing, "keyLead": d.me.id }));
    let out = d.km.rotate_done(SID, Some(st), d.now, &mut d.dir);
    d.take(out);
    let out = d.km.job_done(SID, d.now, &mut d.dir);
    d.take(out);
}

fn formats(plan: &RotatePlan) -> BTreeMap<String, WrapFormat> {
    plan.wraps.iter().map(|(id, w)| (id.clone(), wrap_format(w).unwrap())).collect()
}

/// Every share a device's maintain asks for: epoch -> who.
fn shares(d: &mut Device) -> Vec<(u64, Vec<String>)> {
    let mut out = d.km.maintain(SID, false, d.now, &mut d.dir);
    out.append(&mut d.actions);
    let mut v = vec![];
    for a in &out {
        if let Action::Job { steps, .. } = a {
            for s in steps {
                if let Step::Share(p) = s {
                    v.push((p.epoch, p.wraps.keys().cloned().collect()));
                }
            }
        }
    }
    v
}

/// Their record with `pq: null` (the server lists no post-quantum key for them).
fn without_pq(p: &P) -> cindrly_keys::records::Json {
    let mut r = p.rec();
    r.insert("pq".into(), Value::Null);
    r
}

fn d3(from: &P, to: &P, dm: &str, t: &str) -> String {
    cdm::encrypt_d3(&cdm::D3Write {
        dm_id: dm,
        author_id: &from.id,
        my_secret: &from.secret,
        my_pub_b64: &from.public_key,
        my_pq_b64: &from.pq_pub().unwrap().to_b64(),
        peer_id: &to.id,
        peer_pub_b64: &to.public_key,
        peer_pq_b64: &to.pq_pub().unwrap().to_b64(),
        payload_json: &json!({ "t": t }).to_string(),
    })
    .unwrap()
}

#[test]
fn server_keys_hybrid_w2_to_members_with_a_post_quantum_key_p256_w1_to_the_others_old_self_copies_are_upgraded() {
    let owner = P::with_pq("uo");
    let pq = P::with_pq("up");
    let old = P::new("ul");
    let mut o = Device::new(&owner);
    o.serve(&[&owner, &pq, &old]);
    o.servers(&[(SID, &[&owner, &pq, &old])]);
    o.apply(json!({ "serverId": SID, "keyEpoch": 0, "keys": [], "keyLead": "uo" }));
    let plan = rotate(&mut o);
    let f = formats(&plan);
    assert_eq!(f["uo"], WrapFormat::W2, "own copy");
    assert_eq!(f["up"], WrapFormat::W2, "member with a post-quantum key");
    assert_eq!(f["ul"], WrapFormat::W1, "member without one yet");
    assert_eq!(plan.pqs["ul"], None);
    assert_eq!(plan.pqs["up"], pq.fp());
    // The legacy member keeps their w1 copy; once they upgrade, their own copy is stored again as w2.
    let raw1 = raw();
    let key = json!({ "epoch": 1, "wrapped": owner.wrap_for(&raw1, SID, 1, &old, false), "wrapperId": "uo",
                      "check": cindrly_crypto::group::key_check(&raw1[..], SID, 1), "createdAt": NOW });
    let mut l = Device::new(&old);
    l.serve(&[&owner, &old]);
    l.servers(&[(SID, &[&owner, &pq, &old])]);
    let out = l.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [key.clone()] }));
    let kept: Vec<&Action> = out.iter().filter(|a| matches!(a, Action::KeepForMyself { .. })).collect();
    for a in &kept {
        if let Action::KeepForMyself { wraps, .. } = a {
            assert!(wraps.values().all(|w| wrap_format(w) == Some(WrapFormat::W1)), "w1 while they have no key");
        }
    }
    let upgraded = P { pq: P::with_pq("ul").pq, ..old.clone() };
    let mut l2 = Device::new(&upgraded);
    l2.serve(&[&owner, &upgraded]);
    l2.servers(&[(SID, &[&owner, &pq, &upgraded])]);
    let out = l2.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [key] }));
    let w2: Vec<u64> = out
        .iter()
        .filter_map(|a| if let Action::KeepForMyself { wraps, .. } = a { Some(wraps) } else { None })
        .flat_map(|w| w.iter().filter(|(_, v)| wrap_format(v) == Some(WrapFormat::W2)).map(|(e, _)| *e))
        .collect();
    assert_eq!(w2, vec![1], "upgraded at rest");
    assert_eq!(l2.km.held_epochs(SID), vec![1]);
}

#[test]
fn second_review_5_a_device_waiting_for_the_seed_remembers_what_it_read_the_server_hiding_either_key_gets_no_d2() {
    let (a, b) = (P::with_pq("ua"), P::with_pq("ub"));
    let text = d3(&a, &b, "dm1", "pq");
    // (a) A phone of a's without the seed, whose own record lists no post-quantum key.
    let phone_p = P { pq: None, ..a.clone() };
    let mut phone = Device::new(&phone_p);
    phone.serve(&[&b]);
    phone.km.set_dms(vec![Dm { id: "dm1".into(), user_id: Some("ub".into()) }]);
    let mut out = vec![];
    assert_eq!(phone.km.open_dm("dm1", "ua", &text, NOW, phone.now, &mut phone.dir, &mut out), DmOpened::PendingPq);
    assert_eq!(
        phone.km.encrypt_dm("dm1", r#"{"t":"x"}"#, phone.now, &mut phone.dir, &mut out),
        Err(DmWriteRefused::NeedPassword)
    );
    // (b) …or a device that lists b without his.
    let mut d = Device::new(&a);
    d.serve(&[&b]);
    d.km.set_dms(vec![Dm { id: "dm1".into(), user_id: Some("ub".into()) }]);
    assert!(matches!(d.km.open_dm("dm1", "ua", &text, NOW, d.now, &mut d.dir, &mut out), DmOpened::Opened { .. }));
    d.dir.pq_keys.remove("ub");
    d.dir.users.insert("ub".into(), without_pq(&b));
    let r = d.km.encrypt_dm("dm1", r#"{"t":"x"}"#, d.now, &mut d.dir, &mut out);
    assert!(matches!(r, Err(DmWriteRefused::NeedPassword | DmWriteRefused::Untrusted)), "{r:?}");
}

#[test]
fn an_account_from_before_post_quantum_keys_and_a_new_one_p256_until_both_have_one_then_hybrid() {
    let (a, b_old) = (P::with_pq("ua"), P::new("ub"));
    let mut d = Device::new(&a);
    d.serve(&[&b_old]);
    d.km.set_dms(vec![Dm { id: "dm1".into(), user_id: Some("ub".into()) }]);
    let mut out = vec![];
    let s = d.km.encrypt_dm("dm1", r#"{"t":"one"}"#, d.now, &mut d.dir, &mut out).unwrap();
    assert!(s.text.starts_with("d2:"), "P-256 while they have no key");
    // b gets a key (same identity, a published post-quantum key).
    let b = P { pq: P::with_pq("ub").pq, ..b_old.clone() };
    d.serve(&[&b]);
    d.update(&b.rec());
    let s = d.km.encrypt_dm("dm1", r#"{"t":"two"}"#, d.now, &mut d.dir, &mut out).unwrap();
    assert!(s.text.starts_with("d3:"), "hybrid once both have one");
    // And never back: b listed without one now gets nothing.
    d.dir.pq_keys.remove("ub");
    d.update(&without_pq(&b));
    assert_eq!(
        d.km.encrypt_dm("dm1", r#"{"t":"three"}"#, d.now, &mut d.dir, &mut out).map(|s| s.text),
        Err(DmWriteRefused::Untrusted)
    );
}

#[test]
fn second_review_8_a_rotation_leaves_out_a_member_whose_post_quantum_key_is_gone_and_shares_with_them_once_its_back() {
    let (owner, m1, m2) = (P::with_pq("uo"), P::with_pq("u1"), P::with_pq("u2"));
    let mut o = Device::new(&owner);
    o.serve(&[&owner, &m1, &m2]);
    o.servers(&[(SID, &[&owner, &m1, &m2])]);
    o.apply(json!({ "serverId": SID, "keyEpoch": 0, "keys": [], "keyLead": "uo" }));
    let p1 = rotate(&mut o);
    assert_eq!(formats(&p1)["u1"], WrapFormat::W2);
    rotated(&mut o, &p1, vec![]);
    assert!(
        o.km.state.pins.pinned_pq(&UserRecord::from_json(&m1.rec())),
        "the owner's app has seen m1's post-quantum key"
    );
    // Restored from before m1 had a post-quantum key; then m2 leaves, so the key must change.
    o.dir.pq_keys.remove("u1");
    o.update(&without_pq(&m1));
    o.servers(&[(SID, &[&owner, &m1])]);
    o.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "keyLead": "uo" }));
    let p2 = rotate(&mut o);
    assert!(p2.epoch > p1.epoch, "the owner rotated");
    assert!(!p2.wraps.contains_key("u1"), "no P-256 copy for m1");
    assert_eq!(p2.deferred, vec!["u1".to_owned()]);
    rotated(&mut o, &p2, vec!["u1"]);
    // m1 publishes again: the owner's app shares the key with m1, hybrid.
    o.serve(&[&m1]);
    o.update(&m1.rec());
    let s = shares(&mut o);
    assert!(s.iter().any(|(e, who)| *e == p2.epoch && who == &vec!["u1".to_owned()]), "{s:?}");
}

#[test]
fn own_review_1_a_server_listing_its_own_member_as_owed_an_old_key_gets_nothing_only_members_this_device_left_out_are()
{
    let (owner, m1, x) = (P::with_pq("uo"), P::with_pq("u1"), P::with_pq("ux"));
    let (raw1, raw2) = (raw(), raw());
    let mut o = Device::new(&owner);
    o.serve(&[&owner, &m1, &x]);
    o.servers(&[(SID, &[&owner, &m1, &x])]);
    o.apply(json!({ "serverId": SID, "keyEpoch": 2, "keyLead": "uo", "missing": ["ux"], "owed": { "1": ["ux"] },
                    "keys": [owner.key(&raw1, SID, 1, &owner, NOW), owner.key(&raw2, SID, 2, &owner, NOW)] }));
    let s = shares(&mut o);
    assert!(
        s.iter().any(|(e, who)| *e == 2 && who.contains(&"ux".to_owned())),
        "the current key, as for any member: {s:?}"
    );
    assert!(!s.iter().any(|(e, _)| *e == 1), "never the old one: {s:?}");
}

#[test]
fn own_review_2_reading_a_d3_from_them_pins_their_post_quantum_key_so_a_server_key_later_never_goes_to_them_p256_alone()
{
    let (a, b, m) = (P::with_pq("ua"), P::with_pq("ub"), P::new("um"));
    let mut d = Device::new(&a);
    d.serve(&[&a, &b, &m]);
    d.km.set_dms(vec![Dm { id: "dm1".into(), user_id: Some("ub".into()) }]);
    d.update(&b.rec());
    let mut out = vec![];
    match d.km.open_dm("dm1", "ub", &d3(&b, &a, "dm1", "hybrid from b"), NOW, d.now, &mut d.dir, &mut out) {
        DmOpened::Opened { payload, .. } => assert_eq!(payload["t"], "hybrid from b"),
        other => panic!("{other:?}"),
    }
    d.take(out);
    assert!(d.km.state.pins.pinned_pq(&UserRecord::from_json(&b.rec())), "pinned from reading");
    // The server stops listing b's key; m leaves, and a's app makes the next key.
    d.dir.pq_keys.remove("ub");
    d.update(&without_pq(&b));
    d.servers(&[(SID, &[&a, &b])]);
    d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "keyLead": "ua" }));
    let p = rotate(&mut d);
    assert!(!p.wraps.contains_key("ub"), "no P-256 copy for b");
    assert_eq!(p.deferred, vec!["ub".to_owned()]);
}
