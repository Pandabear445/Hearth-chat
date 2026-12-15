//! Round-trip harness between the web client's real e2ee.js and Rust (apps/vectors/roundtrip.sh runs it).
//!
//! It started as the native-apps spike. The account keys and the identity envelope come from cindrly-crypto; the
//! other formats are still the spike's own code here, and move into cindrly-crypto in milestone M1, one by one, with
//! fixed vectors. It checks that Rust can
//! (1) derive authKey/wrapKey from a password (Argon2id 64 MiB / t=3 / p=1 -> HKDF-SHA256),
//! (2) open the identity envelope ('H''Q'0x01 | len | PKCS#8 | 64-byte ML-KEM seed),
//! (3) decrypt d2 and d3 (ML-KEM-768 + P-256 hybrid) DMs made by the JS,
//! (4) unwrap w1 and w2 (ML-KEM-768 hybrid) group keys made by the JS, verifying the ECDSA signature,
//! (5) decrypt a c2 channel message and check its signature,
//! and then the reverse direction: produce d3 / w2 / c2 in Rust for the JS to open (verify.mjs).
//! Usage: cindrly-vec <from-e2ee.json> <for-e2ee.json>

mod dm_identity;

use aes_gcm::{
    aead::{Aead, KeyInit, Payload},
    Aes256Gcm, Nonce,
};
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use hkdf::Hkdf;
use kem::{Decapsulate, Encapsulate};
use ml_kem::{EncodedSizeUser, KemCore, MlKem768, B32};
use p256::{
    ecdsa::{
        signature::{Signer, Verifier},
        Signature, SigningKey, VerifyingKey,
    },
    pkcs8::{DecodePublicKey, EncodePublicKey},
    PublicKey, SecretKey,
};
use rand_core::{OsRng, RngCore};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

mod reverse;

type MlDk = <MlKem768 as KemCore>::DecapsulationKey;
type MlEk = <MlKem768 as KemCore>::EncapsulationKey;

fn unb64(s: &str) -> Vec<u8> {
    B64.decode(s).expect("base64")
}
fn b64(b: &[u8]) -> String {
    B64.encode(b)
}
fn s<'a>(v: &'a Value, k: &str) -> &'a str {
    v[k].as_str().unwrap_or_else(|| panic!("missing {k}"))
}
fn sha256(b: &[u8]) -> Vec<u8> {
    Sha256::digest(b).to_vec()
}
fn rand(n: usize) -> Vec<u8> {
    let mut v = vec![0u8; n];
    OsRng.fill_bytes(&mut v);
    v
}

fn hkdf32(ikm: &[u8], salt: &[u8], info: &[u8]) -> [u8; 32] {
    let mut out = [0u8; 32];
    Hkdf::<Sha256>::new(Some(salt), ikm).expand(info, &mut out).unwrap();
    out
}
fn aes_dec(key: &[u8], iv: &[u8], ct: &[u8], aad: Option<&str>) -> Result<Vec<u8>, String> {
    let c = Aes256Gcm::new_from_slice(key).unwrap();
    c.decrypt(Nonce::from_slice(iv), Payload { msg: ct, aad: aad.map(|a| a.as_bytes()).unwrap_or(b"") })
        .map_err(|_| "AES-GCM auth failed".to_string())
}
fn aes_enc(key: &[u8], iv: &[u8], pt: &[u8], aad: &str) -> Vec<u8> {
    Aes256Gcm::new_from_slice(key)
        .unwrap()
        .encrypt(Nonce::from_slice(iv), Payload { msg: pt, aad: aad.as_bytes() })
        .unwrap()
}
/// e2ee.js padded(): JSON, then spaces up to a 256-byte step (1 KiB above 4 KiB).
fn padded(payload: &Value) -> Vec<u8> {
    let mut b = serde_json::to_vec(payload).unwrap();
    let n = b.len();
    let step = if n < 4096 { 256 } else { 1024 };
    b.resize((n + 1).div_ceil(step) * step, b' ');
    b
}
fn parse_payload(b: &[u8]) -> Value {
    serde_json::from_slice(b).expect("payload json")
}

