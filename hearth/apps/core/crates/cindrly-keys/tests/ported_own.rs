//! Ported from hearth/test/crypto-hardening.test.js: proving a start-up's record of you (secure.js proveOwnKeys) and
//! using only proven keys as yours. The parts that read app.js's source, and the server's own upload checks, stay with
//! the JS suite.

mod common;

use cindrly_crypto::sign::create_signing_key;
use cindrly_keys::own::{DeviceAccounts, OwnKeyError};
use cindrly_keys::records::Json;
use cindrly_keys::KeyManager;
use common::world::*;
use serde_json::json;

/// A start-up record of `p` (bootstrap's `me`) with its locked signing key, as the server stores them.
struct Boot {
    me: Json,
    enc: String,
    sign_public_key: String,
}

fn boot(p: &P) -> Boot {
    let k = create_signing_key(&p.secret, &p.public_key).unwrap();
    let me =
        obj(json!({ "id": p.id, "username": p.id, "publicKey": p.public_key, "signPublicKey": k.sign_public_key }));
    Boot { me, enc: k.enc_sign_private_key, sign_public_key: k.sign_public_key }
}

fn manager(p: &P) -> KeyManager {
    KeyManager::new(&p.id, p.secret.clone(), None)
}

fn with(me: &Json, extra: serde_json::Value) -> Json {
    let mut m = me.clone();
    for (k, v) in extra.as_object().unwrap() {
        m.insert(k.clone(), v.clone());
    }
    m
}

#[test]
fn a_start_up_that_lists_the_servers_keys_as_yours_is_refused_with_nothing_taken_and_only_proven_keys_are_ever_yours() {
    let (alice, x) = (P::new("ua"), P::new("ux"));
    let b = boot(&alice);
    let mut accounts = DeviceAccounts::default();
    let mut km = manager(&alice);
    let me = km.prove_own_keys(&b.me, Some(&b.enc), Some("ua"), &mut accounts).unwrap().expect("proven");
    km.set_me(me.clone());
    // Reconnecting, the server lists its own keys for Alice: both keys swapped, or the signing key alone: refused.
    for bad in [
        with(&b.me, json!({ "publicKey": x.public_key, "signPublicKey": x.sign_public_key })),
        with(&b.me, json!({ "signPublicKey": x.sign_public_key })),
    ] {
        assert_eq!(km.prove_own_keys(&bad, Some(&b.enc), Some("ua"), &mut accounts), Err(OwnKeyError::Mismatch));
    }
    assert_eq!(km.me(), &me, "the app keeps what it proved before");
    // Whatever lands in the app's records of you later, your keys are the proven ones.
    km.set_me(with(&me, json!({ "publicKey": x.public_key, "signPublicKey": x.sign_public_key })));
    km.user_update(&with(&me, json!({ "publicKey": x.public_key, "signPublicKey": x.sign_public_key })));
    assert_eq!(km.own_keys(), Some((alice.public_key.as_str(), b.sign_public_key.as_str())));
    let own = km.user_with_keys("ua", &mut cindrly_keys::NoLookups).unwrap();
    assert_eq!(
        (own["publicKey"].as_str(), own["signPublicKey"].as_str()),
        (Some(alice.public_key.as_str()), Some(b.sign_public_key.as_str()))
    );
    assert!(!km.own_keys_ok(), "and the listed ones aren't taken as yours");
}

#[test]
fn signed_in_again_under_another_id_for_the_same_keys_refused_instead_of_every_pin_starting_from_nothing() {
    let alice = P::new("ua");
    let b = boot(&alice);
    let mut accounts = DeviceAccounts::default();
    assert!(manager(&alice).prove_own_keys(&b.me, Some(&b.enc), Some("ua"), &mut accounts).unwrap().is_some());
    for id in ["xnewid", "ub"] {
        let me = with(&b.me, json!({ "id": id }));
        let mut km = KeyManager::new(id, alice.secret.clone(), None);
        assert_eq!(
            km.prove_own_keys(&me, Some(&b.enc), Some(id), &mut accounts),
            Err(OwnKeyError::OtherAccount),
            "{id}"
        );
    }
    assert!(manager(&alice).prove_own_keys(&b.me, Some(&b.enc), Some("ua"), &mut accounts).unwrap().is_some());
    // A password reset without the recovery key (new keys, the same id) is no other account.
    let a2 = alice.reset();
    let b2 = boot(&a2);
    assert!(manager(&a2).prove_own_keys(&b2.me, Some(&b2.enc), Some("ua"), &mut accounts).unwrap().is_some());
}

