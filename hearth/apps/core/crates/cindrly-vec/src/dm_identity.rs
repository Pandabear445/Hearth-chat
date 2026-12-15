//! Reverse harness for identity, signing, safety numbers, the recovery key and DMs: the Rust core makes everything
//! with fresh random keys, IVs and signatures, and apps/vectors/reverse-dm-identity.mjs opens and checks it all with
//! the real e2ee.js. Random signatures and ephemeral keys make this the only real proof for those (plan section 4.3).
//! Usage: cindrly-vec dm-identity <cases> <out.json>

use cindrly_crypto::{b64, dm, identity, keys, recovery, safety, sign};
use rand_core::{OsRng, RngCore};
use serde_json::{json, Value};

fn rand_bytes<const N: usize>() -> [u8; N] {
    let mut b = [0u8; N];
    OsRng.fill_bytes(&mut b);
    b
}

/// A payload of random length (across the 256-byte and 1 KiB padding steps) with some non-ASCII text in it.
fn payload(i: usize) -> String {
    let n = (OsRng.next_u32() % 6000) as usize;
    let words = ["hé", "🔥", "ＷＩＤＥ", "\"q\"", "\\", "\n", "plain", "ü"];
    let mut t = String::new();
    while t.len() < n {
        t.push_str(words[(OsRng.next_u32() as usize) % words.len()]);
    }
    json!({ "t": t, "i": i, "ts": 1_765_700_000_000u64 + i as u64 }).to_string()
}

struct Person {
    id: String,
    wrap_key: [u8; 32],
    made: identity::NewIdentity,
    pq: dm::PqKeyPair,
    signing: sign::NewSigningKey,
}

fn person(id: &str) -> Person {
    let wrap_key = rand_bytes::<32>();
    let made = identity::create_identity(&wrap_key);
    let pq = dm::pq_key_pair(made.identity.pq_seed.as_ref().expect("new identities have a seed"));
    let signing = sign::create_signing_key(&made.identity.secret, &made.identity.public_key_b64).expect("own key");
    Person { id: id.to_string(), wrap_key, made, pq, signing }
}

fn person_json(p: &Person) -> Value {
    json!({
        "id": p.id,
        "wrapKey": b64(&p.wrap_key),
        "encPrivateKey": p.made.enc_private_key,
        "publicKey": p.made.identity.public_key_b64,
        "pqSeed": b64(p.made.identity.pq_seed.as_deref().unwrap()),
        "pqPublicKey": p.pq.public_key().to_b64(),
        "signPublicKey": p.signing.sign_public_key,
        "encSignPrivateKey": p.signing.enc_sign_private_key,
    })
}

