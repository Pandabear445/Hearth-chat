//! Push notifications: RFC 8291 Web Push decryption (RFC 8188 "aes128gcm") and the payload inside.
//!
//! The server encrypts every push to the phone's own push keys with the `web-push` library (server/index.js for
//! UnifiedPush and browsers, server/apns.js for iPhones, where the bytes travel as `enc` in standard base64 beside a
//! visible alert that says nothing). This is the phone's side, as HearthKit's WebPushDecrypt.swift does it:
//!
//! ```text
//! body  = salt (16) | rs (4, big endian) | idlen (1) = 65 | keyid (the server's one-off P-256 key, uncompressed) | records
//! ecdh  = ECDH(phone private key, keyid).x
//! IKM   = HKDF(salt: auth, ecdh, "WebPush: info\0" | phone public key (65) | keyid (65), 32)
//! CEK   = HKDF(salt: salt, IKM, "Content-Encoding: aes128gcm\0", 16)
//! nonce = HKDF(salt: salt, IKM, "Content-Encoding: nonce\0", 12) XOR the record number (big endian, last 8 bytes)
//! ```
//! Each record (rs bytes, the last one shorter) is AES-128-GCM; its plaintext ends with 0x02 (the last record) or 0x01
//! (more follow), then zero padding.
//!
//! The plaintext is JSON `{ title, body, tag, url, at, generic, _ }` (server/index.js pushBody). It is read with the
//! strict rules of the Android app's PushPayload.java and HearthKit's PushPayload.swift (`PushPayload::parse`), and
//! shown by the rules of PushPolicy (`clean`, `safe_open_path`, `fresh_call`, `PushPayload::display`).

use crate::jscompat;
use aes_gcm::{
    aead::{rand_core::RngCore, AeadInPlace, KeyInit, OsRng},
    Aes128Gcm, Nonce, Tag,
};
use hkdf::Hkdf;
use p256::{elliptic_curve::sec1::ToEncodedPoint, PublicKey, SecretKey};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use zeroize::Zeroizing;

/// Why a push did not decrypt (WebPushDecrypt.Failure).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PushError {
    /// Too short, a record size below 18, or nothing after the header.
    Header,
    /// keyid is not an uncompressed P-256 point, or the phone's key is not one.
    Key,
    /// The auth secret is not 16 bytes.
    Auth,
    /// A record did not decrypt (wrong keys, or it was changed on the way).
    Decrypt,
    /// A record's padding or delimiter is wrong.
    Padding,
    /// `enc` is not base64.
    Base64,
    /// It decrypts to more than MAX_PAYLOAD_BYTES, which no Cindrly server sends (and PushPayload would refuse).
    TooLong,
}

impl std::fmt::Display for PushError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "push: {self:?}")
    }
}

impl std::error::Error for PushError {}

/// A decrypted push (wiped on drop).
pub type Plaintext = Zeroizing<Vec<u8>>;

/// A decrypted push is never longer than this (PushPolicy MAX_PAYLOAD_BYTES; UnifiedPush's limit for the whole message).
pub const MAX_PAYLOAD_BYTES: usize = 4096;
/// A ring older than this shows as a missed call (PushPolicy CALL_FRESH_MS).
pub const CALL_FRESH_MS: i64 = 120_000;
/// How far the phone's clock may be behind the server's (PushPolicy CLOCK_SKEW_MS).
pub const CLOCK_SKEW_MS: i64 = 300_000;

/// This phone's push keys for one server (HearthKit DeviceKeys): a P-256 key pair and a 16-byte auth secret, sent to
/// the server as the subscription's `p256dh` and `auth`. Wiped on drop.
pub struct PushKeys {
    pub secret: SecretKey,
    pub auth: Zeroizing<[u8; 16]>,
}

impl std::fmt::Debug for PushKeys {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("PushKeys").field("p256dh", &self.p256dh()).finish_non_exhaustive()
    }
}

fn b64url(b: &[u8]) -> String {
    use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
    URL_SAFE_NO_PAD.encode(b)
}

impl PushKeys {
    /// New random keys.
    pub fn generate() -> PushKeys {
        let mut auth = Zeroizing::new([0u8; 16]);
        OsRng.fill_bytes(auth.as_mut());
        PushKeys { secret: SecretKey::random(&mut OsRng), auth }
    }

    /// Keys as the app stored them: the raw 32-byte private scalar and the 16-byte auth secret.
    pub fn from_parts(private: &[u8], auth: &[u8]) -> Result<PushKeys, PushError> {
        if private.len() != 32 {
            return Err(PushError::Key);
        }
        let secret = SecretKey::from_slice(private).map_err(|_| PushError::Key)?;
        let auth: [u8; 16] = auth.try_into().map_err(|_| PushError::Auth)?;
        Ok(PushKeys { secret, auth: Zeroizing::new(auth) })
    }

    /// The public key, 65 bytes uncompressed.
    pub fn public_bytes(&self) -> Vec<u8> {
        self.secret.public_key().to_encoded_point(false).as_bytes().to_vec()
    }

