//! Reverse harness for group keys, channel messages and channel photo tags: Rust makes w1 and w2 group-key wraps, key
//! checks, c2 messages and tc1 tags with fresh random keys, IVs and signatures, and apps/vectors/group-verify.mjs has the real e2ee.js open
//! and check every one of them (and refuse each under another epoch, recipient or channel).
//! Usage: group-reverse <vectors/out/group.json> <out.json> [cases per format, default 200]

use base64::{engine::general_purpose::STANDARD as B64, Engine};
use cindrly_crypto::{channel, group};
use p256::{pkcs8::DecodePrivateKey, SecretKey};
use rand_core::{OsRng, RngCore};
use serde_json::{json, Value};

fn s<'a>(v: &'a Value, k: &str) -> &'a str {
    v[k].as_str().unwrap_or_else(|| panic!("missing {k}"))
}

fn below(n: u64) -> u64 {
    OsRng.next_u64() % n
}

/// Some text with ASCII, separators the formats use, accents, emoji and escapes JSON has to write.
fn text(max: usize) -> String {
    const BITS: &[&str] = &[
        "a", "Z", "0", " ", ":", "|", "\"", "\\", "\n", "\t", "\u{1}", "é", "ü", "ＢＡ", "🔥", "🦀", "—", "\u{2028}",
        "/",
    ];
    let n = below(max as u64 + 1) as usize;
    (0..n).map(|_| BITS[below(BITS.len() as u64) as usize]).collect()
}

fn id(prefix: &str) -> String {
    format!("{prefix}{}{}", below(1_000_000), if below(4) == 0 { text(6) } else { String::new() })
}

fn epoch() -> u64 {
    match below(5) {
        0 => 0,
        1 => group::MAX_SAFE_INTEGER - below(3),
        _ => below(100_000),
    }
}

fn payload() -> Value {
    // Sizes around both padding steps (256 B and 1 KiB above 4 KiB).
    let t = match below(4) {
        0 => text(20),
        1 => text(300),
        2 => "x".repeat(4080 + below(40) as usize),
        _ => text(2500),
    };
    let mut p = json!({ "t": t, "ts": 1_765_700_000_000u64 + below(1_000_000) });
    if below(2) == 0 {
        p["u"] = json!("AAAAAAAAAAAAAAAAAAAAAA");
        p["v"] = json!(below(5));
        p["r"] = Value::Null;
    }
    p
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let v: Value = serde_json::from_str(&std::fs::read_to_string(&args[1]).expect("vectors")).expect("json");
    let n: usize = args.get(3).map(|x| x.parse().expect("number")).unwrap_or(200);
    let alice = &v["people"]["alice"];
    let bob = &v["people"]["bob"];
    let sign_key = group::signing_key_from_pkcs8(&B64.decode(s(alice, "signPkcs8")).unwrap()).unwrap();
    assert_eq!(group::sign_public_key_b64(&sign_key), s(alice, "signPublicKey"));
    let bob_pq = group::PqPublicKey::from_b64(s(bob, "pqPublicKey")).unwrap();
    // Bob opens them on the Rust side too before e2ee.js does.
    let bob_secret = SecretKey::from_pkcs8_der(&B64.decode(s(bob, "pkcs8")).unwrap()).unwrap();
    let seed: [u8; 64] = B64.decode(s(bob, "pqSeed")).unwrap().try_into().unwrap();
    let bob_pair = group::PqKeyPair::from_seed(&seed);
    let me =
        group::Recipient { id: "bob", secret: &bob_secret, public_key_b64: s(bob, "publicKey"), pq: Some(&bob_pair) };

    let mut wraps = vec![];
    for i in 0..2 * n {
        let pq = i % 2 == 1;
        let raw = group::new_group_key();
        let server_id = id("s_");
        let epoch = epoch();
        let w = group::Wrap {
            raw: &raw,
            server_id: &server_id,
            epoch,
            recipient_id: "bob",
            recipient_pub: s(bob, "publicKey"),
            recipient_pq: pq.then_some(&bob_pq),
            wrapper_id: "alice",
            sign_key: &sign_key,
        };
        let wrapped = group::wrap_group_key(&w).expect("wrap");
        let back = group::unwrap_group_key(&wrapped, &server_id, epoch, &me, "alice", &[s(alice, "signPublicKey")])
            .expect("Rust opens its own wrap");
        assert_eq!(&back.raw[..], &raw[..]);
        wraps.push(json!({
            "serverId": server_id, "epoch": epoch, "wrapped": wrapped, "raw": B64.encode(&raw[..]),
            "check": group::key_check(&raw[..], &server_id, epoch),
        }));
    }
    let mut c2 = vec![];
    for _ in 0..n {
        let raw = group::new_group_key();
        let channel_id = id("c_");
        let epoch = epoch();
        let p = payload();
        let json = serde_json::to_string(&p).unwrap();
        let text = channel::encrypt_group(&raw, &channel_id, epoch, "alice", &sign_key, &json).expect("c2");
        let back = channel::decrypt_group(&raw, &channel_id, "alice", &[s(alice, "signPublicKey")], &text).unwrap();
        assert_eq!(back.payload, p);
        assert_eq!(back.signed_by, Some(0));
        c2.push(
            json!({ "raw": B64.encode(&raw[..]), "channelId": channel_id, "epoch": epoch, "payload": p, "text": text }),
        );
    }
    let mut tc1 = vec![];
    for _ in 0..n {
        let raw = group::new_group_key();
        let (channel_id, message_id, tag_id) = (id("c_"), id("m_"), id("t_"));
        let place = channel::GroupTagPlace {
            channel_id: &channel_id,
            message_id: &message_id,
            file_index: below(1000) as u32,
            tag_id: &tag_id,
            author_id: "alice",
        };
        let epoch = 1 + if below(4) == 0 { 999_999_998 - below(3) } else { below(100_000) };
        let p = json!({ "n": text(20), "fu": format!("/u/{}.jpg", below(1_000_000)) });
        let json = serde_json::to_string(&p).unwrap();
        let text = channel::encrypt_group_tag(&raw, epoch, &place, &sign_key, &json).expect("tc1");
        let back = channel::decrypt_group_tag(&raw, &place, &[s(alice, "signPublicKey")], &text).unwrap();
        assert_eq!(back.payload, p);
        assert_eq!(back.signed_by, Some(0));
        tc1.push(json!({
            "raw": B64.encode(&raw[..]), "channelId": channel_id, "messageId": message_id, "fileIndex": place.file_index,
            "tagId": tag_id, "epoch": epoch, "payload": p, "text": text,
        }));
    }
    let out = json!({ "wraps": wraps, "c2": c2, "tc1": tc1 });
    std::fs::write(&args[2], serde_json::to_string(&out).unwrap()).unwrap();
    println!("RUST: made {} wraps (w1 and w2), {} c2 messages and {} tc1 tags", wraps.len(), c2.len(), tc1.len());
}
