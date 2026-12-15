//! Attachments: each file has a random key of its own (e2ee.js encryptFile / decryptFile, lines 780-792).
//!
//! - blob = iv (12 random bytes) || AES-256-GCM(k, iv, the whole file), no associated data. The blob is what is
//!   uploaded (in chunks above `CHUNKED_ABOVE`, finished with the SHA-256 of the blob: files.js).
//! - k is 32 random bytes, sent in standard base64 (44 characters) inside the encrypted message, in the file's entry
//!   `{ url: "/uploads/<id>[.ext]", name, type, size, k, w?, h?, th?: { url, k }, alt?, sp?: 1 }` (app.js). A thumbnail
//!   is a file of its own with its own key. Chat-background pictures and soundboard sounds use the same scheme.
//! - The entries come from whoever sent the message, so `clean_files` keeps only the ones that point at this server,
//!   exactly as attachments.js cleanFiles does.

use crate::{b64, jscompat, Error};
use aes_gcm::{
    aead::{rand_core::RngCore, AeadInPlace, KeyInit, OsRng},
    Aes256Gcm, Nonce, Tag,
};
use serde_json::{Map, Value};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

pub const IV_LEN: usize = 12;
pub const TAG_LEN: usize = 16;
/// Uploads bigger than this use the server's resumable protocol (files.js CHUNKED_ABOVE).
pub const CHUNKED_ABOVE: usize = 8 * 1024 * 1024;
/// Files per message (attachments.js MAX_FILES; OWNER_MAX_FILES for a server's owner, which every reader allows).
pub const MAX_FILES: usize = 10;
pub const OWNER_MAX_FILES: usize = 100;
/// An image description (attachments.js ALT_MAX), a file name and a type, in UTF-16 units as JavaScript counts.
pub const ALT_MAX: usize = 1000;
pub const NAME_MAX: usize = 255;
pub const TYPE_MAX: usize = 100;

/// An encrypted file: the blob to upload and the key for the message (standard base64, wiped on drop).
pub struct EncryptedFile {
    pub blob: Vec<u8>,
    pub k: Zeroizing<String>,
}

impl std::fmt::Debug for EncryptedFile {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("EncryptedFile").field("blob_len", &self.blob.len()).finish_non_exhaustive()
    }
}

/// e2ee.js encryptFile: a new random key and IV.
pub fn encrypt_file(plain: &[u8]) -> EncryptedFile {
    let mut key = Zeroizing::new([0u8; 32]);
    let mut iv = [0u8; IV_LEN];
    OsRng.fill_bytes(key.as_mut());
    OsRng.fill_bytes(&mut iv);
    EncryptedFile { blob: seal_file(&key, &iv, plain), k: Zeroizing::new(b64(key.as_ref())) }
}

/// The blob for a given key and IV. Only encrypt_file and tests call it: an IV must never repeat under one key.
pub(crate) fn seal_file(key: &[u8; 32], iv: &[u8; IV_LEN], plain: &[u8]) -> Vec<u8> {
    let mut blob = Vec::with_capacity(IV_LEN + plain.len() + TAG_LEN);
    blob.extend_from_slice(iv);
    blob.extend_from_slice(plain);
    let cipher = Aes256Gcm::new(key.into());
    let tag = cipher
        .encrypt_in_place_detached(Nonce::from_slice(iv), b"", &mut blob[IV_LEN..])
        .expect("AES-GCM seals anything below 64 GiB");
    blob.extend_from_slice(&tag);
    blob
}

/// A file key as it travels in a message: 32 bytes in base64. Read as `atob` reads it (padding may be left out);
/// e2ee.js always writes the 44-character form. WebCrypto would also take a 16- or 24-byte AES key here, which no
/// Cindrly client ever makes; those are refused.
pub fn file_key(k_b64: &str) -> Result<Zeroizing<[u8; 32]>, Error> {
    let raw = Zeroizing::new(jscompat::atob(k_b64)?);
    if raw.len() != 32 {
        return Err(Error::Format("file key length"));
    }
    let mut key = Zeroizing::new([0u8; 32]);
    key.copy_from_slice(&raw);
    Ok(key)
}

