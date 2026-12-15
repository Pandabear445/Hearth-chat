//! Reverse harness for milestone M1, package C: the Rust core makes attachments, vault items, chat backgrounds and
//! pushes with fresh randomness, and m1c-verify.mjs opens every one with the web client's real e2ee.js (and the
//! server's http_ece for pushes).
//!
//! Usage: vec-m1c <apps/vectors/out> <out.json> [cases per format, default 200]
//! The fixed keys come from out/blobs.json and out/push.json (made by gen-m1c.mjs).

use base64::{
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
    Engine,
};
use cindrly_crypto::{blobs, files, push};
use p256::{ecdsa::SigningKey, pkcs8::DecodePrivateKey, SecretKey};
use rand_core::{OsRng, RngCore};
use serde_json::{json, Map, Value};

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

fn rnd(n: u32) -> u32 {
    OsRng.next_u32() % n
}

/// Text with what tends to break encoders: quotes, backslashes, control characters, non-ASCII, emoji.
fn text(max: u32) -> String {
    const POOL: &[&str] = &[
        "a",
        "Z",
        "0",
        " ",
        "\"",
        "\\",
        "/",
        "\n",
        "\t",
        "\u{1}",
        "\u{7f}",
        "é",
        "ß",
        "€",
        "\u{2028}",
        "🔥",
        "👩‍💻",
        "ｱ",
        ":",
        "|",
    ];
    (0..rnd(max + 1)).map(|_| POOL[rnd(POOL.len() as u32) as usize]).collect()
}

fn number() -> Value {
    match rnd(5) {
        0 => json!(rnd(1000)),
        1 => json!(-(rnd(1_000_000) as i64)),
        2 => json!(f64::from(rnd(10_000)) / 64.0),
        3 => json!(1_760_000_000_000u64 + u64::from(rnd(1_000_000))),
        _ => {
            let x = f64::from_bits(OsRng.next_u64());
            if x.is_finite() {
                json!(x)
            } else {
                json!(0.5)
            }
        }
    }
}

fn value(depth: u32) -> Value {
    match rnd(if depth > 2 { 4 } else { 6 }) {
        0 => Value::String(text(12)),
        1 => number(),
        2 => json!(rnd(2) == 1),
        3 => Value::Null,
        4 => Value::Array((0..rnd(4)).map(|_| value(depth + 1)).collect()),
        _ => object(depth + 1, 4),
    }
}

fn object(depth: u32, max: u32) -> Value {
    let mut m = Map::new();
    for _ in 0..rnd(max + 1) {
        m.insert(text(6), value(depth));
    }
    Value::Object(m)
}

/// A payload from small to big enough for padded()'s 1 KiB steps.
fn payload() -> Value {
    let mut m = Map::new();
    m.insert("t".into(), Value::String(text(if rnd(4) == 0 { 3000 } else { 80 })));
    m.insert("x".into(), object(0, 6));
    Value::Object(m)
}

/// A background as secure.js cleanLook makes them, sometimes with an extra field (e2ee.js seals any JSON that fits).
fn look() -> Value {
    let dim = json!(f64::from(rnd(81)) / 100.0);
    let mut v = if rnd(2) == 0 {
        json!({ "bg": { "kind": "preset", "preset": format!("p{}", rnd(1000)) }, "dim": dim })
    } else {
        let mut k = [0u8; 32];
        OsRng.fill_bytes(&mut k);
        json!({ "bg": { "kind": "image", "url": format!("/uploads/{:x}.bin", OsRng.next_u64()), "k": STANDARD.encode(k),
                        "w": rnd(20001), "h": rnd(20001), "type": "image/webp" }, "dim": dim })
    };
    if rnd(3) == 0 {
        v["note"] = Value::String(text(40));
    }
    v
}