#[test]
fn a_key_in_any_other_spelling_is_never_yours_under_another_id() {
    let alice = P::new("ua");
    let b = boot(&alice);
    let mut accounts = DeviceAccounts::default();
    assert!(manager(&alice).prove_own_keys(&b.me, Some(&b.enc), Some("ua"), &mut accounts).unwrap().is_some());
    let respell = |k: &str| {
        vec![
            k.trim_end_matches('=').to_owned(),
            format!(" {k}"),
            format!("{k}\n"),
            k.replace('/', "_").replace('+', "-"),
        ]
    };
    for e in respell(&alice.public_key).into_iter().filter(|e| *e != alice.public_key) {
        for id in ["xnewid", "ua"] {
            let me = with(&b.me, json!({ "id": id, "publicKey": e }));
            let mut km = KeyManager::new(id, alice.secret.clone(), None);
            assert_eq!(
                km.prove_own_keys(&me, Some(&b.enc), Some(id), &mut accounts),
                Err(OwnKeyError::Mismatch),
                "{e:?} as {id}"
            );
        }
    }
    for s in respell(&b.sign_public_key).into_iter().filter(|s| *s != b.sign_public_key) {
        let me = with(&b.me, json!({ "signPublicKey": s }));
        assert_eq!(
            manager(&alice).prove_own_keys(&me, Some(&b.enc), Some("ua"), &mut accounts),
            Err(OwnKeyError::Mismatch),
            "{s:?}"
        );
    }
    assert_eq!(accounts.list, vec![(alice.public_key.clone(), "ua".to_owned())], "only the one spelling, for Alice");
}

#[test]
fn a_server_that_lists_its_own_keys_as_yours_is_refused_at_start_up() {
    // (The start-up half of 'a server that lists its own keys as yours can't plant a "self-wrapped" current key'.)
    let (alice, x) = (P::new("ua"), P::new("ux"));
    let b = boot(&alice);
    let mut accounts = DeviceAccounts::default();
    let mut km = manager(&alice);
    let signed_x = with(&b.me, json!({ "signPublicKey": x.sign_public_key }));
    assert_eq!(km.prove_own_keys(&signed_x, Some(&b.enc), Some("ua"), &mut accounts), Err(OwnKeyError::Mismatch));
    let id_x = with(&b.me, json!({ "publicKey": x.public_key }));
    assert_eq!(km.prove_own_keys(&id_x, Some(&b.enc), Some("ua"), &mut accounts), Err(OwnKeyError::Mismatch));
    // A locked signing key that isn't yours (another account's copy): refused too.
    let other = boot(&x);
    assert_eq!(km.prove_own_keys(&b.me, Some(&other.enc), Some("ua"), &mut accounts), Err(OwnKeyError::Mismatch));
    // No id, or a start-up for another account than the tab started as.
    let mut no_id = b.me.clone();
    no_id.remove("id");
    assert_eq!(km.prove_own_keys(&no_id, Some(&b.enc), None, &mut accounts), Err(OwnKeyError::OtherAccount));
    assert_eq!(km.prove_own_keys(&b.me, Some(&b.enc), Some("ub"), &mut accounts), Err(OwnKeyError::OtherAccount));
    assert!(km.own_keys().is_none(), "nothing taken");
    assert!(accounts.list.is_empty());
}

#[test]
fn a_key_pushed_or_answered_for_you_while_the_signing_key_is_being_made_never_becomes_yours() {
    let (alice, x) = (P::new("ua"), P::new("ux"));
    let mut accounts = DeviceAccounts::default();
    let mut km = manager(&alice);
    // No signing key yet: the app is told to make one.
    let me = obj(json!({ "id": "ua", "username": "ua", "publicKey": alice.public_key }));
    assert_eq!(km.prove_own_keys(&me, None, Some("ua"), &mut accounts), Ok(None));
    let k = create_signing_key(&alice.secret, &alice.public_key).unwrap();
    // The server pushes its own identity key for you meanwhile: the new key is never adopted for it.
    let pushed = with(&me, json!({ "publicKey": x.public_key }));
    assert_eq!(
        km.adopt_new_signing_key(&pushed, &k.sign_public_key, k.signing_key.clone(), &mut accounts),
        Err(OwnKeyError::Mismatch)
    );
    // Nor under the server's signing public key.
    assert_eq!(
        km.adopt_new_signing_key(&me, &x.sign_public_key, k.signing_key.clone(), &mut accounts),
        Err(OwnKeyError::Mismatch)
    );
    // The key made here, for your real identity key, is the one taken.
    let mine = km.adopt_new_signing_key(&me, &k.sign_public_key, k.signing_key, &mut accounts).unwrap();
    assert_eq!(
        (mine["publicKey"].as_str(), mine["signPublicKey"].as_str()),
        (Some(alice.public_key.as_str()), Some(k.sign_public_key.as_str()))
    );
    assert_eq!(km.own_keys(), Some((alice.public_key.as_str(), k.sign_public_key.as_str())));
}