/// e2ee.js decryptFile: opens a downloaded blob with the key from the message.
pub fn decrypt_file(k_b64: &str, blob: &[u8]) -> Result<Zeroizing<Vec<u8>>, Error> {
    let key = file_key(k_b64)?;
    decrypt_file_with(&key, blob)
}

/// decrypt_file with the key already decoded.
pub fn decrypt_file_with(key: &[u8; 32], blob: &[u8]) -> Result<Zeroizing<Vec<u8>>, Error> {
    if blob.len() < IV_LEN + TAG_LEN {
        return Err(Error::Format("file too short"));
    }
    let (iv, rest) = blob.split_at(IV_LEN);
    let (ct, tag) = rest.split_at(rest.len() - TAG_LEN);
    let mut out = Zeroizing::new(ct.to_vec());
    Aes256Gcm::new(key.into())
        .decrypt_in_place_detached(Nonce::from_slice(iv), b"", &mut out, Tag::from_slice(tag))
        .map_err(|_| Error::Auth)?;
    Ok(out)
}

/// What files.js sends when a chunked upload is finished: lower-case hex SHA-256 of the blob.
pub fn upload_sha256_hex(blob: &[u8]) -> String {
    hex::encode(Sha256::digest(blob))
}

/// attachments.js isUploadUrl: `/^\/uploads\/[a-z0-9]+(\.[a-z0-9]{1,8})?$/i`. The `i` covers "/uploads/" too, and only
/// ASCII letters (without the `u` flag JavaScript folds no other letter onto one of these).
pub fn is_upload_url(u: &str) -> bool {
    let Some(rest) = u.get(..9).filter(|p| p.eq_ignore_ascii_case("/uploads/")).map(|_| &u[9..]) else { return false };
    let (id, ext) = match rest.split_once('.') {
        Some((id, ext)) => (id, Some(ext)),
        None => (rest, None),
    };
    let alnum = |s: &str| s.bytes().all(|b| b.is_ascii_alphanumeric());
    !id.is_empty() && alnum(id) && ext.is_none_or(|e| (1..=8).contains(&e.len()) && alnum(e))
}

fn is_upload_value(v: Option<&Value>) -> bool {
    matches!(v, Some(Value::String(s)) if is_upload_url(s))
}

