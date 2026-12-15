//! Channel and group-chat messages, encrypted with the server's group key for an epoch and signed by their author
//! (e2ee.js encryptGroup / decryptGroup / groupEpoch). c2 is the only channel format e2ee.js reads: channel messages
//! from before end-to-end encryption are plain text on the server (secure.js openLegacy), nothing to decrypt.
//!
//! ```text
//! aad  = "hearth-c2|" channel "|" epoch "|" author
//! key  = HKDF-SHA256(ikm = group key, salt = 32 random bytes, info = "hearth-msg-v2|" channel)
//! ct   = AES-256-GCM(key, iv, padded(payload JSON), aad)
//! body = epoch ":" b64(salt) ":" b64(iv) ":" b64(ct)
//! c2:<body>:<ECDSA(author's signing key, aad "|" body)>
//! ```
//! The server id is not part of the key (e2ee.js only uses it to cache). A reader decrypts first and checks the
//! signature after: a message that opens but whose signature does not check out is shown as unverified, not dropped.
//!
//! Channel photo tags (tc1, e2ee.js encryptGroupTag / decryptGroupTag / tagEpoch) have the same shape with their own
//! key info ("hearth-tag-v1|" channel), AAD ("hearth-tc1|" channel "|" epoch "|" message "|" file "|" tag "|" author)
//! and a payload padded to exactly 256 bytes. voice_sdp_text is the text secure.js signs for a voice offer or answer.

use crate::group::{gcm_open, gcm_seal, hkdf32, random, sign, verify_any, MAX_SAFE_INTEGER};
use crate::{b64, unb64, Error};
use p256::ecdsa::SigningKey;
use serde_json::Value;
use zeroize::Zeroizing;

/// e2ee.js padded(): the payload's JSON bytes, then spaces (at least one) up to a 256-byte step, or a 1 KiB step
/// from 4096 bytes on, so the length says little about the message.
pub fn padded(json: &[u8]) -> Zeroizing<Vec<u8>> {
    let n = json.len();
    let step = if n < 4096 { 256 } else { 1024 };
    let mut out = Zeroizing::new(Vec::with_capacity((n + 1).div_ceil(step) * step));
    out.extend_from_slice(json);
    out.resize((n + 1).div_ceil(step) * step, b' ');
    out
}

/// Parses a decrypted payload as e2ee.js does: TextDecoder (bad UTF-8 becomes U+FFFD, a leading BOM is dropped), then
/// JSON.parse of the whole text (the padding spaces are whitespace). The one parser every format uses
/// (jscompat::parse_text), so a payload that opens as a DM opens as a channel message too.
pub(crate) fn parse_payload(plain: &[u8]) -> Result<Value, Error> {
    crate::jscompat::parse_text(plain).map_err(|_| Error::Invalid("payload JSON"))
}

/// e2ee.js encryptGroup(). `payload_json` is the message payload exactly as JSON.stringify would write it (the app
/// serialises it; key order is kept as given). `epoch` is the epoch of `raw`.
pub fn encrypt_group(
    raw: &[u8; 32],
    channel_id: &str,
    epoch: u64,
    author_id: &str,
    sign_key: &SigningKey,
    payload_json: &str,
) -> Result<String, Error> {
    encrypt_group_with(raw, channel_id, epoch, author_id, sign_key, payload_json, &random::<32>(), &random::<12>())
}

#[allow(clippy::too_many_arguments)]
fn encrypt_group_with(
    raw: &[u8; 32],
    channel_id: &str,
    epoch: u64,
    author_id: &str,
    sign_key: &SigningKey,
    payload_json: &str,
    salt: &[u8; 32],
    iv: &[u8; 12],
) -> Result<String, Error> {
    if epoch > MAX_SAFE_INTEGER {
        return Err(Error::Invalid("epoch"));
    }
    let aad = format!("hearth-c2|{channel_id}|{epoch}|{author_id}");
    let key = hkdf32(raw, salt, format!("hearth-msg-v2|{channel_id}").as_bytes());
    let ct = gcm_seal(&key, iv, &padded(payload_json.as_bytes()), &aad);
    let body = format!("{epoch}:{}:{}:{}", b64(salt), b64(iv), b64(&ct));
    let sig = sign(sign_key, &format!("{aad}|{body}"));
    Ok(format!("c2:{body}:{sig}"))
}

