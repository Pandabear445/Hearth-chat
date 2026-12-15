//! Ported from hearth/test/keys-reset-hardening.test.js and join-history.test.js (crypto-2, held members; newcomers):
//! the app's side of each test, with the server's key states given directly. The server's own refusals
//! (keys_unverified, the audit log, staff roles) stay with the JS suite.

mod common;

use cindrly_keys::manager::ReadyError;
use cindrly_keys::records::merge_user;
use cindrly_keys::{Action, Step};
use common::world::*;
use serde_json::{json, Value};

const SID: &str = "s1";

/// Everyone a device's requests would hand a key to (rotations and shares), after its state and a maintain.
fn handed_out(d: &mut Device, sid: &str) -> Vec<String> {
    let mut out = d.km.maintain(sid, false, d.now, &mut d.dir);
    out.extend(d.actions.drain(..));
    let mut who = vec![];
    for a in &out {
        if let Action::Job { steps, .. } = a {
            for s in steps {
                match s {
                    Step::Rotate(p) => who.extend(p.wraps.keys().cloned()),
                    Step::Share(p) => who.extend(p.wraps.keys().cloned()),
                }
            }
        }
    }
    who.sort();
    who.dedup();
    who
}

#[test]
fn crypto_2_the_app_drops_the_mark_when_a_whole_user_object_comes_without_it_and_skips_marked_people_by_itself() {
    // mergeUser: only a full user object (it has publicKey) clears it; a presence or activity update doesn't.
    let old = obj(json!({ "id": "u1", "publicKey": "k", "keysReset": 5, "username": "x" }));
    assert_eq!(merge_user(Some(&old), &obj(json!({ "id": "u1", "presence": "online" })))["keysReset"], json!(5));
    assert!(!merge_user(Some(&old), &obj(json!({ "id": "u1", "publicKey": "k", "username": "x" })))
        .contains_key("keysReset"));
    assert_eq!(
        merge_user(Some(&old), &obj(json!({ "id": "u1", "publicKey": "k", "keysReset": null })))["keysReset"],
        Value::Null
    );
    // A key state that (like an older server's) doesn't list who is held back: the app still skips anyone it knows is
    // waiting to be verified; a newcomer is shared with as usual.
    let (alice, vic, nina) = (P::new("ua"), P::new("uv").reset(), P::new("un"));
    let mut a = Device::new(&alice);
    a.serve(&[&alice, &nina]);
    a.dir.users.insert("uv".into(), vic.rec_with(json!({ "keysReset": NOW - HOUR })));
    a.servers(&[(SID, &[&alice, &vic, &nina])]);
    a.update(&vic.rec_with(json!({ "keysReset": NOW - HOUR })));
    a.update(&nina.rec());
    let raw1 = raw();
    a.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [alice.key(&raw1, SID, 1, &alice, NOW)],
                    "missing": ["un", "uv"], "keyLead": "ua" }));
    assert!(a.km.held_back(SID, "uv"));
    assert!(!a.km.held_back(SID, "un"));
    assert_eq!(handed_out(&mut a, SID), vec!["un".to_owned()]);
    // With the server's list (Vic held here), the same.
    let mut a2 = Device::new(&alice);
    a2.serve(&[&alice, &nina, &vic]);
    a2.servers(&[(SID, &[&alice, &vic, &nina])]);
    a2.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [alice.key(&raw1, SID, 1, &alice, NOW)],
                     "missing": ["un", "uv"], "keyLead": "ua", "held": ["uv"] }));
    assert!(a2.km.held_back(SID, "uv"));
    assert_eq!(handed_out(&mut a2, SID), vec!["un".to_owned()]);
    // A list that doesn't name him: not held here, whatever the mark says.
    let mut a3 = Device::new(&alice);
    a3.serve(&[&alice, &nina, &vic]);
    a3.servers(&[(SID, &[&alice, &vic, &nina])]);
    a3.update(&vic.rec_with(json!({ "keysReset": NOW - HOUR })));
    a3.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [alice.key(&raw1, SID, 1, &alice, NOW)],
                     "missing": ["uv"], "keyLead": "ua", "held": [] }));
    assert!(!a3.km.held_back(SID, "uv"));
    assert_eq!(handed_out(&mut a3, SID), vec!["uv".to_owned()]);
}

#[test]
fn crypto_2_someone_waiting_to_be_verified_can_still_make_the_key_of_a_server_nobody_else_is_in() {
    let (alice, val) = (P::new("ua"), P::new("uv").reset());
    let mut v = Device::with_record(&val, val.rec_with(json!({ "keysReset": NOW - HOUR })));
    v.serve(&[&alice, &val]);
    v.servers(&[("mine", &[&val]), (SID, &[&val, &alice])]);
    // Her own server, nobody else in it: her app makes its key as usual.
    v.apply(json!({ "serverId": "mine", "keyEpoch": 0, "keys": [], "keyLead": "uv", "held": ["uv"] }));
    assert_eq!(v.km.ready_blocked("mine"), None);
    assert_eq!(handed_out(&mut v, "mine"), vec!["uv".to_owned()], "her app makes the key of her own server");
    // But not the one Alice is in.
    v.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "missing": ["uv"], "keyLead": "ua", "held": ["uv"] }));
    assert_eq!(v.km.ready_blocked(SID), Some(ReadyError::Unverified));
    assert!(handed_out(&mut v, SID).is_empty());
}