    /// `p256dh` for the subscription: the uncompressed public key in base64url without padding (87 characters).
    pub fn p256dh(&self) -> String {
        b64url(&self.public_bytes())
    }

    /// `auth` for the subscription, base64url without padding.
    pub fn auth_b64url(&self) -> String {
        b64url(self.auth.as_ref())
    }

    /// decrypt() with these keys.
    pub fn decrypt(&self, body: &[u8]) -> Result<Zeroizing<Vec<u8>>, PushError> {
        decrypt(body, &self.secret, self.auth.as_ref())
    }
}

fn hkdf<const N: usize>(salt: &[u8], ikm: &[u8], info: &[u8]) -> Zeroizing<[u8; N]> {
    let mut out = Zeroizing::new([0u8; N]);
    Hkdf::<Sha256>::new(Some(salt), ikm).expand(info, out.as_mut()).expect("valid HKDF length");
    out
}

/// The content key and base nonce for one message.
fn cek_and_nonce(
    secret: &SecretKey,
    receiver_pub: &[u8],
    sender: &PublicKey,
    sender_bytes: &[u8],
    auth: &[u8],
    salt: &[u8],
) -> (Zeroizing<[u8; 16]>, Zeroizing<[u8; 12]>) {
    let shared = p256::ecdh::diffie_hellman(secret.to_nonzero_scalar(), sender.as_affine());
    let mut info = Vec::with_capacity(14 + 130);
    info.extend_from_slice(b"WebPush: info\0");
    info.extend_from_slice(receiver_pub);
    info.extend_from_slice(sender_bytes);
    let ikm = hkdf::<32>(auth, shared.raw_secret_bytes(), &info);
    (
        hkdf::<16>(salt, ikm.as_ref(), b"Content-Encoding: aes128gcm\0"),
        hkdf::<12>(salt, ikm.as_ref(), b"Content-Encoding: nonce\0"),
    )
}

fn record_nonce(base: &[u8; 12], seq: u64) -> [u8; 12] {
    let mut n = *base;
    for (k, b) in seq.to_be_bytes().iter().enumerate() {
        n[4 + k] ^= b;
    }
    n
}

/// Decrypts an aes128gcm body with the phone's private key and auth secret (WebPushDecrypt.decrypt). A plaintext
/// longer than MAX_PAYLOAD_BYTES is refused (PushError::TooLong).
pub fn decrypt(body: &[u8], secret: &SecretKey, auth: &[u8]) -> Result<Zeroizing<Vec<u8>>, PushError> {
    if body.len() <= 21 {
        return Err(PushError::Header);
    }
    if auth.len() != 16 {
        return Err(PushError::Auth);
    }
    let salt = &body[..16];
    let rs = u32::from_be_bytes([body[16], body[17], body[18], body[19]]) as usize;
    let idlen = body[20] as usize;
    if rs < 18 {
        return Err(PushError::Header);
    }
    if idlen != 65 {
        return Err(PushError::Key);
    }
    if body.len() <= 21 + idlen {
        return Err(PushError::Header);
    }
    let sender_bytes = &body[21..21 + idlen];
    if sender_bytes[0] != 0x04 {
        return Err(PushError::Key);
    }
    let sender = PublicKey::from_sec1_bytes(sender_bytes).map_err(|_| PushError::Key)?;
    let receiver = secret.public_key().to_encoded_point(false);
    let (cek, base) = cek_and_nonce(secret, receiver.as_bytes(), &sender, sender_bytes, auth, salt);
    let cipher = Aes128Gcm::new_from_slice(cek.as_slice()).expect("16-byte key");

    let mut out = Zeroizing::new(Vec::new());
    let mut start = 21 + idlen;
    let mut seq: u64 = 0;
    while start < body.len() {
        let end = start.saturating_add(rs).min(body.len());
        let last = end == body.len();
        let record = &body[start..end];
        if record.len() <= 16 {
            return Err(PushError::Decrypt);
        }
        let (ct, tag) = record.split_at(record.len() - 16);
        let mut plain = Zeroizing::new(ct.to_vec());
        cipher
            .decrypt_in_place_detached(
                Nonce::from_slice(&record_nonce(&base, seq)),
                b"",
                &mut plain,
                Tag::from_slice(tag),
            )
            .map_err(|_| PushError::Decrypt)?;
        let i = plain.iter().rposition(|&b| b != 0).ok_or(PushError::Padding)?;
        if plain[i] != if last { 2 } else { 1 } {
            return Err(PushError::Padding);
        }
        out.extend_from_slice(&plain[..i]);
        // Checked as it grows, so a huge body is refused before it is all decrypted, and a caller can rely on the
        // bound (the iOS extension's C interface promises MAX_PAYLOAD_BYTES is always enough room).
        if out.len() > MAX_PAYLOAD_BYTES {
            return Err(PushError::TooLong);
        }
        start = end;
        seq += 1;
    }
    Ok(out)
}