/// The epoch a c2 message says it was written in, to pick the key (e2ee.js groupEpoch). Only the plain decimal
/// e2ee.js writes counts (parseInt would also read "07" or "7x"; no Cindrly app writes those).
pub fn group_epoch(text: &str) -> Option<u64> {
    let mut parts = text.split(':');
    if parts.next() != Some("c2") {
        return None;
    }
    parse_epoch(parts.next()?)
}

fn parse_epoch(s: &str) -> Option<u64> {
    if s.is_empty() || s.len() > 16 || !s.bytes().all(|b| b.is_ascii_digit()) || (s.len() > 1 && s.starts_with('0')) {
        return None;
    }
    s.parse::<u64>().ok().filter(|e| *e <= MAX_SAFE_INTEGER)
}

/// An opened channel message.
#[derive(Debug, Clone, PartialEq)]
pub struct GroupMessage {
    /// The payload (JSON.parse of the plaintext).
    pub payload: Value,
    /// Which of the author's signing keys (the index into the list given) signed it, or None: then the message
    /// opened but is not verified as theirs.
    pub signed_by: Option<usize>,
}

/// e2ee.js decryptGroup(). `raw` is the key for the message's epoch (group_epoch); `author_sign_pubs` the author's
/// signing keys, best first (cindrly_keys::pins::PinStore::keys_of). Fails if it does not decrypt; a bad signature is `signed_by: None`.
/// Stricter than e2ee.js where no Cindrly app's output differs: exactly six parts, and a plain decimal epoch.
pub fn decrypt_group(
    raw: &[u8; 32],
    channel_id: &str,
    author_id: &str,
    author_sign_pubs: &[&str],
    text: &str,
) -> Result<GroupMessage, Error> {
    let parts: Vec<&str> = text.split(':').collect();
    let ["c2", epoch, salt, iv, ct, sig] = parts[..] else { return Err(Error::Format("unknown format")) };
    parse_epoch(epoch).ok_or(Error::Format("epoch"))?;
    let aad = format!("hearth-c2|{channel_id}|{epoch}|{author_id}");
    let key = hkdf32(raw, &unb64(salt)?, format!("hearth-msg-v2|{channel_id}").as_bytes());
    let plain = gcm_open(&key, &unb64(iv)?, &unb64(ct)?, &aad)?;
    let payload = parse_payload(&plain)?;
    let signed_by = verify_any(author_sign_pubs, &format!("{aad}|{epoch}:{salt}:{iv}:{ct}"), sig);
    Ok(GroupMessage { payload, signed_by })
}

// ------------------------------------------------------------------------------------------- channel photo tags

/// Which photo a channel or group-chat tag belongs to (e2ee.js groupTagAad binds all of it, and the key epoch).
#[derive(Debug, Clone, Copy)]
pub struct GroupTagPlace<'a> {
    pub channel_id: &'a str,
    pub message_id: &'a str,
    pub file_index: u32,
    pub tag_id: &'a str,
    pub author_id: &'a str,
}

fn group_tag_aad(t: &GroupTagPlace<'_>, epoch: &str) -> String {
    format!("hearth-tc1|{}|{epoch}|{}|{}|{}|{}", t.channel_id, t.message_id, t.file_index, t.tag_id, t.author_id)
}

/// e2ee.js tagEpoch(): the key epoch a `tc1:` tag says it was sealed with, only as `/^[1-9][0-9]{0,8}$/` (so never 0).
pub fn tag_epoch(text: &str) -> Option<u64> {
    let mut p = text.split(':');
    if p.next() != Some("tc1") {
        return None;
    }
    let e = p.next()?;
    let b = e.as_bytes();
    if b.is_empty() || b.len() > 9 || !b.iter().all(u8::is_ascii_digit) || b[0] == b'0' {
        return None;
    }
    e.parse().ok()
}

/// e2ee.js encryptGroupTag(): `tc1:<epoch>:<salt>:<iv>:<ct>:<sig>`, the payload (`{n, fu}`) padded to exactly 256
/// bytes, key HKDF(group key, salt, "hearth-tag-v1|" channel), signed like a c2 message.
pub fn encrypt_group_tag(
    raw: &[u8; 32],
    epoch: u64,
    place: &GroupTagPlace<'_>,
    sign_key: &SigningKey,
    payload_json: &str,
) -> Result<String, Error> {
    encrypt_group_tag_with(raw, epoch, place, sign_key, payload_json, &random::<32>(), &random::<12>())
}

