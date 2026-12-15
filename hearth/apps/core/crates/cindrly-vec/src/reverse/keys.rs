//! The M2 exit criterion, Rust side: the Rust key manager (cindrly-keys) rotates a server's key after a member is
//! kicked, as the member the server named to do it. Each case: four members (bob, alice, carol from the M1 fixture
//! people, and a fresh dave with no post-quantum key), alice made epoch 1, one of the others is kicked; bob's
//! KeyManager takes the key state, decides on the rotation and makes it (epoch 2, wrapped for every remaining member:
//! w2 for those with a post-quantum key, w1 for dave, all signed by bob), and writes one channel message with it.
//! reverse-keys.mjs runs the web client's real secure.js as each remaining member and must take the new key as the one
//! to write with, and open and verify the message.

use cindrly_crypto::group::{self, public_key_b64, PqKeyPair, PqPublicKey, Wrap};
use cindrly_crypto::sign::{sign_pq_key, sign_public_key_b64};
use cindrly_crypto::{channel, unb64};
use cindrly_keys::own::DeviceAccounts;
use cindrly_keys::pins::PqKeyRecord;
use cindrly_keys::records::Json;
use cindrly_keys::state::ServerKeyState;
use cindrly_keys::{Action, KeyManager, MapDirectory, Server, Step};
use p256::ecdsa::SigningKey;
use p256::pkcs8::{DecodePrivateKey, EncodePrivateKey};
use p256::SecretKey;
use rand_core::{OsRng, RngCore};
use serde_json::{json, Value};
use std::collections::BTreeMap;

struct Person {
    id: String,
    secret: SecretKey,
    public_key: String,
    sign_key: SigningKey,
    sign_public_key: String,
    pq: Option<(PqKeyPair, [u8; 64])>,
}

impl Person {
    fn pq_pub(&self) -> Option<PqPublicKey> {
        self.pq.as_ref().map(|(k, _)| k.public_key().clone())
    }
    /// The server's record of them (what GET /users/:id answers).
    fn record(&self) -> Json {
        let mut r = json!({ "id": self.id, "username": self.id, "publicKey": self.public_key, "signPublicKey": self.sign_public_key });
        if let Some(pk) = self.pq_pub() {
            r["pq"] = json!(pk.fingerprint());
        }
        r.as_object().cloned().unwrap()
    }
    /// Their own record as their app holds it (S.me): with the post-quantum key they published, signed by them.
    fn me(&self) -> Json {
        let mut r = self.record();
        if let Some(pk) = self.pq_pub() {
            let pq = pk.to_b64();
            r.insert("pqSig".into(), json!(sign_pq_key(&self.sign_key, &self.id, &self.public_key, &pq)));
            r.insert("pqPublicKey".into(), json!(pq));
        }
        r
    }
    fn pq_record(&self) -> Option<PqKeyRecord> {
        let pq = self.pq_pub()?.to_b64();
        Some(PqKeyRecord {
            public_key: Some(self.public_key.clone()),
            pq_sig: Some(sign_pq_key(&self.sign_key, &self.id, &self.public_key, &pq)),
            pq_public_key: Some(pq),
        })
    }
    fn private(&self) -> Value {
        json!({
            "id": self.id,
            "pkcs8": cindrly_crypto::b64(self.secret.to_pkcs8_der().expect("PKCS#8").as_bytes()),
            "signPkcs8": cindrly_crypto::b64(self.sign_key.to_pkcs8_der().expect("PKCS#8").as_bytes()),
            "publicKey": self.public_key,
            "signPublicKey": self.sign_public_key,
            "pqSeed": self.pq.as_ref().map(|(_, s)| cindrly_crypto::b64(s)),
        })
    }
}

fn fixture(v: &Value) -> Person {
    let s = |k: &str| v[k].as_str().unwrap();
    let secret = SecretKey::from_pkcs8_der(&unb64(s("pkcs8")).unwrap()).unwrap();
    let sign_key = SigningKey::from_pkcs8_der(&unb64(s("signPkcs8")).unwrap()).unwrap();
    let seed: [u8; 64] = unb64(s("pqSeed")).unwrap().try_into().unwrap();
    Person {
        id: s("id").into(),
        public_key: public_key_b64(&secret.public_key()),
        sign_public_key: sign_public_key_b64(&sign_key),
        secret,
        sign_key,
        pq: Some((PqKeyPair::from_seed(&seed), seed)),
    }
}

fn fresh(id: &str) -> Person {
    let secret = SecretKey::random(&mut OsRng);
    let sign_key = SigningKey::random(&mut OsRng);
    Person {
        id: id.into(),
        public_key: public_key_b64(&secret.public_key()),
        sign_public_key: sign_public_key_b64(&sign_key),
        secret,
        sign_key,
        pq: None,
    }
}