/// `enc` from the APNs payload: standard base64; base64url and missing padding are accepted too, white space is not
/// (WebPushDecrypt.base64Decode).
pub fn decode_enc(enc: &str) -> Result<Vec<u8>, PushError> {
    if enc.bytes().any(|b| b.is_ascii_whitespace()) {
        return Err(PushError::Base64);
    }
    let t: String = enc
        .trim_end_matches('=')
        .chars()
        .map(|c| match c {
            '-' => '+',
            '_' => '/',
            c => c,
        })
        .collect();
    jscompat::atob(&t).map_err(|_| PushError::Base64)
}

/// decrypt() of the base64 `enc` an iPhone gets.
pub fn decrypt_enc(enc: &str, keys: &PushKeys) -> Result<Zeroizing<Vec<u8>>, PushError> {
    keys.decrypt(&decode_enc(enc)?)
}

/// What the server does (web-push / http_ece aes128gcm): the app never sends pushes; the round-trip harness and tests
/// use this. `p256dh` is the phone's 65-byte public key. `rs` is the record size (the server uses 4096).
pub fn encrypt(plain: &[u8], p256dh: &[u8], auth: &[u8], rs: u32) -> Result<Vec<u8>, PushError> {
    let mut salt = [0u8; 16];
    OsRng.fill_bytes(&mut salt);
    encrypt_with(plain, p256dh, auth, rs, &SecretKey::random(&mut OsRng), &salt)
}

pub(crate) fn encrypt_with(
    plain: &[u8],
    p256dh: &[u8],
    auth: &[u8],
    rs: u32,
    ephemeral: &SecretKey,
    salt: &[u8; 16],
) -> Result<Vec<u8>, PushError> {
    if auth.len() != 16 {
        return Err(PushError::Auth);
    }
    if rs < 18 {
        return Err(PushError::Header);
    }
    if p256dh.len() != 65 || p256dh[0] != 0x04 {
        return Err(PushError::Key);
    }
    let receiver = PublicKey::from_sec1_bytes(p256dh).map_err(|_| PushError::Key)?;
    let keyid = ephemeral.public_key().to_encoded_point(false);
    // The receiver's view of the same secret: ECDH(ephemeral, receiver) with the same info order.
    let shared = p256::ecdh::diffie_hellman(ephemeral.to_nonzero_scalar(), receiver.as_affine());
    let mut info = Vec::with_capacity(144);
    info.extend_from_slice(b"WebPush: info\0");
    info.extend_from_slice(p256dh);
    info.extend_from_slice(keyid.as_bytes());
    let ikm = hkdf::<32>(auth, shared.raw_secret_bytes(), &info);
    let cek = hkdf::<16>(salt, ikm.as_ref(), b"Content-Encoding: aes128gcm\0");
    let base = hkdf::<12>(salt, ikm.as_ref(), b"Content-Encoding: nonce\0");
    let cipher = Aes128Gcm::new_from_slice(cek.as_slice()).expect("16-byte key");

    let mut out = Vec::with_capacity(86 + plain.len() + 17);
    out.extend_from_slice(salt);
    out.extend_from_slice(&rs.to_be_bytes());
    out.push(65);
    out.extend_from_slice(keyid.as_bytes());
    let chunk = rs as usize - 17;
    let mut pieces: Vec<&[u8]> = plain.chunks(chunk).collect();
    if pieces.is_empty() {
        pieces.push(b"");
    }
    let n = pieces.len();
    for (seq, piece) in pieces.into_iter().enumerate() {
        let mut rec = Zeroizing::new(Vec::with_capacity(piece.len() + 17));
        rec.extend_from_slice(piece);
        rec.push(if seq + 1 == n { 2 } else { 1 });
        let tag = cipher
            .encrypt_in_place_detached(Nonce::from_slice(&record_nonce(&base, seq as u64)), b"", &mut rec)
            .expect("AES-GCM seals any record");
        out.extend_from_slice(&rec);
        out.extend_from_slice(&tag);
    }
    Ok(out)
}

// ------------------------------------------------------------------------------------------------ the payload

/// One decrypted push: `{ title, body, tag, url, at, generic?, _ }` (PushPayload.java / PushPayload.swift).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PushPayload {
    pub title: String,
    pub body: String,
    pub tag: String,
    /// Always an address inside the app (`safe_open_path`).
    pub url: String,
    pub generic: String,
    /// Server time in ms, 0 when missing or not a number.
    pub at: i64,
}

/// What a notification shows (PushPayload.display, HearthNotifications.showPush).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PushDisplay {
    /// The cleaned title; "" means keep the alert's own title (the app's name).
    pub title: String,
    /// The cleaned body, "New activity" when there is none, "Missed call" for a ring that is too old.
    pub body: String,
    /// The tag, or "missed-" + tag for a ring that is too old. The notification's thread / replace key.
    pub tag: String,
    pub url: String,
    /// A fresh call ring: ring sound, time-sensitive.
    pub ring: bool,
    /// A ring that is too old: no sound.
    pub missed_call: bool,
    /// What a lock screen that hides contents shows (Android's public version).
    pub public_text: String,
}