// ---------------------------------------------------------------- (1) password -> keys (cindrly-crypto)
struct Keys {
    auth_key_hex: String,
    wrap_key: [u8; 32],
}
fn derive_keys(password: &str, salt_b64: &str) -> Keys {
    let k = cindrly_crypto::kdf::derive_argon2id(password, salt_b64).expect("argon2id");
    Keys { auth_key_hex: k.auth_key_hex.to_string(), wrap_key: *k.wrap_key }
}

// ---------------------------------------------------------------- identity envelope (cindrly-crypto)
struct Identity {
    sk: SecretKey,
    pub_b64: String,
    pq_seed: Option<Vec<u8>>,
}
fn unwrap_identity(wrap_key: &[u8; 32], enc_private_key: &str) -> Identity {
    let id = cindrly_crypto::keys::open_identity(wrap_key, enc_private_key).expect("envelope opens with wrapKey");
    Identity {
        sk: id.secret.clone(),
        pub_b64: id.public_key_b64.clone(),
        pq_seed: id.pq_seed.as_ref().map(|s| s.to_vec()),
    }
}
/// FIPS 203 ML-KEM.KeyGen_internal(d = seed[0..32], z = seed[32..64]), as noble's ml_kem768.keygen(seed).
fn pq_keypair(seed: &[u8]) -> (MlDk, MlEk) {
    let d = B32::try_from(&seed[..32]).unwrap();
    let z = B32::try_from(&seed[32..64]).unwrap();
    MlKem768::generate_deterministic(&d, &z)
}

// ---------------------------------------------------------------- primitives shared with e2ee.js
fn spki_pub(b64key: &str) -> PublicKey {
    PublicKey::from_public_key_der(&unb64(b64key)).expect("SPKI")
}
fn dh(sk: &SecretKey, pub_b64: &str) -> Vec<u8> {
    p256::ecdh::diffie_hellman(sk.to_nonzero_scalar(), spki_pub(pub_b64).as_affine()).raw_secret_bytes().to_vec()
}
fn framed(parts: &[&[u8]]) -> Vec<u8> {
    let mut o = vec![];
    for p in parts {
        o.extend_from_slice(&(p.len() as u32).to_be_bytes());
        o.extend_from_slice(p);
    }
    o
}
fn hybrid_key(label: &str, ctx: &str, kem_ss: &[u8], dhs: &[Vec<u8>], transcript: &[&[u8]]) -> [u8; 32] {
    let mut sb = format!("{label}|{ctx}|").into_bytes();
    sb.extend(framed(transcript));
    let salt = sha256(&sb);
    let mut ikm = kem_ss.to_vec();
    for d in dhs {
        ikm.extend_from_slice(d);
    }
    hkdf32(&ikm, &salt, format!("{label}|{ctx}").as_bytes())
}
fn verify_sig(sign_pub_b64: &str, text: &str, sig_b64: &str) -> bool {
    let vk = VerifyingKey::from_public_key_der(&unb64(sign_pub_b64)).unwrap();
    let Ok(sig) = Signature::from_slice(&unb64(sig_b64)) else { return false };
    vk.verify(text.as_bytes(), &sig).is_ok()
}
fn sign(sk: &SigningKey, text: &str) -> String {
    let s: Signature = sk.sign(text.as_bytes());
    b64(&s.to_bytes())
}
fn decap(dk: &MlDk, ct: &[u8]) -> Vec<u8> {
    let c = ml_kem::Ciphertext::<MlKem768>::try_from(ct).expect("ct size");
    dk.decapsulate(&c).unwrap().to_vec()
}
fn encap(pk_bytes: &[u8]) -> (Vec<u8>, Vec<u8>) {
    let ek = MlEk::from_bytes(&ml_kem::Encoded::<MlEk>::try_from(pk_bytes).unwrap());
    let (ct, ss) = ek.encapsulate(&mut OsRng).unwrap();
    (ct.to_vec(), ss.to_vec())
}