fn one_case(i: usize) -> Value {
    let alice = person("u_alice");
    let bob = person("u_bob");
    let a = &alice.made.identity;
    let dm_id = format!("dm_{i}");

    // A pre-1.40 envelope (no seed), then Rust adds a seed to it.
    let legacy_id =
        keys::Identity { secret: a.secret.clone(), public_key_b64: a.public_key_b64.clone(), pq_seed: None };
    let legacy = identity::seal_identity(&alice.wrap_key, &legacy_id).unwrap();
    let upgraded = identity::add_pq_to_envelope(&alice.wrap_key, &legacy, false, None).unwrap();
    // Rewrapped under a new key (a password change).
    let new_wrap = rand_bytes::<32>();
    let rewrapped = identity::rewrap_private_key(&alice.wrap_key, &new_wrap, &alice.made.enc_private_key).unwrap();
    // The recovery key, as settings.js makes it.
    let rec = recovery::create_recovery(&alice.wrap_key, &alice.made.enc_private_key).unwrap();
    // Signatures.
    let text = format!("hearth-own-key|u_alice|{}|é🔥", b64(&rand_bytes::<16>()));
    let sig = sign::sign(&alice.signing.signing_key, &text);
    let pq_sig =
        sign::sign_pq_key(&alice.signing.signing_key, "u_alice", &a.public_key_b64, &alice.pq.public_key().to_b64());
    // A proof for a one-off server key.
    let server = p256::SecretKey::random(&mut OsRng);
    let server_pub = identity::public_key_b64(&server.public_key());
    let nonce = b64(&rand_bytes::<12>());
    let reset_proof = identity::reset_key_proof(&a.secret, &server_pub, &nonce, "u_alice").unwrap();
    let sign_proof =
        identity::sign_key_proof(&a.secret, &server_pub, &nonce, "u_alice", &alice.signing.sign_public_key).unwrap();
    // Safety numbers and fingerprints.
    let ka =
        safety::PersonKeys { public_key: &a.public_key_b64, sign_public_key: Some(&alice.signing.sign_public_key) };
    let kb = safety::PersonKeys {
        public_key: &bob.made.identity.public_key_b64,
        sign_public_key: Some(&bob.signing.sign_public_key),
    };
    // DMs, alice -> bob.
    let p2 = payload(i);
    let d2 = dm::encrypt_d2(&a.secret, &bob.made.identity.public_key_b64, &dm_id, "u_alice", &p2).unwrap();
    let p3 = payload(i);
    let d3 = dm::encrypt_d3(&dm::D3Write {
        dm_id: &dm_id,
        author_id: "u_alice",
        my_secret: &a.secret,
        my_pub_b64: &a.public_key_b64,
        my_pq_b64: &alice.pq.public_key().to_b64(),
        peer_id: "u_bob",
        peer_pub_b64: &bob.made.identity.public_key_b64,
        peer_pq_b64: &bob.pq.public_key().to_b64(),
        payload_json: &p3,
    })
    .unwrap();
    // A photo tag and a background in the DM.
    let place = dm::DmTagPlace {
        dm_id: &dm_id,
        message_id: "m_1",
        file_index: i as u32 % 10,
        tag_id: "t_1",
        author_id: "u_alice",
    };
    let tag_json = json!({ "n": format!("Zoë {i}"), "fu": "/uploads/a.jpg" }).to_string();
    let tag = dm::encrypt_dm_tag(&a.secret, &bob.made.identity.public_key_b64, &place, &tag_json).unwrap();
    let look_json = json!({ "p": "dusk", "i": i }).to_string();
    let version = 1 + i as u32;
    let look =
        dm::encrypt_dm_look(&a.secret, &bob.made.identity.public_key_b64, &dm_id, version, "u_alice", &look_json)
            .unwrap();
    json!({
        "td1": { "fileIndex": place.file_index, "payloadJson": tag_json, "text": tag },
        "lkd1": { "version": version, "payloadJson": look_json, "text": look },
        "alice": person_json(&alice),
        "bob": person_json(&bob),
        "legacy": { "encPrivateKey": legacy, "upgraded": upgraded.enc_private_key, "pqSeed": b64(upgraded.pq_seed.as_ref()) },
        "rewrap": { "wrapKey": b64(&new_wrap), "encPrivateKey": rewrapped },
        "recovery": {
            "code": rec.code.as_str(), "salt": rec.recovery_salt,
            "encPrivateKeyRecovery": rec.enc_private_key_recovery, "fromEnvelope": rec.from_envelope,
        },
        "signature": { "text": text, "sig": sig, "pqSig": pq_sig },
        "proofs": { "serverPkcs8": b64(&identity::pkcs8_der(&server)), "serverPublicKey": server_pub, "nonce": nonce, "reset": reset_proof, "signKey": sign_proof },
        "safety": { "groups": safety::safety_number(&ka, &kb).to_vec(), "fingerprint": safety::key_fingerprint(&ka) },
        "d2": { "dmId": dm_id, "payloadJson": p2, "text": d2 },
        "d3": { "dmId": dm_id, "payloadJson": p3, "text": d3 },
    })
}

/// The reverse-harness maker (`cindrly-vec reverse dm-identity <n> <out>`, checked by reverse-dm-identity.mjs).
pub fn make(n: usize) -> Vec<Value> {
    (0..n).map(one_case).collect()
}

pub fn run(args: &[String]) {
    let cases: usize =
        args.first().and_then(|n| n.parse().ok()).expect("usage: cindrly-vec dm-identity <cases> <out.json>");
    let out = args.get(1).expect("usage: cindrly-vec dm-identity <cases> <out.json>");
    let all = make(cases);
    std::fs::write(out, serde_json::to_string(&json!({ "cases": all })).unwrap()).unwrap();
    println!("wrote {cases} cases to {out}");
}