#[derive(Debug, Clone)]
enum Jv {
    Str(Vec<u16>),
    Num(f64),
}

struct Bad;

/// The flat-object JSON reader of PushPayload.java, on UTF-16 units as Java strings are.
struct Reader {
    s: Vec<u16>,
    i: usize,
    depth: u32,
}

impl Reader {
    fn object(&mut self) -> Result<Option<HashMap<Vec<u16>, Jv>>, Bad> {
        self.ws();
        if !self.eat(b'{') {
            return Ok(None);
        }
        let mut out = HashMap::new();
        self.ws();
        if self.eat(b'}') {
            return self.end(out).map(Some);
        }
        loop {
            self.ws();
            let key = self.string()?;
            self.ws();
            self.expect(b':')?;
            self.ws();
            match self.top_value()? {
                Some(v) => out.insert(key, v),
                None => out.remove(&key), // last one wins, even a skipped one
            };
            self.ws();
            if self.eat(b',') {
                continue;
            }
            self.expect(b'}')?;
            return self.end(out).map(Some);
        }
    }

    fn end<T>(&mut self, out: T) -> Result<T, Bad> {
        self.ws();
        if self.i != self.s.len() {
            return Err(Bad);
        }
        Ok(out)
    }

    fn top_value(&mut self) -> Result<Option<Jv>, Bad> {
        let c = self.peek()?;
        if c == u16::from(b'"') {
            return Ok(Some(Jv::Str(self.string()?)));
        }
        if c == u16::from(b'-') || (u16::from(b'0')..=u16::from(b'9')).contains(&c) {
            return Ok(Some(Jv::Num(self.number()?)));
        }
        self.skip_value()?;
        Ok(None)
    }

    fn skip_value(&mut self) -> Result<(), Bad> {
        let c = self.peek()?;
        if c == u16::from(b'"') {
            self.string()?;
            return Ok(());
        }
        if c == u16::from(b'-') || (u16::from(b'0')..=u16::from(b'9')).contains(&c) {
            self.number()?;
            return Ok(());
        }
        if c == u16::from(b'{') || c == u16::from(b'[') {
            self.depth += 1;
            if self.depth > 32 {
                return Err(Bad);
            }
            let close = if c == u16::from(b'{') { b'}' } else { b']' };
            self.i += 1;
            self.ws();
            if self.eat(close) {
                self.depth -= 1;
                return Ok(());
            }
            loop {
                self.ws();
                if close == b'}' {
                    self.string()?;
                    self.ws();
                    self.expect(b':')?;
                    self.ws();
                }
                self.skip_value()?;
                self.ws();
                if self.eat(b',') {
                    continue;
                }
                self.expect(close)?;
                self.depth -= 1;
                return Ok(());
            }
        }
        for w in ["true", "false", "null"] {
            let u: Vec<u16> = w.encode_utf16().collect();
            if self.s[self.i..].starts_with(&u) {
                self.i += u.len();
                return Ok(());
            }
        }
        Err(Bad)
    }

    fn string(&mut self) -> Result<Vec<u16>, Bad> {
        self.expect(b'"')?;
        let mut sb = Vec::new();
        loop {
            let c = *self.s.get(self.i).ok_or(Bad)?;
            self.i += 1;
            if c == u16::from(b'"') {
                return Ok(sb);
            }
            if c < 0x20 {
                return Err(Bad);
            }
            if c != u16::from(b'\\') {
                sb.push(c);
                continue;
            }
            let e = *self.s.get(self.i).ok_or(Bad)?;
            self.i += 1;
            let unit = match u8::try_from(e).map_err(|_| Bad)? {
                b'"' => 0x22,
                b'\\' => 0x5c,
                b'/' => 0x2f,
                b'b' => 0x08,
                b'f' => 0x0c,
                b'n' => 0x0a,
                b'r' => 0x0d,
                b't' => 0x09,
                b'u' => {
                    let u = self.s.get(self.i..self.i + 4).ok_or(Bad)?;
                    let v = hex4(u)?;
                    self.i += 4;
                    v
                }
                _ => return Err(Bad),
            };
            sb.push(unit);
        }
    }

    fn number(&mut self) -> Result<f64, Bad> {
        let start = self.i;
        if self.peek()? == u16::from(b'-') {
            self.i += 1;
        }
        while self.i < self.s.len() && b"0123456789.eE+-".iter().any(|&c| u16::from(c) == self.s[self.i]) {
            self.i += 1;
        }
        let text: String = self.s[start..self.i].iter().map(|&u| char::from(u as u8)).collect();
        java_double(&text).ok_or(Bad)
    }

    fn ws(&mut self) {
        while self.i < self.s.len() && matches!(self.s[self.i], 0x20 | 0x09 | 0x0d | 0x0a) {
            self.i += 1;
        }
    }

    fn peek(&self) -> Result<u16, Bad> {
        self.s.get(self.i).copied().ok_or(Bad)
    }