// ---------------------------------------------------------------- DMs
fn decrypt_d2(me: &Identity, their_pub: &str, dm_id: &str, author_id: &str, text: &str) -> Result<Value, String> {
    let p: Vec<&str> = text.split(':').collect();
    if p[0] != "d2" {
        return Err("format".into());
    }
    let key = hkdf32(&dh(&me.sk, their_pub), &unb64(p[1]), format!("hearth-dm-v2|{dm_id}").as_bytes());
    Ok(parse_payload(&aes_dec(&key, &unb64(p[2]), &unb64(p[3]), Some(&format!("hearth-d2|{dm_id}|{author_id}")))?))
}
fn d3_ctx(dm: &str, author: &str, recipient: &str, h: &str) -> String {
    format!("hearth-d3|{dm}|{author}|{recipient}|{h}")
}
fn d3_key(raw: &[u8], dm: &str, author: &str) -> [u8; 32] {
    hkdf32(raw, b"hearth-d3-msg", format!("hearth-d3-msg|{dm}|{author}").as_bytes())
}
#[allow(clippy::too_many_arguments)]
fn decrypt_d3(
    me: &Identity,
    my_id: &str,
    my_dk: &MlDk,
    my_pq_pub: &[u8],
    author_pub: &str,
    dm_id: &str,
    author_id: &str,
    text: &str,
) -> Result<Value, String> {
    let p: Vec<&str> = text.split(':').collect();
    if p.len() != 8 || p[0] != "d3" {
        return Err("format".into());
    }
    let mine = author_id == my_id;
    let kct = unb64(if mine { p[4] } else { p[2] });
    let w = unb64(if mine { p[5] } else { p[3] });
    let (iv, ct) = (unb64(p[6]), unb64(p[7]));
    let h = b64(&sha256(&[iv.clone(), ct.clone()].concat()));
    let ctx = d3_ctx(dm_id, author_id, my_id, &h);
    let ss = decap(my_dk, &kct);
    let dhs = vec![dh(&me.sk, p[1]), dh(&me.sk, author_pub)];
    let key = hybrid_key(
        "hearth-d3",
        &ctx,
        &ss,
        &dhs,
        &[&unb64(p[1]), &kct, &unb64(&me.pub_b64), &unb64(author_pub), my_pq_pub],
    );
    let raw = aes_dec(&key, &w[..12], &w[12..], Some(&ctx))?;
    Ok(parse_payload(&aes_dec(
        &d3_key(&raw, dm_id, author_id),
        &iv,
        &ct,
        Some(&format!("hearth-d3|{dm_id}|{author_id}")),
    )?))
}
fn d3_wrap(
    raw: &[u8],
    eph: &SecretKey,
    eph_pub: &str,
    ctx: &str,
    rpub: &str,
    rpq: &[u8],
    author: &Identity,
) -> [String; 2] {
    let (kct, ss) = encap(rpq);
    let dhs = vec![dh(eph, rpub), dh(&author.sk, rpub)];
    let key =
        hybrid_key("hearth-d3", ctx, &ss, &dhs, &[&unb64(eph_pub), &kct, &unb64(rpub), &unb64(&author.pub_b64), rpq]);
    let iv = rand(12);
    [b64(&kct), b64(&[iv.clone(), aes_enc(&key, &iv, raw, ctx)].concat())]
}
#[allow(clippy::too_many_arguments)]
fn encrypt_d3(
    me: &Identity,
    my_id: &str,
    my_pq: &[u8],
    peer_id: &str,
    peer_pub: &str,
    peer_pq: &[u8],
    dm_id: &str,
    payload: &Value,
) -> String {
    let raw = rand(32);
    let iv = rand(12);
    let ct = aes_enc(&d3_key(&raw, dm_id, my_id), &iv, &padded(payload), &format!("hearth-d3|{dm_id}|{my_id}"));
    let h = b64(&sha256(&[iv.clone(), ct.clone()].concat()));
    let eph = SecretKey::random(&mut OsRng);
    let eph_pub = b64(eph.public_key().to_public_key_der().unwrap().as_bytes());
    let to_peer = d3_wrap(&raw, &eph, &eph_pub, &d3_ctx(dm_id, my_id, peer_id, &h), peer_pub, peer_pq, me);
    let to_me = d3_wrap(&raw, &eph, &eph_pub, &d3_ctx(dm_id, my_id, my_id, &h), &me.pub_b64, my_pq, me);
    [
        "d3".into(),
        eph_pub,
        to_peer[0].clone(),
        to_peer[1].clone(),
        to_me[0].clone(),
        to_me[1].clone(),
        b64(&iv),
        b64(&ct),
    ]
    .join(":")
}