/// attachments.js cleanFiles: the attachment list of a decrypted message, keeping only well-formed entries that
/// point at this server (at most OWNER_MAX_FILES). name, type and size are made into text and a number as JavaScript
/// would; a thumbnail that is not on this server is dropped; alt is plain words; sp is 1 or absent. Other fields
/// (k, w, h, ...) are kept as they are, like the spread in the original.
pub fn clean_files(list: &Value) -> Vec<Value> {
    let Value::Array(list) = list else { return Vec::new() };
    let mut out = Vec::new();
    for f in list {
        if out.len() >= OWNER_MAX_FILES {
            break;
        }
        // !f || typeof f !== 'object' || !isUploadUrl(f.url): an array has no url, so only objects get through.
        let Value::Object(f) = f else { continue };
        if !is_upload_value(f.get("url")) {
            continue;
        }
        let mut e: Map<String, Value> = f.clone();
        let text = |key: &str, max: usize| {
            let v = f.get(key).filter(|v| jscompat::truthy(v));
            Value::String(jscompat::slice_utf16(&v.map(jscompat::to_js_string).unwrap_or_default(), max))
        };
        e.insert("name".into(), text("name", NAME_MAX));
        e.insert("type".into(), text("type", TYPE_MAX));
        let size = f.get("size").map(jscompat::to_number).unwrap_or(f64::NAN);
        let size = if size.is_nan() || size == 0.0 { 0.0 } else { size.max(0.0) };
        e.insert("size".into(), jscompat::num(size));
        if let Some(th) = f.get("th") {
            let ok = matches!(th, Value::Object(t) if is_upload_value(t.get("url")));
            if !ok {
                e.shift_remove("th");
            }
        }
        let alt = match f.get("alt") {
            Some(Value::String(a)) => {
                let mut s = String::with_capacity(a.len());
                let mut in_run = false;
                for c in a.chars() {
                    if (c as u32) < 0x20 || c == '\u{7f}' {
                        if !in_run {
                            s.push(' ');
                        }
                        in_run = true;
                    } else {
                        s.push(c);
                        in_run = false;
                    }
                }
                jscompat::slice_utf16(jscompat::trim(&s), ALT_MAX)
            }
            _ => String::new(),
        };
        if alt.is_empty() {
            e.shift_remove("alt");
        } else {
            e.insert("alt".into(), Value::String(alt));
        }
        if matches!(f.get("sp"), Some(Value::Bool(true))) || f.get("sp").and_then(Value::as_f64) == Some(1.0) {
            e.insert("sp".into(), Value::from(1));
        } else {
            e.shift_remove("sp");
        }
        out.push(Value::Object(e));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::vectors;
    use serde_json::json;

    fn hex_bytes(v: &Value) -> Vec<u8> {
        hex::decode(v.as_str().unwrap()).unwrap()
    }

    #[test]
    fn same_bytes_as_e2ee_js_for_the_same_key_and_iv() {
        let v = vectors("files.json");
        for c in v["encrypt"].as_array().unwrap() {
            let key: [u8; 32] = crate::unb64(c["k"].as_str().unwrap()).unwrap().try_into().unwrap();
            let blob = hex_bytes(&c["blob"]);
            let iv: [u8; 12] = blob[..12].try_into().unwrap();
            let plain = hex_bytes(&c["plain"]);
            assert_eq!(seal_file(&key, &iv, &plain), blob, "{}", c["name"]);
            assert_eq!(&decrypt_file(c["k"].as_str().unwrap(), &blob).unwrap()[..], &plain[..], "{}", c["name"]);
            assert_eq!(upload_sha256_hex(&blob), c["sha256"].as_str().unwrap());
        }
    }

    #[test]
    fn refuses_what_e2ee_js_refuses() {
        let v = vectors("files.json");
        for c in v["reject"].as_array().unwrap() {
            let r = decrypt_file(c["k"].as_str().unwrap(), &hex_bytes(&c["blob"]));
            assert!(r.is_err(), "{} opened", c["name"]);
        }
        for c in v["accept"].as_array().unwrap() {
            let r = decrypt_file(c["k"].as_str().unwrap(), &hex_bytes(&c["blob"])).unwrap();
            assert_eq!(&r[..], &hex_bytes(&c["plain"])[..], "{}", c["name"]);
        }
    }

    #[test]
    fn clean_files_matches_attachments_js() {
        let v = vectors("files.json");
        for c in v["clean"].as_array().unwrap() {
            assert_eq!(Value::Array(clean_files(&c["in"])), c["out"], "{}", c["name"]);
        }
        for c in v["uploadUrl"].as_array().unwrap() {
            assert_eq!(is_upload_url(c["url"].as_str().unwrap()), c["ok"].as_bool().unwrap(), "{}", c["url"]);
        }
    }

    #[test]
    fn round_trip_and_hostile_input() {
        let f = encrypt_file(b"hello");
        assert_eq!(f.k.len(), 44);
        assert_eq!(f.blob.len(), 12 + 5 + 16);
        assert_eq!(&decrypt_file(&f.k, &f.blob).unwrap()[..], b"hello");
        let g = encrypt_file(b"hello");
        assert_ne!(f.blob[..12], g.blob[..12], "a new IV every time");
        let empty = encrypt_file(b"");
        assert_eq!(&decrypt_file(&empty.k, &empty.blob).unwrap()[..], b"");
        for n in 0..28 {
            assert!(decrypt_file(&f.k, &f.blob[..n.min(f.blob.len())]).is_err());
        }
        assert!(decrypt_file("not base64!", &f.blob).is_err());
        assert!(decrypt_file(&b64(&[1u8; 16]), &f.blob).is_err());
        assert_eq!(clean_files(&json!("x")), Vec::<Value>::new());
        let many: Vec<Value> = (0..150).map(|i| json!({ "url": format!("/uploads/a{i}") })).collect();
        assert_eq!(clean_files(&Value::Array(many)).len(), OWNER_MAX_FILES);
    }
}