    fn eat(&mut self, c: u8) -> bool {
        if self.s.get(self.i) == Some(&u16::from(c)) {
            self.i += 1;
            true
        } else {
            false
        }
    }

    fn expect(&mut self, c: u8) -> Result<(), Bad> {
        if self.eat(c) {
            Ok(())
        } else {
            Err(Bad)
        }
    }
}

/// Java's `(char) Integer.parseInt(four characters, 16)`, which takes a leading + or -.
fn hex4(u: &[u16]) -> Result<u16, Bad> {
    let (neg, digits) = match u[0] {
        0x2b => (false, &u[1..]),
        0x2d => (true, &u[1..]),
        _ => (false, u),
    };
    let mut v: i32 = 0;
    for &c in digits {
        let d = char::from_u32(u32::from(c)).and_then(|c| c.to_digit(16)).ok_or(Bad)?;
        v = v * 16 + d as i32;
    }
    Ok((if neg { -v } else { v }) as u16)
}

/// Java's Double.valueOf for what number() collects: `[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?`. Too big is infinity.
fn java_double(t: &str) -> Option<f64> {
    let b = t.as_bytes();
    let mut i = usize::from(matches!(b.first(), Some(b'+' | b'-')));
    let int = b[i..].iter().take_while(|c| c.is_ascii_digit()).count();
    i += int;
    let mut frac = 0;
    if b.get(i) == Some(&b'.') {
        i += 1;
        frac = b[i..].iter().take_while(|c| c.is_ascii_digit()).count();
        i += frac;
    }
    if int + frac == 0 {
        return None;
    }
    if matches!(b.get(i), Some(b'e' | b'E')) {
        i += 1;
        if matches!(b.get(i), Some(b'+' | b'-')) {
            i += 1;
        }
        let e = b[i..].iter().take_while(|c| c.is_ascii_digit()).count();
        if e == 0 {
            return None;
        }
        i += e;
    }
    if i != b.len() {
        return None;
    }
    // Rust reads exponents too long for its parser as an error; such a number is 0 or infinity, by its sign.
    t.parse::<f64>().ok().or_else(|| {
        let exp_neg = t.to_ascii_lowercase().split_once('e').is_some_and(|(_, e)| e.starts_with('-'));
        let neg = t.starts_with('-');
        let mag = if exp_neg { 0.0 } else { f64::INFINITY };
        Some(if neg { -mag } else { mag })
    })
}

impl PushPayload {
    /// PushPayload.parse: None for anything that is not a JSON object of at most 4096 bytes with a valid tag.
    /// Unknown keys are skipped whatever they hold; text is kept as sent (display() cleans it).
    pub fn parse(utf8: &[u8]) -> Option<PushPayload> {
        if utf8.is_empty() || utf8.len() > MAX_PAYLOAD_BYTES {
            return None;
        }
        let mut r = Reader { s: String::from_utf8_lossy(utf8).encode_utf16().collect(), i: 0, depth: 0 };
        let m = r.object().ok()??;
        let get = |k: &str| m.get(&k.encode_utf16().collect::<Vec<u16>>());
        let text = |k: &str| match get(k) {
            Some(Jv::Str(s)) => String::from_utf16_lossy(s),
            _ => String::new(),
        };
        let tag = text("tag");
        if !valid_tag(&tag) {
            return None;
        }
        // Java's (long) of a double: toward zero, clamped; NaN and infinity are 0 here.
        let at = match get("at") {
            Some(Jv::Num(d)) if d.is_finite() => *d as i64,
            _ => 0,
        };
        Some(PushPayload {
            title: text("title"),
            body: text("body"),
            url: safe_open_path(&text("url")).to_string(),
            generic: text("generic"),
            tag,
            at: at.max(0),
        })
    }

    /// A call ring ("call:<room>").
    pub fn is_call(&self) -> bool {
        self.tag.starts_with("call:")
    }

    /// What the notification shows at `now` (ms).
    pub fn display(&self, now: i64) -> PushDisplay {
        let call = self.is_call();
        let fresh = !call || fresh_call(self.at, now);
        let missed = call && !fresh;
        let mut body = if missed { "Missed call".to_string() } else { clean(&self.body, 240) };
        if body.is_empty() {
            body = "New activity".into();
        }
        let mut public_text = if missed { "Missed call".to_string() } else { clean(&self.generic, 60) };
        if public_text.is_empty() {
            public_text = if self.generic.is_empty() { body.clone() } else { "New activity".into() };
        }
        PushDisplay {
            title: clean(&self.title, 120),
            body,
            tag: if missed { format!("missed-{}", self.tag) } else { self.tag.clone() },
            url: self.url.clone(),
            ring: call && fresh,
            missed_call: missed,
            public_text,
        }
    }
}

impl PushDisplay {
    /// The notification as compact JSON, for the iOS extension's C interface:
    /// `{"title","body","tag","url","ring","missedCall","publicText"}`.
    pub fn to_json(&self) -> String {
        serde_json::json!({
            "title": self.title, "body": self.body, "tag": self.tag, "url": self.url,
            "ring": self.ring, "missedCall": self.missed_call, "publicText": self.public_text,
        })
        .to_string()
    }
}