fn key(v: &Value, name: &str) -> SecretKey {
    SecretKey::from_pkcs8_der(&STANDARD.decode(v["keys"][name]["pkcs8"].as_str().unwrap()).unwrap()).unwrap()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!("usage: vec-m1c <apps/vectors/out> <out.json> [cases]");
        std::process::exit(2);
    }
    let n: usize = args.get(3).map(|s| s.parse().unwrap()).unwrap_or(200);
    let read = |f: &str| -> Value {
        serde_json::from_str(&std::fs::read_to_string(std::path::Path::new(&args[1]).join(f)).unwrap()).unwrap()
    };
    let (bv, pv) = (read("blobs.json"), read("push.json"));
    let alice = key(&bv, "alice");
    let sign = SigningKey::from(key(&bv, "aliceSign"));
    let bob_pub = bv["keys"]["bob"]["spki"].as_str().unwrap();
    let raw = STANDARD.decode(bv["keys"]["groupRaw"].as_str().unwrap()).unwrap();
    let vk = blobs::vault_key(&alice);

    let mut out = Map::new();
    let files: Vec<Value> = (0..n)
        .map(|i| {
            let len = [0, 1, 15, 16, 17, 4096][i % 6] + if i % 7 == 0 { rnd(70_000) as usize } else { 0 };
            let mut plain = vec![0u8; len];
            OsRng.fill_bytes(&mut plain);
            let f = files::encrypt_file(&plain);
            json!({ "plain": hex(&plain), "k": f.k.as_str(), "blob": hex(&f.blob) })
        })
        .collect();
    out.insert("files".into(), files.into());

    const KINDS: [&str; 7] = ["saved", "scheduled", "myreels", "nicknames", "wordfilter", "sound", "sound-layout"];
    let vault: Vec<Value> = (0..n)
        .map(|i| {
            let kind = KINDS[i % KINDS.len()];
            let id = format!("id_{i}|{}", text(4));
            let mut p = payload();
            if kind == "myreels" {
                let mut body = Map::new();
                body.insert("v".into(), json!(1));
                body.insert("n".into(), json!(i));
                body.insert("list".into(), json!([{ "k": "t", "id": "7300000000000000001", "at": 5 }]));
                blobs::pad_vault_body(&mut body, blobs::MY_REELS_PAD);
                p = Value::Object(body);
            }
            let t = blobs::seal_vault(&vk, kind, &id, &p);
            json!({ "kind": kind, "id": id, "payload": p, "text": t })
        })
        .collect();
    out.insert("vault".into(), vault.into());

    let dm_look: Vec<Value> = (0..n)
        .map(|i| {
            let (dm_id, version, author) = (format!("dm_{i}"), 1 + u64::from(rnd(1_000_000_000)), "u_alice");
            let p = look();
            let d = blobs::DmLook { me: &alice, their_pub: bob_pub, dm_id: &dm_id, version, author_id: author };
            let t = blobs::seal_dm_look(&d, &p).unwrap();
            json!({ "dmId": dm_id, "version": version, "authorId": author, "payload": p, "text": t })
        })
        .collect();
    out.insert("dmLook".into(), dm_look.into());

    let group_look: Vec<Value> = (0..n)
        .map(|i| {
            let (server_id, version, epoch) =
                (format!("s_{i}"), 1 + u64::from(rnd(1_000_000_000)), 1 + rnd(999_999_999));
            let p = look();
            let g = blobs::GroupLook { raw: &raw, server_id: &server_id, version, author_id: "u_alice" };
            let t = blobs::seal_group_look(&g, epoch, &sign, &p).unwrap();
            json!({ "serverId": server_id, "version": version, "authorId": "u_alice", "payload": p, "text": t })
        })
        .collect();
    out.insert("groupLook".into(), group_look.into());

    let pushes: Vec<Value> = (0..n)
        .map(|i| {
            let phone = if i % 2 == 0 { "a" } else { "b" };
            let ph = &pv["phones"][phone];
            let pk = URL_SAFE_NO_PAD.decode(ph["p256dh"].as_str().unwrap()).unwrap();
            let auth = URL_SAFE_NO_PAD.decode(ph["auth"].as_str().unwrap()).unwrap();
            let rs = [18, 19, 100, 255, 4096][i % 5];
            let mut plain = vec![0u8; rnd(3073) as usize];
            OsRng.fill_bytes(&mut plain);
            let body = push::encrypt(&plain, &pk, &auth, rs).unwrap();
            json!({ "phone": phone, "rs": rs, "plain": hex(&plain), "enc": STANDARD.encode(&body) })
        })
        .collect();
    out.insert("push".into(), pushes.into());

    std::fs::write(&args[2], serde_json::to_string(&Value::Object(out)).unwrap()).unwrap();
    println!("Rust SUMMARY: {n} cases each of files, vault, dmLook, groupLook, push");
}