#[test]
fn crypto_2_someone_held_back_alone_in_a_server_cant_hand_the_key_they_made_to_a_newcomer() {
    let (vo, newbie) = (P::new("uv").reset(), P::new("un"));
    let mut v = Device::with_record(&vo, vo.rec_with(json!({ "keysReset": NOW - HOUR })));
    v.serve(&[&vo, &newbie]);
    let made = raw();
    // Alone, she made epoch 2; a newcomer joined (the server asks for a new key, and lists her as held back).
    v.servers(&[(SID, &[&vo, &newbie])]);
    let st = json!({ "serverId": SID, "keyEpoch": 2, "keys": [vo.key(&made, SID, 2, &vo, NOW)], "needsRotation": true,
                     "missing": ["un"], "held": ["uv"], "keyLead": "uv" });
    v.apply(st.clone());
    assert!(handed_out(&mut v, SID).is_empty(), "her app doesn't try");
    // Even with the rotation flag undone (as on a server from before the fix), she doesn't share hers with him.
    let mut st2 = st;
    st2["needsRotation"] = json!(false);
    v.apply(st2);
    assert!(handed_out(&mut v, SID).is_empty());
    // His app makes a new key without her.
    let mut n = Device::new(&newbie);
    n.serve(&[&vo, &newbie]);
    n.servers(&[(SID, &[&vo, &newbie])]);
    n.apply(json!({ "serverId": SID, "keyEpoch": 2, "keys": [], "needsRotation": true, "missing": ["un"], "held": ["uv"], "keyLead": "un" }));
    let mut out = vec![];
    let plan = n.km.begin_rotate(SID, n.now, &mut n.dir, &mut out).unwrap().expect("the newcomer makes a key");
    assert_eq!(plan.epoch, 3);
    assert_eq!(plan.wraps.keys().collect::<Vec<_>>(), vec!["un"], "no copy of the new key for her");
}

#[test]
fn crypto_2_held_back_until_verified_gets_no_key_either_way_and_isnt_the_older_member_who_makes_a_newcomers_key() {
    // join-history.test.js 'crypto-2: someone held back until verified gets no key either way…' (the app's side):
    // a rotation leaves a held member out, and the held member's own app makes no key for a server with others in it.
    let (alice, vic, nina) = (P::new("ua"), P::new("uv").reset(), P::new("un"));
    let mut a = Device::new(&alice);
    a.serve(&[&alice, &vic, &nina]);
    a.servers(&[(SID, &[&alice, &vic, &nina])]);
    a.apply(
        json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "held": ["uv"], "keyLead": "ua",
                    "missing": ["un", "uv"] }),
    );
    let mut out = vec![];
    let plan = a.km.begin_rotate(SID, a.now, &mut a.dir, &mut out).unwrap().expect("a rotation");
    assert_eq!(plan.wraps.keys().collect::<Vec<_>>(), vec!["ua", "un"]);
    let mut v = Device::with_record(&vic, vic.rec_with(json!({ "keysReset": NOW - HOUR })));
    v.serve(&[&alice, &vic, &nina]);
    v.servers(&[(SID, &[&alice, &vic, &nina])]);
    v.apply(
        json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "held": ["uv"], "keyLead": "uv" }),
    );
    assert_eq!(v.km.ready_blocked(SID), Some(ReadyError::Unverified));
    assert!(handed_out(&mut v, SID).is_empty());
}

#[test]
fn the_app_a_newcomers_device_holds_only_the_new_key_and_reads_what_came_after() {
    // join-history.test.js 'the app: a newcomer's device holds only the new key…': with history kept from newcomers,
    // the newcomer's device holds only the key made after it joined; while that key is on its way, ready() says so.
    let (alice, nina) = (P::new("ua"), P::new("un"));
    let (raw1, raw2) = (raw(), raw());
    let mut n = Device::new(&nina);
    n.serve(&[&alice, &nina]);
    n.servers(&[(SID, &[&alice, &nina])]);
    n.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "since": { "epoch": 2 }, "keyLead": "ua" }));
    assert!(n.km.current_key(SID).is_none());
    assert_eq!(n.km.ready_error(SID), ReadyError::NoKey { newcomer: true });
    n.apply(json!({ "serverId": SID, "keyEpoch": 2, "keys": [alice.key(&raw2, SID, 2, &nina, NOW)], "since": { "epoch": 2 } }));
    assert_eq!(n.km.held_epochs(SID), vec![2]);
    assert_eq!(n.km.current_key(SID).map(|k| k.0), Some(2));
    // Alice's device keeps both.
    let mut a = Device::new(&alice);
    a.serve(&[&alice, &nina]);
    a.servers(&[(SID, &[&alice, &nina])]);
    a.apply(json!({ "serverId": SID, "keyEpoch": 2, "keys": [alice.key(&raw1, SID, 1, &alice, NOW), alice.key(&raw2, SID, 2, &alice, NOW)] }));
    assert_eq!(a.km.held_epochs(SID), vec![1, 2]);
}