fn encrypt_group_tag_with(
    raw: &[u8; 32],
    epoch: u64,
    place: &GroupTagPlace<'_>,
    sign_key: &SigningKey,
    payload_json: &str,
    salt: &[u8; 32],
    iv: &[u8; 12],
) -> Result<String, Error> {
    // e2ee.js writes any epoch; only one that tagEpoch reads back is any use, so no other is written here.
    if !(1..=999_999_999).contains(&epoch) {
        return Err(Error::Invalid("epoch"));
    }
    let plain = padded(payload_json.as_bytes());
    if plain.len() != 256 {
        return Err(Error::Invalid("tag too long"));
    }
    let aad = group_tag_aad(place, &epoch.to_string());
    let key = hkdf32(raw, salt, format!("hearth-tag-v1|{}", place.channel_id).as_bytes());
    let body = format!("{epoch}:{}:{}:{}", b64(salt), b64(iv), b64(&gcm_seal(&key, iv, &plain, &aad)));
    let sig = sign(sign_key, &format!("{aad}|{body}"));
    Ok(format!("tc1:{body}:{sig}"))
}

/// e2ee.js decryptGroupTag(). `raw` is the key for the tag's epoch (tag_epoch). Exactly six parts, as e2ee.js
/// insists; a bad signature is `signed_by: None`, as for decrypt_group.
pub fn decrypt_group_tag(
    raw: &[u8; 32],
    place: &GroupTagPlace<'_>,
    author_sign_pubs: &[&str],
    text: &str,
) -> Result<GroupMessage, Error> {
    let parts: Vec<&str> = text.split(':').collect();
    let ["tc1", epoch, salt, iv, ct, sig] = parts[..] else { return Err(Error::Format("unknown format")) };
    tag_epoch(text).ok_or(Error::Format("unknown format"))?;
    let aad = group_tag_aad(place, epoch);
    let key = hkdf32(raw, &unb64(salt)?, format!("hearth-tag-v1|{}", place.channel_id).as_bytes());
    let plain = gcm_open(&key, &unb64(iv)?, &unb64(ct)?, &aad)?;
    let payload = parse_payload(&plain)?;
    let signed_by = verify_any(author_sign_pubs, &format!("{aad}|{epoch}:{salt}:{iv}:{ct}"), sig);
    Ok(GroupMessage { payload, signed_by })
}

// ------------------------------------------------------------------------------------------------ voice handshakes

