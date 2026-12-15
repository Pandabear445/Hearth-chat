//! Ported from hearth/test/call-handshake.test.js: the client-side checks of a call handshake (secure.js checkSdp,
//! keyChanged, signKeysFor, acceptKeys, mergeUser, checkPins) on the Rust key manager. Each test names the JS test it
//! ports. (The call engine tests there, voice.js with a fake RTCPeerConnection, are the app's, not the key manager's.)
mod common;

use common::world::{obj, Device, P};
use serde_json::json;

const ROOM: &str = "room-1";
const REAL: &str = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=fingerprint:sha-256 AA:AA:AA:AA\r\na=setup:actpass\r\n";
const EVIL: &str = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=fingerprint:sha-256 EE:EE:EE:EE\r\na=setup:actpass\r\n";

struct World {
    alice: P,
    bob: P,
    carol: P,
    evil: P,
    alice2: P,
}

fn world() -> World {
    let alice = P::new("ua");
    World { alice2: alice.reset(), bob: P::new("ub"), carol: P::new("uc"), evil: P::new("ua"), alice }
}

fn bob_device(w: &World) -> Device {
    let mut d = Device::new(&w.bob);
    d.servers(&[("s1", &[])]);
    d
}

/// An offer "from" someone, signed with `signer`'s key.
fn offer(signer: &P, from: &P, to: &P, sdp: &str) -> String {
    signer.sdp_sig(ROOM, &from.id, &to.id, "offer", sdp)
}

#[test]
fn an_honest_handshake_from_someone_seen_for_the_first_time_is_accepted_and_pinned() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    let sig = offer(&w.alice, &w.alice, &w.bob, REAL);
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &sig), Ok(()));
    assert_eq!(
        b.pin("ua"),
        Some((w.alice.public_key.clone(), Some(w.alice.sign_public_key.clone()), false)),
        "pinned on first sight"
    );
    assert!(b.warnings.is_empty());
}

#[test]
fn a_pinned_contact_served_with_no_identity_key_and_the_servers_signing_key_is_refused_and_warned() {
    let w = world();
    let shapes = [
        json!({ "publicKey": null }),
        json!({ "publicKey": "" }),
        json!({ "publicKey": "", "bot": true }),
        json!({ "publicKey": "", "deleted": true }),
    ];
    for verified in [false, true] {
        for blank in &shapes {
            let what = format!("{blank}{}", if verified { ", verified" } else { "" });
            let mut b = bob_device(&w);
            b.update(&w.alice.rec());
            if verified {
                assert!(b.km.accept_keys(&b.user("ua"), b.now), "safety numbers compared");
            }
            let before = b.pin("ua");
            let mut served = obj(json!({ "id": "ua", "username": "ua", "signPublicKey": w.evil.sign_public_key }));
            for (k, v) in blank.as_object().unwrap() {
                served.insert(k.clone(), v.clone());
            }
            b.update(&served);
            assert_eq!(
                b.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)),
                Err("no-key"),
                "{what}"
            );
            assert!(
                b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)).is_err(),
                "{what}: nothing accepted"
            );
            let u = b.user("ua");
            assert!(b.km.key_changed(&u, b.now), "{what}: a key change");
            assert_eq!(b.warnings, vec!["ua".to_owned()], "{what}: warned");
            assert_eq!(b.pin("ua"), before, "{what}: pin untouched");
            assert!(!b.sign_keys_for(&u, true, 0.0).contains(&w.evil.sign_public_key), "{what}: never vouches");
            assert!(!b.km.accept_keys(&u, b.now), "{what}: nothing to accept");
            assert_eq!(b.pin("ua"), before);
            b.update(&w.alice.rec());
            let u = b.user("ua");
            assert!(!u.contains_key("deleted") && !u.contains_key("bot"), "{what}: no mark lingers");
            assert!(!b.km.key_changed(&u, b.now), "{what}");
            assert_eq!(
                b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)),
                Ok(()),
                "{what}"
            );
        }
    }
}