/// `^[A-Za-z0-9:_-]{1,100}$`
pub fn valid_tag(tag: &str) -> bool {
    (1..=100).contains(&tag.len()) && tag.bytes().all(|c| c.is_ascii_alphanumeric() || matches!(c, b':' | b'_' | b'-'))
}

fn id64(s: &str) -> bool {
    (1..=64).contains(&s.len()) && s.bytes().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
}

/// `^/(#(?:m|c|d)/[a-z0-9]{1,64}|#call/(?:dm:)?[a-z0-9]{1,64}|#updates|#study|#scheduled)?$`
fn open_ok(url: &str) -> bool {
    let Some(rest) = url.strip_prefix('/') else { return false };
    if matches!(rest, "" | "#updates" | "#study" | "#scheduled") {
        return true;
    }
    if let Some(id) = rest.strip_prefix("#m/").or_else(|| rest.strip_prefix("#c/")).or_else(|| rest.strip_prefix("#d/"))
    {
        return id64(id);
    }
    if let Some(room) = rest.strip_prefix("#call/") {
        return id64(room.strip_prefix("dm:").unwrap_or(room)) || id64(room);
    }
    false
}

/// url when it is "/" or one of the app's own links, else "/". A notification never opens anything else.
pub fn safe_open_path(url: &str) -> &str {
    if open_ok(url) {
        url
    } else {
        "/"
    }
}

/// Where a ringing call's notification (tag "call:<room>") leads: "/#call/<room>", or None for any other tag.
pub fn ringing_call_path(tag: &str) -> Option<String> {
    let path = format!("/#call/{}", tag.strip_prefix("call:")?);
    open_ok(&path).then_some(path)
}

/// `^B[A-Za-z0-9_-]{86}$`: a server's VAPID key (uncompressed P-256, base64url).
pub fn valid_vapid(key: &str) -> bool {
    key.len() == 87 && key.starts_with('B') && key.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-')
}

/// The push key name for one server: "o" and 16 hex characters of SHA-256(origin); "" without a server.
pub fn instance_for(origin: &str) -> String {
    if origin.is_empty() {
        return String::new();
    }
    format!("o{}", hex::encode(&Sha256::digest(origin.as_bytes())[..8]))
}

/// Which Android notification channel a tag goes to.
pub fn channel_for(tag: &str) -> &'static str {
    if tag.starts_with("call:") {
        "calls"
    } else if tag.starts_with("c:") || tag.starts_with("d:") {
        "messages"
    } else {
        "activity"
    }
}

/// A call push sent at `at` (server time) still rings at `now`.
pub fn fresh_call(at: i64, now: i64) -> bool {
    at > 0 && now.wrapping_sub(at) <= CALL_FRESH_MS && at.wrapping_sub(now) <= CLOCK_SKEW_MS
}

fn java_trim(s: &str) -> &str {
    s.trim_matches(|c: char| c <= ' ')
}

/// PushPolicy.clean: no control characters or direction marks (which could make a name read as something else),
/// trimmed, runs of spaces made one, and at most `max` code points (cut with "…").
pub fn clean(s: &str, max: usize) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        let cp = c as u32;
        if cp <= 0x1f || cp == 0x7f || (0x80..=0x9f).contains(&cp) {
            out.push(' ');
        } else if !(cp == 0x200e || cp == 0x200f || (0x202a..=0x202e).contains(&cp) || (0x2066..=0x2069).contains(&cp))
        {
            out.push(c);
        }
    }
    let mut squeezed = String::with_capacity(out.len());
    for c in java_trim(&out).chars() {
        if !(c == ' ' && squeezed.ends_with(' ')) {
            squeezed.push(c);
        }
    }
    if max < 1 {
        return String::new();
    }
    if squeezed.chars().count() <= max {
        return squeezed;
    }
    let cut: String = squeezed.chars().take(max - 1).collect();
    format!("{}\u{2026}", java_trim(&cut))
}

/// The parts of an APNs push the app reads (server/apns.js apnsBody): the encrypted `enc` and the routing fields
/// beside it, which only say where to go (the real ones are inside `enc`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ApnsPush {
    pub enc: String,
    pub tag: Option<String>,
}