pub fn make(n: usize) -> Vec<Value> {
    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../vectors/out/group.json");
    let g: Value = serde_json::from_str(&std::fs::read_to_string(path).expect("vectors/out/group.json")).unwrap();
    let bob = fixture(&g["people"]["bob"]);
    let alice = fixture(&g["people"]["alice"]);
    let carol = fixture(&g["people"]["carol"]);
    let now = 1_800_000_000_000.0;
    (0..n)
        .map(|i| {
            let dave = fresh("dave");
            let others = [&alice, &carol, &dave];
            let kicked = others[(OsRng.next_u32() % 3) as usize];
            let remaining: Vec<&Person> =
                [&bob, &alice, &carol, &dave].into_iter().filter(|p| p.id != kicked.id).collect();
            let sid = format!("srv{i}");
            let channel_id = format!("chan{i}");

            // Bob's key manager, signed in on this device with his proven keys and his post-quantum seed.
            let mut km = KeyManager::new("bob", bob.secret.clone(), None);
            km.adopt_new_signing_key(&bob.me(), &bob.sign_public_key, bob.sign_key.clone(), &mut DeviceAccounts::default())
                .expect("bob's keys are his");
            km.set_me(bob.me());
            km.hold_pq_seed(bob.pq.as_ref().map(|(_, s)| *s));
            km.set_servers(vec![Server {
                id: sid.clone(),
                member_ids: remaining.iter().map(|p| p.id.clone()).collect(),
                channels: BTreeMap::from([(channel_id.clone(), false)]),
            }]);
            let mut dir = MapDirectory { batch_answered: true, ..Default::default() };
            for p in [&alice, &carol, &dave] {
                km.user_update(&p.record());
                dir.users.insert(p.id.clone(), p.record());
                if let Some(r) = p.pq_record() {
                    dir.pq_keys.insert(p.id.clone(), r);
                }
            }

            // Epoch 1 came from alice, before the kick; the server now says the key must change and names bob.
            let raw1 = group::new_group_key();
            let bob_pq = bob.pq_pub();
            let w1 = group::wrap_group_key(&Wrap {
                raw: &raw1,
                server_id: &sid,
                epoch: 1,
                recipient_id: "bob",
                recipient_pub: &bob.public_key,
                recipient_pq: bob_pq.as_ref(),
                wrapper_id: "alice",
                sign_key: &alice.sign_key,
            })
            .unwrap();
            let old = json!({ "epoch": 1, "wrapped": w1, "wrapperId": "alice", "check": group::key_check(&raw1[..], &sid, 1), "createdAt": now - 60000.0 });
            let st = json!({ "serverId": sid, "keyEpoch": 1, "needsRotation": true, "keys": [old], "keyLead": "bob", "keyBackups": [], "missing": [] });
            let acts = km.apply_state(ServerKeyState::from_json(&st), now, &mut dir);
            let plan = acts
                .iter()
                .find_map(|a| match a {
                    Action::Job { steps, .. } => steps.iter().find_map(|s| match s {
                        Step::Rotate(p) => Some(p.clone()),
                        _ => None,
                    }),
                    _ => None,
                })
                .unwrap_or_else(|| panic!("bob's manager decided on no rotation: {acts:?}"));

            // The server takes it and answers with the new state; bob writes with the new key.
            let own = json!({ "epoch": plan.epoch, "wrapped": plan.wraps["bob"], "wrapperId": "bob", "check": plan.check, "createdAt": now });
            let next = json!({ "serverId": sid, "keyEpoch": plan.epoch, "needsRotation": false, "keys": [old, own], "keyLead": null, "keyBackups": [], "missing": [] });
            km.rotate_done(&sid, Some(ServerKeyState::from_json(&next)), now, &mut dir);
            let (epoch, raw) = km.current_key(&sid).expect("the new key is the one to write with");
            assert_eq!(epoch, plan.epoch);
            let text = format!("after {} left ({i})", kicked.id);
            let c2 = channel::encrypt_group(raw, &channel_id, epoch, "bob", &bob.sign_key, &json!({ "t": text }).to_string())
                .unwrap();
            let people: Vec<Value> = [&bob, &alice, &carol, &dave].iter().map(|p| p.private()).collect();
            json!({
                "serverId": sid,
                "channelId": channel_id,
                "kicked": kicked.id,
                "remaining": remaining.iter().map(|p| p.id.clone()).collect::<Vec<_>>(),
                "epoch": plan.epoch,
                "check": plan.check,
                "wraps": plan.wraps,
                "pubs": plan.pubs,
                "pqs": plan.pqs,
                "deferred": plan.deferred,
                "people": people,
                "c2": c2,
                "text": text,
                "now": now,
            })
        })
        .collect()
}