#[test]
fn the_same_bypass_through_get_users_alone() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    let mut r = b.reload(); // the pin store remains, the user cache doesn't
    r.dir.users.insert(
        "ua".into(),
        obj(json!({ "id": "ua", "username": "ua", "publicKey": null, "signPublicKey": w.evil.sign_public_key })),
    );
    assert_eq!(r.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)), Err("no-key"));
    let u = r.user("ua");
    assert!(r.km.key_changed(&u, r.now));
}

#[test]
fn a_pinned_contact_served_with_the_identity_key_left_out_is_the_same_key_change() {
    let w = world();
    let omitted = obj(json!({ "id": "ua", "username": "ua", "signPublicKey": w.evil.sign_public_key }));
    for verified in [false, true] {
        let mut b = bob_device(&w);
        b.update(&w.alice.rec());
        if verified {
            assert!(b.km.accept_keys(&b.user("ua"), b.now));
        }
        let before = b.pin("ua");
        let mut r = b.reload();
        r.update(&omitted);
        let u = r.user("ua");
        assert!(!u.contains_key("publicKey"), "the shape under test");
        assert!(r.km.key_changed(&u, r.now));
        assert_eq!(r.warnings, vec!["ua".to_owned()]);
        assert_eq!(
            r.sign_keys_for(&u, true, 0.0),
            vec![w.alice.sign_public_key.clone()],
            "only her pinned key vouches"
        );
        assert_eq!(r.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)), Err("no-key"));
        assert!(r.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)).is_err());
        assert!(!r.km.accept_keys(&u, r.now), "nothing to accept");
        assert_eq!(r.pin("ua"), before);
        // Through GET /users/:id alone.
        let mut g = b.reload();
        g.dir.users.insert("ua".into(), omitted.clone());
        assert_eq!(g.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)), Err("no-key"));
        let gu = g.user("ua");
        assert!(g.km.key_changed(&gu, g.now));
        assert!(!g.sign_keys_for(&gu, true, 0.0).contains(&w.evil.sign_public_key));
        // Her real record again.
        r.update(&w.alice.rec());
        let u = r.user("ua");
        assert!(!r.km.key_changed(&u, r.now));
        assert_eq!(r.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)), Ok(()));
    }
    // A record that says nothing about keys leaves the pin alone; a signing key field without an identity key doesn't.
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    for v in [
        json!({ "id": "ua", "username": "ua" }),
        json!({ "id": "ua", "presence": "online" }),
        json!({ "id": "ua", "deleted": true }),
    ] {
        assert!(!b.km.key_changed(&obj(v.clone()), b.now), "{v}");
    }
    assert!(b.km.key_changed(&obj(json!({ "id": "ua", "username": "ua", "signPublicKey": null })), b.now));
}

#[test]
fn nobody_pinned_yet_a_signing_key_without_an_identity_key_never_vouches() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&obj(json!({ "id": "ua", "username": "ua", "signPublicKey": w.evil.sign_public_key })));
    assert_eq!(b.pin("ua"), None);
    let u = b.user("ua");
    assert!(b.sign_keys_for(&u, true, 0.0).is_empty());
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)), Err("no-key"));
}

#[test]
fn marks_sent_only_while_set_dont_linger() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    let sig = offer(&w.alice, &w.alice, &w.bob, REAL);
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &sig), Ok(()));
    b.update(&w.alice.rec_with(json!({ "deleted": true, "bot": true })));
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &sig), Err("deleted"));
    b.update(&obj(json!({ "id": "ua", "presence": "online" })));
    assert_eq!(b.user("ua").get("deleted"), Some(&json!(true)), "a presence update says nothing about it");
    b.update(&w.alice.rec());
    assert!(!b.user("ua").contains_key("deleted") && !b.user("ua").contains_key("bot"));
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &sig), Ok(()), "calls work again");
    let kept = cindrly_keys::records::merge_user(
        Some(&obj(json!({ "id": "x", "publicKey": "k", "deleted": true }))),
        &obj(json!({ "id": "x", "publicKey": "k", "deleted": true })),
    );
    assert_eq!(kept.get("deleted"), Some(&json!(true)), "kept while sent");
}