/// Reads an APNs body: version 1 with `enc` in it, or None.
pub fn parse_apns(json: &[u8]) -> Option<ApnsPush> {
    let v: serde_json::Value = serde_json::from_slice(json).ok()?;
    if v.get("v")?.as_u64()? != 1 {
        return None;
    }
    let enc = v.get("enc")?.as_str()?.to_string();
    let tag = v.get("tag").and_then(|t| t.as_str()).filter(|t| valid_tag(t)).map(str::to_string);
    Some(ApnsPush { enc, tag })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tests::vectors;
    use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
    use serde_json::Value;

    fn url(s: &str) -> Vec<u8> {
        URL_SAFE_NO_PAD.decode(s.trim_end_matches('=')).unwrap()
    }
    fn repo_file(rel: &str) -> Value {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../..").join(rel);
        serde_json::from_str(&std::fs::read_to_string(&path).unwrap()).unwrap()
    }

    #[test]
    fn decrypts_the_apns_fixture() {
        let v = repo_file("test/fixtures/apns-enc-vector.json");
        let keys =
            PushKeys::from_parts(&url(v["privateKey"].as_str().unwrap()), &url(v["auth"].as_str().unwrap())).unwrap();
        assert_eq!(keys.p256dh(), v["publicKey"].as_str().unwrap());
        let apns = parse_apns(v["apnsBody"].as_str().unwrap().as_bytes()).unwrap();
        assert_eq!(apns.tag.as_deref(), Some("d:abc"));
        let plain = decrypt_enc(&apns.enc, &keys).unwrap();
        assert_eq!(std::str::from_utf8(&plain).unwrap(), v["plaintext"].as_str().unwrap());
        let p = PushPayload::parse(&plain).unwrap();
        assert_eq!(
            (p.title.as_str(), p.tag.as_str(), p.url.as_str(), p.at),
            ("Alex", "d:abc", "/#m/42", 1_790_000_000_000)
        );
    }

    #[test]
    fn decrypts_hearthkits_node_vectors() {
        let v = repo_file("mobile/ios-native/HearthKit/Tests/HearthKitTests/Resources/node-vector.json");
        for which in ["single", "records"] {
            let c = &v[which];
            let keys = PushKeys::from_parts(&url(c["d"].as_str().unwrap()), &url(c["s16"].as_str().unwrap())).unwrap();
            assert_eq!(keys.p256dh(), c["p256dh"].as_str().unwrap());
            let plain = decrypt_enc(c["ciphertext"].as_str().unwrap(), &keys).unwrap();
            assert_eq!(std::str::from_utf8(&plain).unwrap(), v["plaintext"].as_str().unwrap(), "{which}");
        }
    }

    fn keys_of(c: &Value) -> PushKeys {
        PushKeys::from_parts(&url(c["d"].as_str().unwrap()), &url(c["auth"].as_str().unwrap())).unwrap()
    }

    #[test]
    fn web_push_vectors() {
        let v = vectors("push.json");
        for c in v["decrypt"].as_array().unwrap() {
            let keys = keys_of(&v["phones"][c["phone"].as_str().unwrap()]);
            let plain = decrypt_enc(c["enc"].as_str().unwrap(), &keys).unwrap();
            assert_eq!(hex::encode(&plain[..]), c["plain"].as_str().unwrap(), "{}", c["name"]);
        }
        for c in v["reject"].as_array().unwrap() {
            let keys = keys_of(&v["phones"][c["phone"].as_str().unwrap()]);
            let r = decrypt_enc(c["enc"].as_str().unwrap(), &keys);
            assert!(r.is_err(), "{} decrypted", c["name"]);
        }
    }

    #[test]
    fn apns_bodies_the_server_sends_open_and_read() {
        let v = vectors("push.json");
        let list = v["apns"].as_array().unwrap();
        assert!(list.len() >= 3);
        for c in list {
            let name = c["name"].as_str().unwrap();
            let keys = keys_of(&v["phones"][c["phone"].as_str().unwrap()]);
            let body = c["json"].as_str().unwrap();
            let apns = parse_apns(body.as_bytes()).unwrap_or_else(|| panic!("{name}: parse_apns"));
            let plain = decrypt_enc(&apns.enc, &keys).unwrap();
            assert_eq!(hex::encode(&plain[..]), c["plain"].as_str().unwrap(), "{name}");
            assert!(plain.len() <= MAX_PAYLOAD_BYTES);
            let p = PushPayload::parse(&plain).unwrap_or_else(|| panic!("{name}: PushPayload"));
            assert_eq!(apns.tag.as_deref(), Some(p.tag.as_str()), "{name}: the routing tag is the one inside");
        }
    }

    #[test]
    fn payloads_read_as_the_android_app_reads_them() {
        let v = vectors("push.json");
        let now = v["now"].as_i64().unwrap();
        for c in v["payloads"].as_array().unwrap() {
            let input = hex::decode(c["in"].as_str().unwrap()).unwrap();
            let got = PushPayload::parse(&input).map(|p| {
                let d = p.display(now);
                serde_json::json!({
                    "title": p.title, "body": p.body, "tag": p.tag, "url": p.url, "at": p.at.to_string(), "generic": p.generic,
                    "show": { "title": d.title, "body": d.body, "tag": d.tag, "ring": d.ring, "missed": d.missed_call, "public": d.public_text },
                })
            });
            assert_eq!(got.unwrap_or(Value::Null), c["out"], "{}", c["in"]);
        }
        for c in v["clean"].as_array().unwrap() {
            let max = c["max"].as_u64().unwrap() as usize;
            assert_eq!(clean(c["in"].as_str().unwrap(), max), c["out"].as_str().unwrap(), "{}", c["in"]);
        }
        for c in v["policy"].as_array().unwrap() {
            let s = c["in"].as_str().unwrap();
            assert_eq!(safe_open_path(s), c["open"].as_str().unwrap(), "{s}");
            assert_eq!(valid_tag(s), c["tag"].as_bool().unwrap(), "{s}");
            assert_eq!(valid_vapid(s), c["vapid"].as_bool().unwrap(), "{s}");
            assert_eq!(instance_for(s), c["instance"].as_str().unwrap(), "{s}");
            assert_eq!(ringing_call_path(s), c["ring"].as_str().map(str::to_string), "{s}");
            assert_eq!(channel_for(s), c["channel"].as_str().unwrap(), "{s}");
        }
        for c in v["fresh"].as_array().unwrap() {
            let n = |k: &str| c[k].as_str().unwrap().parse::<i64>().unwrap();
            assert_eq!(fresh_call(n("at"), n("now")), c["ok"].as_bool().unwrap(), "{c}");
        }
    }

    #[test]
    fn round_trip_records_and_hostile_bodies() {
        let keys = PushKeys::generate();
        assert_eq!(keys.p256dh().len(), 87);
        let pk = keys.public_bytes();
        for (len, rs) in [(0usize, 4096u32), (1, 18), (100, 18), (300, 100), (83, 100), (84, 100), (4000, 4096)] {
            let plain: Vec<u8> = (0..len).map(|i| i as u8).collect();
            let body = encrypt(&plain, &pk, keys.auth.as_ref(), rs).unwrap();
            assert_eq!(&keys.decrypt(&body).unwrap()[..], &plain[..], "len {len} rs {rs}");
            for cut in [0, 1, 21, 86, 87, body.len() - 1] {
                assert!(keys.decrypt(&body[..cut.min(body.len())]).is_err() || cut >= body.len());
            }
            let mut bad = body.clone();
            *bad.last_mut().unwrap() ^= 1;
            assert_eq!(keys.decrypt(&bad).unwrap_err(), PushError::Decrypt);
        }
        let body = encrypt(b"x", &pk, keys.auth.as_ref(), 4096).unwrap();
        assert_eq!(decrypt(&body, &keys.secret, &[0u8; 15]).unwrap_err(), PushError::Auth);
        let mut small_rs = body.clone();
        small_rs[16..20].copy_from_slice(&17u32.to_be_bytes());
        assert_eq!(keys.decrypt(&small_rs).unwrap_err(), PushError::Header);
        let mut idlen = body.clone();
        idlen[20] = 64;
        assert_eq!(keys.decrypt(&idlen).unwrap_err(), PushError::Key);
        let mut off_curve = body.clone();
        off_curve[22] ^= 1;
        assert_eq!(keys.decrypt(&off_curve).unwrap_err(), PushError::Key);
        let other = PushKeys::generate();
        assert_eq!(other.decrypt(&body).unwrap_err(), PushError::Decrypt, "another phone");
        assert_eq!(decode_enc("a b").unwrap_err(), PushError::Base64);
        assert_eq!(decode_enc("aGk===").unwrap(), b"hi");
        assert_eq!(decode_enc("-_8").unwrap(), [0xfb, 0xff]);
        assert!(PushKeys::from_parts(&[0u8; 32], &[0u8; 16]).is_err(), "zero is not a private key");
        assert!(encrypt(b"x", &pk[1..], keys.auth.as_ref(), 4096).is_err());
        assert_eq!(parse_apns(br#"{"v":2,"enc":"x"}"#), None);
        assert_eq!(parse_apns(b"[]"), None);
    }

    /// A small fuzz run in every `cargo test`: mutated pushes and payloads must give an error or a value, never a panic.
    #[test]
    fn mutated_input_never_panics() {
        let v = vectors("push.json");
        let mut rng = crate::jscompat::fuzz::Rng(0x5eed_1234);
        let keys = keys_of(&v["phones"]["a"]);
        let bodies: Vec<Vec<u8>> =
            v["decrypt"].as_array().unwrap().iter().map(|c| decode_enc(c["enc"].as_str().unwrap()).unwrap()).collect();
        let payloads: Vec<Vec<u8>> =
            v["payloads"].as_array().unwrap().iter().map(|c| hex::decode(c["in"].as_str().unwrap()).unwrap()).collect();
        for i in 0..20_000 {
            let mut b = bodies[i % bodies.len()].clone();
            rng.mutate(&mut b);
            let _ = keys.decrypt(&b);
            let mut p = payloads[i % payloads.len()].clone();
            rng.mutate(&mut p);
            if let Some(x) = PushPayload::parse(&p) {
                let d = x.display(rng.next() as i64);
                assert!(open_ok(&d.url));
                assert!(d.title.chars().count() <= 120 && d.body.chars().count() <= 240);
            }
            let _ = decode_enc(&String::from_utf8_lossy(&p));
            let _ = parse_apns(&p);
        }
    }
}