// ---------------------------------------------------------------- group keys and channel messages
fn unwrap_w1(
    me: &Identity,
    my_id: &str,
    server: &str,
    epoch: &str,
    wrapper_id: &str,
    wrapper_sign_pub: &str,
    w: &str,
) -> Result<Vec<u8>, String> {
    let p: Vec<&str> = w.split(':').collect();
    let ctx = format!("hearth-gk|{server}|{epoch}|{my_id}|{wrapper_id}");
    if !verify_sig(wrapper_sign_pub, &format!("{ctx}|{}:{}:{}", p[1], p[2], p[3]), p[4]) {
        return Err("w1 signature".into());
    }
    let eph = unb64(p[1]);
    let key = hkdf32(&dh(&me.sk, p[1]), &eph[eph.len() - 32..], ctx.as_bytes());
    aes_dec(&key, &unb64(p[2]), &unb64(p[3]), Some(&ctx))
}
#[allow(clippy::too_many_arguments)]
fn unwrap_w2(
    me: &Identity,
    my_id: &str,
    my_dk: &MlDk,
    my_pq_pub: &[u8],
    server: &str,
    epoch: &str,
    wrapper_id: &str,
    wrapper_sign_pub: &str,
    w: &str,
) -> Result<Vec<u8>, String> {
    let p: Vec<&str> = w.split(':').collect();
    if p.len() != 6 || p[0] != "w2" {
        return Err("format".into());
    }
    let ctx = format!("hearth-gk2|{server}|{epoch}|{my_id}|{wrapper_id}");
    if !verify_sig(wrapper_sign_pub, &format!("{ctx}|{}:{}:{}:{}", p[1], p[2], p[3], p[4]), p[5]) {
        return Err("w2 signature".into());
    }
    let kct = unb64(p[2]);
    let ss = decap(my_dk, &kct);
    let key =
        hybrid_key("hearth-gk2", &ctx, &ss, &[dh(&me.sk, p[1])], &[&unb64(p[1]), &kct, &unb64(&me.pub_b64), my_pq_pub]);
    let raw = aes_dec(&key, &unb64(p[3]), &unb64(p[4]), Some(&ctx))?;
    if raw.len() != 32 {
        return Err("len".into());
    }
    Ok(raw)
}
#[allow(clippy::too_many_arguments)]
fn wrap_w2(
    raw: &[u8],
    server: &str,
    epoch: u64,
    rid: &str,
    rpub: &str,
    rpq: &[u8],
    wrapper_id: &str,
    sk: &SigningKey,
) -> String {
    let eph = SecretKey::random(&mut OsRng);
    let eph_pub = b64(eph.public_key().to_public_key_der().unwrap().as_bytes());
    let (kct, ss) = encap(rpq);
    let ctx = format!("hearth-gk2|{server}|{epoch}|{rid}|{wrapper_id}");
    let key = hybrid_key("hearth-gk2", &ctx, &ss, &[dh(&eph, rpub)], &[&unb64(&eph_pub), &kct, &unb64(rpub), rpq]);
    let iv = rand(12);
    let body = format!("{eph_pub}:{}:{}:{}", b64(&kct), b64(&iv), b64(&aes_enc(&key, &iv, raw, &ctx)));
    let sig = sign(sk, &format!("{ctx}|{body}"));
    format!("w2:{body}:{sig}")
}
fn key_check(raw: &[u8], server: &str, epoch: &str) -> String {
    let mut b = format!("hearth-key-check|{server}|{epoch}|").into_bytes();
    b.extend_from_slice(raw);
    b64(&sha256(&b)[..18])
}
fn decrypt_c2(
    raw: &[u8],
    server: &str,
    channel: &str,
    author: &str,
    author_sign_pub: &str,
    text: &str,
) -> Result<(Value, bool), String> {
    let p: Vec<&str> = text.split(':').collect();
    if p[0] != "c2" {
        return Err("format".into());
    }
    let aad = format!("hearth-c2|{channel}|{}|{author}", p[1]);
    let _ = server; // the group HKDF base is the raw key itself (groupBase caches by server|epoch only)
    let key = hkdf32(raw, &unb64(p[2]), format!("hearth-msg-v2|{channel}").as_bytes());
    let payload = parse_payload(&aes_dec(&key, &unb64(p[3]), &unb64(p[4]), Some(&aad))?);
    let ok = verify_sig(author_sign_pub, &format!("{aad}|{}:{}:{}:{}", p[1], p[2], p[3], p[4]), p[5]);
    Ok((payload, ok))
}
fn encrypt_c2(raw: &[u8], channel: &str, epoch: u64, author: &str, sk: &SigningKey, payload: &Value) -> String {
    let salt = rand(32);
    let iv = rand(12);
    let aad = format!("hearth-c2|{channel}|{epoch}|{author}");
    let key = hkdf32(raw, &salt, format!("hearth-msg-v2|{channel}").as_bytes());
    let body = format!("{epoch}:{}:{}:{}", b64(&salt), b64(&iv), b64(&aes_enc(&key, &iv, &padded(payload), &aad)));
    let sig = sign(sk, &format!("{aad}|{body}"));
    format!("c2:{body}:{sig}")
}