#[test]
fn a_deleted_account_is_never_in_a_call_and_an_old_style_deletion_is_no_key_change() {
    let w = world();
    let sig = offer(&w.alice, &w.alice, &w.bob, REAL);
    let old_style =
        obj(json!({ "id": "ua", "username": "deleted-1", "publicKey": "", "signPublicKey": null, "deleted": true }));
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    b.update(&old_style);
    let u = b.user("ua");
    assert!(!b.km.key_changed(&u, b.now));
    assert!(b.warnings.is_empty());
    assert_eq!(
        b.sign_keys_for(&u, true, 0.0),
        vec![w.alice.sign_public_key.clone()],
        "her pinned key still checks what she wrote"
    );
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &sig), Err("deleted"));
    let mut n = bob_device(&w);
    n.update(&old_style);
    assert_eq!(n.check_sdp(ROOM, "ua", "offer", REAL, &sig), Err("deleted"));
    assert!(n.warnings.is_empty());
    let mut c = bob_device(&w);
    c.update(&w.alice.rec());
    c.update(&w.alice.rec_with(json!({ "deleted": true })));
    assert!(!c.km.key_changed(&c.user("ua"), c.now));
    assert_eq!(c.check_sdp(ROOM, "ua", "offer", REAL, &sig), Err("deleted"));
    let mut d = bob_device(&w);
    d.update(&w.alice.rec());
    d.update(&obj(json!({ "id": "ua", "username": "deleted-2", "publicKey": "", "signPublicKey": w.evil.sign_public_key, "deleted": true })));
    assert!(d.km.key_changed(&d.user("ua"), d.now), "a signing key without an identity key is no real deletion");
}

#[test]
fn swapped_keys_are_refused_as_a_key_change() {
    let w = world();
    let cases: Vec<(&str, serde_json::Map<String, serde_json::Value>, &str, &P)> = vec![
        ("signing key swapped", w.alice.rec_with(json!({ "signPublicKey": w.evil.sign_public_key })), EVIL, &w.evil),
        ("both keys swapped", w.evil.rec(), EVIL, &w.evil),
        (
            "identity key swapped, honest offer",
            w.alice.rec_with(json!({ "publicKey": w.evil.public_key })),
            REAL,
            &w.alice,
        ),
        ("signing key taken away", w.alice.rec_with(json!({ "signPublicKey": null })), REAL, &w.alice),
        ("signing key emptied", w.alice.rec_with(json!({ "signPublicKey": "" })), REAL, &w.alice),
    ];
    for (label, served, sdp, signer) in cases {
        let mut b = bob_device(&w);
        b.update(&w.alice.rec());
        b.update(&served);
        assert_eq!(
            b.check_sdp(ROOM, "ua", "offer", sdp, &offer(signer, &w.alice, &w.bob, sdp)),
            Err("key-changed"),
            "{label}"
        );
        assert_eq!(b.warnings, vec!["ua".to_owned()], "{label}");
        assert_eq!(
            b.pin("ua"),
            Some((w.alice.public_key.clone(), Some(w.alice.sign_public_key.clone()), false)),
            "{label}"
        );
        b.update(&w.alice.rec());
        assert_eq!(
            b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)),
            Ok(()),
            "{label}: honest again"
        );
    }
}