/// secure.js sdpText(): what a voice offer or answer is signed over (`E2EE.sign(signKey, ...)`) and checked against
/// the sender's pinned signing key. `kind` is the description's type ("offer" or "answer").
pub fn voice_sdp_text(channel_id: &str, from_id: &str, to_id: &str, kind: &str, sdp: &str) -> String {
    format!("hearth-voice|{channel_id}|{from_id}|{to_id}|{kind}|{sdp}")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::group::tests::{person, s};
    use crate::tests::vectors;

    #[test]
    fn padding_matches_e2ee_js() {
        let v = vectors("group.json");
        for c in v["padding"].as_array().unwrap() {
            let json = s(c, "json");
            assert_eq!(padded(json.as_bytes()).len() as u64, c["padded"].as_u64().unwrap(), "n = {}", json.len());
        }
    }

    #[test]
    fn c2_rebuilds_byte_for_byte_and_opens() {
        let v = vectors("group.json");
        let alice = person(&v["people"]["alice"]);
        for c in v["c2"].as_array().unwrap() {
            let name = s(c, "name");
            let raw: [u8; 32] = unb64(s(c, "raw")).unwrap().try_into().unwrap();
            let salt: [u8; 32] = unb64(s(c, "salt")).unwrap().try_into().unwrap();
            let iv: [u8; 12] = unb64(s(c, "iv")).unwrap().try_into().unwrap();
            let epoch = c["epoch"].as_u64().unwrap();
            let js = s(c, "text");
            let ours = encrypt_group_with(
                &raw,
                s(c, "channelId"),
                epoch,
                &alice.id,
                &alice.sign_key,
                s(c, "payloadJson"),
                &salt,
                &iv,
            )
            .unwrap();
            let body = |x: &str| x[..x.rfind(':').unwrap()].to_string();
            assert_eq!(body(&ours), body(js), "{name}: same bytes as e2ee.js");
            assert_eq!(group_epoch(js), Some(epoch));
            let other = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==";
            let got = decrypt_group(&raw, s(c, "channelId"), &alice.id, &[other, &alice.sign_public_key], js).unwrap();
            assert_eq!(got.signed_by, Some(1), "{name}");
            assert_eq!(got.payload, c["payload"], "{name}");
            let mine = decrypt_group(&raw, s(c, "channelId"), &alice.id, &[&alice.sign_public_key], &ours).unwrap();
            assert_eq!(mine.payload, c["payload"]);
        }
    }

    #[test]
    fn c2_negatives_match_e2ee_js() {
        let v = vectors("group.json");
        let alice = person(&v["people"]["alice"]);
        for c in v["c2Negatives"].as_array().unwrap() {
            let name = s(c, "name");
            let raw: [u8; 32] = unb64(s(c, "raw")).unwrap().try_into().unwrap();
            let got = decrypt_group(&raw, s(c, "channelId"), s(c, "authorId"), &[&alice.sign_public_key], s(c, "text"));
            if c["rust"] == "error" {
                assert!(got.is_err(), "{name}: Rust is stricter here on purpose");
                continue;
            }
            match s(c, "js") {
                // e2ee.js threw: Rust must fail too.
                "error" => assert!(got.is_err(), "{name}: {got:?}"),
                // e2ee.js opened it but the signature did not verify.
                "unverified" => assert_eq!(got.unwrap().signed_by, None, "{name}"),
                // e2ee.js opened and verified it; Rust is stricter here on purpose (documented on decrypt_group).
                "strict" => assert!(got.is_err(), "{name}"),
                // e2ee.js opened and verified it (a spelling atob forgives): so does Rust.
                "opens" => assert_eq!(got.unwrap_or_else(|e| panic!("{name}: {e}")).signed_by, Some(0), "{name}"),
                x => panic!("{x}"),
            }
        }
    }

    #[test]
    fn c2_payloads_json_parse_reads_open_here_too() {
        let v = vectors("group.json");
        let alice = person(&v["people"]["alice"]);
        let list = v["c2Odd"].as_array().unwrap();
        assert!(list.len() >= 5);
        for c in list {
            let name = s(c, "name");
            let raw: [u8; 32] = unb64(s(c, "raw")).unwrap().try_into().unwrap();
            let got = decrypt_group(&raw, s(c, "channelId"), "alice", &[&alice.sign_public_key], s(c, "text"))
                .unwrap_or_else(|e| panic!("{name}: e2ee.js opens it, Rust: {e}"));
            assert_eq!(got.signed_by, Some(0), "{name}");
            assert_eq!(crate::jscompat::stringify(&got.payload), s(c, "expect"), "{name}");
        }
    }

    fn tag_place(c: &Value) -> GroupTagPlace<'_> {
        GroupTagPlace {
            channel_id: s(c, "channelId"),
            message_id: s(c, "messageId"),
            file_index: c["fileIndex"].as_u64().unwrap() as u32,
            tag_id: s(c, "tagId"),
            author_id: s(c, "authorId"),
        }
    }

    #[test]
    fn tc1_rebuilds_byte_for_byte_and_opens() {
        let v = vectors("group.json");
        let alice = person(&v["people"]["alice"]);
        for c in v["tc1"].as_array().unwrap() {
            let name = s(c, "name");
            let raw: [u8; 32] = unb64(s(c, "raw")).unwrap().try_into().unwrap();
            let salt: [u8; 32] = unb64(s(c, "salt")).unwrap().try_into().unwrap();
            let iv: [u8; 12] = unb64(s(c, "iv")).unwrap().try_into().unwrap();
            let epoch = c["epoch"].as_u64().unwrap();
            let place = tag_place(c);
            let js = s(c, "text");
            let ours =
                encrypt_group_tag_with(&raw, epoch, &place, &alice.sign_key, s(c, "payloadJson"), &salt, &iv).unwrap();
            let body = |x: &str| x[..x.rfind(':').unwrap()].to_string();
            assert_eq!(body(&ours), body(js), "{name}: same bytes as e2ee.js");
            assert_eq!(tag_epoch(js), Some(epoch));
            for text in [js, ours.as_str()] {
                let got = decrypt_group_tag(&raw, &place, &[&alice.sign_public_key], text).unwrap();
                assert_eq!(got.signed_by, Some(0), "{name}");
                assert_eq!(got.payload, c["payload"], "{name}");
            }
            // Not a c2, and a c2 key derivation does not open it.
            assert!(decrypt_group(&raw, place.channel_id, "alice", &[], &format!("c2{}", &js[3..])).is_err());
        }
        let raw = [3u8; 32];
        let place = tag_place(&v["tc1"][0]);
        let too_long = format!("{{\"n\":\"{}\"}}", "x".repeat(250));
        assert_eq!(encrypt_group_tag(&raw, 1, &place, &alice.sign_key, &too_long), Err(Error::Invalid("tag too long")));
        assert!(encrypt_group_tag(&raw, 0, &place, &alice.sign_key, "{}").is_err());
        assert!(encrypt_group_tag(&raw, 1_000_000_000, &place, &alice.sign_key, "{}").is_err());
        let t = encrypt_group_tag(&raw, 999_999_999, &place, &alice.sign_key, "{\"n\":\"a\"}").unwrap();
        assert_eq!(tag_epoch(&t), Some(999_999_999));
    }

    #[test]
    fn tc1_negatives_match_e2ee_js() {
        let v = vectors("group.json");
        let alice = person(&v["people"]["alice"]);
        for c in v["tc1Negatives"].as_array().unwrap() {
            let name = s(c, "name");
            let raw: [u8; 32] = unb64(s(c, "raw")).unwrap().try_into().unwrap();
            let got = decrypt_group_tag(&raw, &tag_place(c), &[&alice.sign_public_key], s(c, "text"));
            match s(c, "js") {
                "error" => assert!(got.is_err(), "{name}: {got:?}"),
                "unverified" => assert_eq!(got.unwrap().signed_by, None, "{name}"),
                "opens" => assert_eq!(got.unwrap_or_else(|e| panic!("{name}: {e}")).signed_by, Some(0), "{name}"),
                x => panic!("{x}"),
            }
        }
        assert_eq!(tag_epoch("tc1:0:x"), None);
        assert_eq!(tag_epoch("tc1:1:x"), Some(1));
        assert_eq!(tag_epoch("tc1:+1:x"), None);
        assert_eq!(tag_epoch("tc1"), None);
        assert_eq!(tag_epoch("c2:1:x"), None);
    }

    #[test]
    fn voice_sdp_text_is_secure_js_sdp_text() {
        let v = vectors("group.json");
        let alice = person(&v["people"]["alice"]);
        for c in v["voiceSdp"].as_array().unwrap() {
            let text = voice_sdp_text(s(c, "channelId"), s(c, "from"), s(c, "to"), s(c, "type"), s(c, "sdp"));
            assert_eq!(text, s(c, "text"));
            assert!(crate::sign::verify(&alice.sign_public_key, &text, s(c, "sig")), "e2ee.js signature checks out");
            assert!(!crate::sign::verify(&alice.sign_public_key, &format!("{text} "), s(c, "sig")));
        }
    }

    #[test]
    fn mutated_messages_never_panic() {
        let v = vectors("group.json");
        let alice = person(&v["people"]["alice"]);
        let mut rng = crate::group::tests::Lcg(11);
        for c in v["c2"].as_array().unwrap() {
            let raw: [u8; 32] = unb64(s(c, "raw")).unwrap().try_into().unwrap();
            for _ in 0..300 {
                let m = rng.mutate(s(c, "text"));
                let _ = group_epoch(&m);
                if let Ok(got) = decrypt_group(&raw, s(c, "channelId"), &alice.id, &[&alice.sign_public_key], &m) {
                    // Only the signature can change and still open (then unverified), or nothing at all changed.
                    assert!(got.signed_by.is_none() || m == s(c, "text"), "{m}");
                }
                let _ = crate::binding::binding_of(&serde_json::from_str(&m).unwrap_or_default());
            }
        }
    }

    #[test]
    fn hostile_input_is_an_error_never_a_panic() {
        let raw = [1u8; 32];
        for t in ["", "c2", "c2:1:a:b:c:d", "c2:x:::::", "c2::::::", ":::::", "c2:99999999999999999999:a:b:c:d"] {
            assert!(decrypt_group(&raw, "c", "a", &[], t).is_err(), "{t}");
        }
        assert_eq!(group_epoch("c2:007:x"), None);
        assert_eq!(group_epoch("c2:9007199254740992:x"), None);
        assert_eq!(group_epoch("c2:9007199254740991:x"), Some(MAX_SAFE_INTEGER));
        assert_eq!(group_epoch("w1:1"), None);
    }
}