// ---------------------------------------------------------------- run
fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.get(1).map(String::as_str) == Some("reverse") {
        std::process::exit(reverse::main(&args[2..]));
    }
    if args.get(1).map(String::as_str) == Some("dm-identity") {
        return dm_identity::run(&args[2..]);
    }
    let v: Value = serde_json::from_str(&std::fs::read_to_string(&args[1]).unwrap()).unwrap();
    let mut pass = 0;
    let mut fail = 0;
    let mut check = |name: &str, ok: bool, detail: String| {
        if ok {
            pass += 1;
            println!("PASS  {name}  {detail}");
        } else {
            fail += 1;
            println!("FAIL  {name}  {detail}");
        }
    };

    // (1) Argon2id -> authKey / wrapKey for Alice (NFKC password) and Bob
    let t = std::time::Instant::now();
    let ak = derive_keys(s(&v["kdf"], "password"), s(&v["kdf"], "salt"));
    let ms = t.elapsed().as_millis();
    check(
        "argon2id authKey (alice, NFKC password)",
        ak.auth_key_hex == s(&v["kdf"], "authKey"),
        format!("{} ({ms} ms)", ak.auth_key_hex),
    );
    let alice = unwrap_identity(&ak.wrap_key, s(&v["kdf"], "encPrivateKey"));
    check(
        "wrapKey opens JS identity envelope (alice), PKCS#8 -> same SPKI",
        alice.pub_b64 == s(&v["alice"], "publicKey"),
        alice.pub_b64[..24].to_string(),
    );
    let (_alice_dk, alice_ek) = pq_keypair(alice.pq_seed.as_ref().unwrap());
    check(
        "ML-KEM-768 keygen from 64-byte envelope seed == JS pqKeyPair (alice)",
        b64(&alice_ek.as_bytes()) == s(&v["alice"], "pqPublicKey"),
        "1184-byte ek".into(),
    );
    let bk = derive_keys(s(&v["bob"], "password"), s(&v["bob"], "salt"));
    check("argon2id authKey (bob)", bk.auth_key_hex == s(&v["bob"], "authKey"), bk.auth_key_hex.clone());
    let bob = unwrap_identity(&bk.wrap_key, s(&v["bob"], "encPrivateKey"));
    check("bob identity envelope", bob.pub_b64 == s(&v["bob"], "publicKey"), String::new());
    let (bob_dk, bob_ek) = pq_keypair(bob.pq_seed.as_ref().unwrap());
    let bob_pq = bob_ek.as_bytes().to_vec();
    check("bob ML-KEM keygen", b64(&bob_pq) == s(&v["bob"], "pqPublicKey"), String::new());
    let alice_pq = alice_ek.as_bytes().to_vec();
    let (alice_dk, _) = pq_keypair(alice.pq_seed.as_ref().unwrap());

    // (2) DMs made by JS (alice -> bob)
    let want = &v["payload"];
    let r = decrypt_d2(&bob, &alice.pub_b64, s(&v["d2"], "dmId"), s(&v["d2"], "authorId"), s(&v["d2"], "text"));
    check("decrypt JS d2 DM as recipient (bob)", r.as_ref().ok() == Some(want), format!("{r:?}"));
    let r = decrypt_d3(
        &bob,
        "u_bob",
        &bob_dk,
        &bob_pq,
        &alice.pub_b64,
        s(&v["d3"], "dmId"),
        s(&v["d3"], "authorId"),
        s(&v["d3"], "text"),
    );
    check("decrypt JS d3 (ML-KEM-768 hybrid) DM as recipient (bob)", r.as_ref().ok() == Some(want), format!("{r:?}"));
    let r = decrypt_d3(
        &alice,
        "u_alice",
        &alice_dk,
        &alice_pq,
        &alice.pub_b64,
        s(&v["d3"], "dmId"),
        s(&v["d3"], "authorId"),
        s(&v["d3"], "text"),
    );
    check("decrypt JS d3 DM as its author (alice, own-copy wrap)", r.as_ref().ok() == Some(want), String::new());
    let mut tampered = s(&v["d3"], "text").to_string();
    tampered = tampered.replacen("dm_1", "x", 0); // keep text, but change the DM id:
    let r = decrypt_d3(&bob, "u_bob", &bob_dk, &bob_pq, &alice.pub_b64, "dm_OTHER", "u_alice", &tampered);
    check("d3 refuses when moved to another DM (binding)", r.is_err(), format!("{r:?}"));

    // (3) group keys made by JS wrapGroupKey (w2 = wrapGroupKey2 with ML-KEM-768; w1 classic)
    let g = &v["group"];
    let epoch = g["epoch"].as_u64().unwrap().to_string();
    let sign_pub = s(&v["alice"], "signPublicKey");
    let raw2 = unwrap_w2(&bob, "u_bob", &bob_dk, &bob_pq, s(g, "serverId"), &epoch, "u_alice", sign_pub, s(g, "w2"));
    check(
        "unwrap JS w2 group key (ML-KEM-768 + ECDH, ECDSA sig verified)",
        raw2.as_ref().map(|r| b64(r)).ok().as_deref() == Some(s(g, "rawB64")),
        format!("{:?}", raw2.as_ref().map(|r| b64(r))),
    );
    let raw1 = unwrap_w1(&bob, "u_bob", s(g, "serverId"), &epoch, "u_alice", sign_pub, s(g, "w1"));
    check(
        "unwrap JS w1 group key (ECIES, sig verified)",
        raw1.as_ref().map(|r| b64(r)).ok().as_deref() == Some(s(g, "rawB64")),
        String::new(),
    );
    let raw = unb64(s(g, "rawB64"));
    check("keyCheck matches", key_check(&raw, s(g, "serverId"), &epoch) == s(g, "keyCheck"), String::new());
    let bad = unwrap_w2(&bob, "u_bob", &bob_dk, &bob_pq, s(g, "serverId"), "4", "u_alice", sign_pub, s(g, "w2"));
    check("w2 refuses another epoch (signature)", bad.is_err(), format!("{bad:?}"));
    let c = &g["c2"];
    let r = decrypt_c2(&raw, s(g, "serverId"), s(c, "channelId"), s(c, "authorId"), sign_pub, s(c, "text"));
    check("decrypt JS c2 channel message + verify ECDSA", matches!(&r, Ok((p, true)) if p == want), format!("{r:?}"));

    // Reverse direction: Rust produces, JS opens (verify.mjs)
    let bob_sign = SigningKey::random(&mut OsRng);
    let bob_sign_pub = b64(bob_sign.verifying_key().to_public_key_der().unwrap().as_bytes());
    let rpayload = json!({ "t": "hello from Rust — ünïcødé 🦀", "ts": 1765700001234u64 });
    let new_raw = rand(32);
    let out = json!({
        "payload": rpayload,
        "bobSignPublicKey": bob_sign_pub,
        "d3": { "dmId": "dm_1", "authorId": "u_bob", "text": encrypt_d3(&bob, "u_bob", &bob_pq, "u_alice", &alice.pub_b64, &alice_pq, "dm_1", &rpayload) },
        "group": { "serverId": "s_1", "epoch": 4, "rawB64": b64(&new_raw),
                   "w2": wrap_w2(&new_raw, "s_1", 4, "u_alice", &alice.pub_b64, &alice_pq, "u_bob", &bob_sign),
                   "c2": { "channelId": "c_1", "authorId": "u_bob", "text": encrypt_c2(&new_raw, "c_1", 4, "u_bob", &bob_sign, &rpayload) } }
    });
    std::fs::write(&args[2], serde_json::to_string_pretty(&out).unwrap()).unwrap();
    println!("wrote {}", args[2]);
    println!("RUST SUMMARY: {pass} passed, {fail} failed");
    std::process::exit(if fail == 0 { 0 } else { 1 });
}