#[test]
fn a_genuine_key_change_waits_until_accepted_then_the_new_key_works_and_the_old_doesnt() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    b.update(&w.alice2.rec());
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice2, &w.alice, &w.bob, REAL)), Err("key-changed"));
    assert_eq!(b.warnings, vec!["ua".to_owned()]);
    assert!(b.km.accept_keys(&b.user("ua"), b.now));
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice2, &w.alice, &w.bob, REAL)), Ok(()));
    assert!(
        b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)).is_err(),
        "the old key no longer counts"
    );
}

#[test]
fn a_foreign_key_claiming_to_be_alice_is_refused() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    b.update(&w.carol.rec());
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)), Err("bad-signature"));
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.carol, &w.alice, &w.bob, EVIL)), Err("bad-signature"));
    assert!(b.warnings.is_empty());
}

#[test]
fn stripped_swapped_and_misdirected_signatures_are_refused() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    let sig = offer(&w.alice, &w.alice, &w.bob, REAL);
    let no = Err("bad-signature");
    assert_eq!(
        b.km.check_sdp(ROOM, "ua", "offer", Some(REAL), "", b.now, &mut b.dir).map_err(|e| e.why()),
        no,
        "no signature"
    );
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, "AAAA"), no, "garbage");
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", EVIL, &sig), no, "fingerprint swapped");
    assert_eq!(b.check_sdp(ROOM, "ua", "answer", REAL, &sig), no, "relabelled as an answer");
    assert_eq!(b.check_sdp("room-2", "ua", "offer", REAL, &sig), no, "replayed into another room");
    assert_eq!(
        b.check_sdp(ROOM, "ua", "offer", REAL, &w.alice.sdp_sig(ROOM, "ua", "uc", "offer", REAL)),
        no,
        "for another recipient"
    );
    assert_eq!(
        b.km.check_sdp(ROOM, "ua", "offer", None, &sig, b.now, &mut b.dir).map_err(|e| e.why()),
        no,
        "not an SDP"
    );
    assert_eq!(
        b.check_sdp(ROOM, "ub", "offer", REAL, &w.bob.sdp_sig(ROOM, "ub", "ub", "offer", REAL)),
        no,
        "from this account"
    );
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &sig), Ok(()), "the genuine one still works");
}

#[test]
fn the_check_uses_the_pinned_signing_key() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&w.alice.rec());
    // A record without the field (set directly, as the JS test does with S.users).
    b.km.user_update(&obj(json!({ "id": "ua", "username": "ua", "publicKey": w.alice.public_key })));
    let mut r = b.reload();
    r.km.user_update(&obj(json!({ "id": "ua", "username": "ua", "publicKey": w.alice.public_key })));
    assert_eq!(r.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)), Ok(()));
    assert!(r.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)).is_err());
}

#[test]
fn pinned_before_they_had_a_signing_key() {
    let w = world();
    let mut b = bob_device(&w);
    b.update(&w.alice.rec_with(json!({ "signPublicKey": null })));
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)), Err("no-key"));
    b.update(&w.alice.rec());
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)), Ok(()));
    assert_eq!(b.pin("ua"), Some((w.alice.public_key.clone(), Some(w.alice.sign_public_key.clone()), false)));
    b.update(&w.alice.rec_with(json!({ "signPublicKey": w.evil.sign_public_key })));
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)), Err("key-changed"));
    // Verified while she had none: a signing key appearing is a change to verify again.
    let mut c = bob_device(&w);
    c.update(&w.alice.rec_with(json!({ "signPublicKey": null })));
    assert!(c.km.accept_keys(&c.user("ua"), c.now));
    c.update(&w.alice.rec_with(json!({ "signPublicKey": w.evil.sign_public_key })));
    assert_eq!(c.check_sdp(ROOM, "ua", "offer", EVIL, &offer(&w.evil, &w.alice, &w.bob, EVIL)), Err("key-changed"));
    assert_eq!(c.warnings, vec!["ua".to_owned()]);
    assert_eq!(c.pin("ua").unwrap().1, None, "not adopted");
    c.update(&w.alice.rec());
    assert!(c.km.key_changed(&c.user("ua"), c.now));
    assert!(c.km.accept_keys(&c.user("ua"), c.now));
    assert_eq!(c.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)), Ok(()));
    assert_eq!(c.pin("ua"), Some((w.alice.public_key.clone(), Some(w.alice.sign_public_key.clone()), true)));
}

#[test]
fn keys_that_cant_be_loaded_refuse_the_handshake() {
    let w = world();
    let mut b = bob_device(&w);
    assert_eq!(b.check_sdp(ROOM, "ua", "offer", REAL, &offer(&w.alice, &w.alice, &w.bob, REAL)), Err("lookup-failed"));
}

#[test]
fn the_member_list_check_pins_gives_the_same_answer_as_check_pin() {
    let w = world();
    let variants = vec![
        w.alice.rec(),
        w.alice.rec_with(json!({ "publicKey": null, "signPublicKey": w.evil.sign_public_key })),
        w.alice.rec_with(json!({ "publicKey": "", "deleted": true, "signPublicKey": null })),
        w.alice.rec_with(json!({ "publicKey": "", "deleted": true })),
        w.alice.rec_with(json!({ "signPublicKey": null })),
        w.alice.rec_with(json!({ "signPublicKey": w.evil.sign_public_key })),
        w.alice2.rec(),
        obj(json!({ "id": "ua", "username": "ua" })),
        obj(json!({ "id": "ua", "username": "ua", "signPublicKey": w.evil.sign_public_key })),
        obj(json!({ "id": "ua", "username": "ua", "signPublicKey": null })),
        obj(json!({ "id": "ua", "deleted": true })),
    ];
    for v in variants {
        let mut b = bob_device(&w);
        b.update(&w.alice.rec());
        let bulk = b.km.keys_changed(std::slice::from_ref(&v), b.now).contains("ua");
        let mut b2 = bob_device(&w);
        b2.update(&w.alice.rec());
        assert_eq!(bulk, b2.km.key_changed(&v, b2.now), "{v:?}");
    }
}

#[test]
fn only_a_call_this_device_knows_connects() {
    // Ported from 'only a call this device knows rings, is joined or connects' and 'engine: a 1-to-1 call connects only
    // with the person this device has the DM as being with' (secure.js callRoom, callPeer, mayCall, dmForCall).
    let w = world();
    let mut b = bob_device(&w);
    b.km.set_dms(vec![cindrly_keys::Dm { id: "d1".into(), user_id: Some("ua".into()) }]);
    assert!(b.km.may_call(ROOM, "ua"), "a voice channel of one of its servers");
    assert!(!b.km.may_call("t1", "ua"), "a text channel is no call");
    assert!(!b.km.may_call("made-up", "ua"), "a room the server makes up");
    assert!(b.km.may_call("dm:d1", "ua"));
    assert!(!b.km.may_call("dm:d1", "uc"), "only with the person the DM is with");
    assert!(!b.km.may_call("dm:d2", "ua"), "a DM this device doesn't have");
    // The server now names someone else for the DM: no call, and not with them either.
    b.km.set_dms(vec![cindrly_keys::Dm { id: "d1".into(), user_id: Some("uc".into()) }]);
    assert!(!b.km.may_call("dm:d1", "uc"));
    assert!(!b.km.may_call("dm:d1", "ua"));
    // A ring for a DM not loaded yet: only the conversation the server names exactly, with exactly that person.
    let d3 = cindrly_keys::Dm { id: "d3".into(), user_id: Some("ua".into()) };
    assert!(b.km.dm_for_call("dm:d3", "ua", &d3).is_ok());
    assert!(b.km.dm_for_call("dm:d4", "ua", &d3).is_err(), "another conversation");
    let d5 = cindrly_keys::Dm { id: "d5".into(), user_id: Some("uc".into()) };
    assert!(b.km.dm_for_call("dm:d5", "ua", &d5).is_err(), "with someone else");
}
