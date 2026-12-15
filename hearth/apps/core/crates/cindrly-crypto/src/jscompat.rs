//! What JavaScript does with a value, where a format depends on it: `atob`, `String(x)`, `+x`, `trim()`,
//! `slice()` on UTF-16 units, `JSON.stringify` and `JSON.parse(new TextDecoder().decode(bytes))`.
//!
//! The web client's attachment, background and vault code (attachments.js, secure.js cleanLook, e2ee.js padded) runs
//! these on data a sender chose, so the native app has to give the same answer for every input, odd ones included.
//! Used by files.rs, blobs.rs and push.rs, and its JSON.parse (parse_text) by every format that decrypts a payload.
//!
//! Two differences cannot be avoided, and both are only in what a value holds, never in whether it opens:
//! - A Rust string cannot hold half of a UTF-16 surrogate pair. Where JavaScript would keep a lone half (a `slice` that
//!   cuts a pair, or a `"\ud800"` escape in JSON), the result here has U+FFFD instead, which is what JavaScript's own
//!   `toWellFormed()` gives and what a page shows for it.
//! - A JSON value cannot hold Infinity. A number too large for a double (`1e400`), which JSON.parse reads as
//!   ±Infinity, reads here as null, what JSON.stringify writes for it.

use crate::Error;
use serde_json::{Map, Number, Value};
use zeroize::Zeroizing;

/// WHATWG forgiving-base64 decode (`atob`): ASCII white space is ignored, the `=` padding may be left out, and bits
/// left over in the last character are dropped. Anything else that is not standard base64 is refused.
pub fn atob(s: &str) -> Result<Vec<u8>, Error> {
    let mut chars: Vec<u8> = s.bytes().filter(|b| !matches!(b, b'\t' | b'\n' | b'\x0c' | b'\r' | b' ')).collect();
    if chars.len().is_multiple_of(4) {
        for _ in 0..2 {
            if chars.last() == Some(&b'=') {
                chars.pop();
            }
        }
    }
    if chars.len() % 4 == 1 {
        return Err(Error::Format("base64"));
    }
    let mut out = Vec::with_capacity(chars.len() * 3 / 4);
    let mut acc: u32 = 0;
    let mut bits = 0;
    for c in chars {
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            _ => return Err(Error::Format("base64")),
        };
        acc = (acc << 6) | u32::from(v);
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((acc >> bits) as u8);
            acc &= (1 << bits) - 1;
        }
    }
    Ok(out)
}

/// `Number.prototype.toString()` for a finite or non-finite double.
pub fn number_to_string(x: f64) -> String {
    if x.is_nan() {
        return "NaN".into();
    }
    if x == 0.0 {
        return "0".into();
    }
    if x.is_infinite() {
        return if x > 0.0 { "Infinity".into() } else { "-Infinity".into() };
    }
    if x < 0.0 {
        return format!("-{}", number_to_string(-x));
    }
    // JavaScript takes the fewest digits that read back as the same double and, of those, the ones closest to it.
    // Rust's `{:e}` gives the fewest digits but not always the closest (2208545687094781.2 came out as ...781.3), so
    // the number is then written again, correctly rounded, to exactly that many digits.
    let shortest = format!("{x:e}");
    let k = shortest.split_once('e').expect("{:e} has an exponent").0.chars().filter(|c| *c != '.').count();
    let e = format!("{:.*e}", k - 1, x);
    let (mant, exp) = e.split_once('e').expect("{:e} has an exponent");
    let digits: String = mant.chars().filter(|c| *c != '.').collect();
    let k = digits.len() as i32;
    let n = exp.parse::<i32>().expect("{:e} exponent is a number") + 1;
    if k <= n && n <= 21 {
        format!("{digits}{}", "0".repeat((n - k) as usize))
    } else if 0 < n && n <= 21 {
        format!("{}.{}", &digits[..n as usize], &digits[n as usize..])
    } else if -6 < n && n <= 0 {
        format!("0.{}{digits}", "0".repeat((-n) as usize))
    } else {
        let sign = if n - 1 < 0 { '-' } else { '+' };
        let e = (n - 1).abs();
        if k == 1 {
            format!("{digits}e{sign}{e}")
        } else {
            format!("{}.{}e{sign}{e}", &digits[..1], &digits[1..])
        }
    }
}

/// White space as `String.prototype.trim()` and `+"..."` see it (WhiteSpace and LineTerminator).
pub fn is_js_space(c: char) -> bool {
    matches!(
        c,
        '\u{9}' | '\u{a}' | '\u{b}' | '\u{c}' | '\u{d}' | ' ' | '\u{a0}' | '\u{1680}' | '\u{2000}'
            ..='\u{200a}' | '\u{2028}' | '\u{2029}' | '\u{202f}' | '\u{205f}' | '\u{3000}' | '\u{feff}'
    )
}

/// `s.trim()`.
pub fn trim(s: &str) -> &str {
    s.trim_matches(is_js_space)
}

/// `s.slice(0, n)` counted in UTF-16 units, then `toWellFormed()` (a cut surrogate pair becomes U+FFFD).
pub fn slice_utf16(s: &str, n: usize) -> String {
    let mut units = 0;
    let mut out = String::new();
    for c in s.chars() {
        let w = c.len_utf16();
        if units + w > n {
            if units < n {
                out.push('\u{fffd}'); // the high half of a pair that does not fit
            }
            break;
        }
        units += w;
        out.push(c);
    }
    out
}

/// StringToNumber: what `+"..."` gives.
fn string_to_number(s: &str) -> f64 {
    let t = trim(s);
    if t.is_empty() {
        return 0.0;
    }
    match t {
        "Infinity" | "+Infinity" => return f64::INFINITY,
        "-Infinity" => return f64::NEG_INFINITY,
        _ => {}
    }
    let radix = match t.get(..2) {
        Some("0x" | "0X") => 16,
        Some("0o" | "0O") => 8,
        Some("0b" | "0B") => 2,
        _ => 10,
    };
    if radix != 10 {
        let digits = &t[2..];
        if digits.is_empty() {
            return f64::NAN;
        }
        let mut v = 0f64;
        for c in digits.chars() {
            match c.to_digit(radix) {
                Some(d) => v = v * f64::from(radix) + f64::from(d),
                None => return f64::NAN,
            }
        }
        return v;
    }
    // StrDecimalLiteral: [+-] (digits [. digits?] | . digits) ([eE] [+-] digits)?
    let b = t.as_bytes();
    let mut i = 0;
    if matches!(b.first(), Some(b'+' | b'-')) {
        i += 1;
    }
    let int_start = i;
    while i < b.len() && b[i].is_ascii_digit() {
        i += 1;
    }
    let mut digits = i - int_start;
    if i < b.len() && b[i] == b'.' {
        i += 1;
        let frac_start = i;
        while i < b.len() && b[i].is_ascii_digit() {
            i += 1;
        }
        digits += i - frac_start;
    }
    if digits == 0 {
        return f64::NAN;
    }
    if i < b.len() && (b[i] == b'e' || b[i] == b'E') {
        i += 1;
        if i < b.len() && (b[i] == b'+' || b[i] == b'-') {
            i += 1;
        }
        let exp_start = i;
        while i < b.len() && b[i].is_ascii_digit() {
            i += 1;
        }
        if i == exp_start {
            return f64::NAN;
        }
    }
    if i != b.len() {
        return f64::NAN;
    }
    t.parse::<f64>().unwrap_or(f64::NAN)
}

/// `+x` (ToNumber) for a value from JSON.
pub fn to_number(v: &Value) -> f64 {
    match v {
        Value::Null => 0.0,
        Value::Bool(b) => f64::from(u8::from(*b)),
        Value::Number(n) => n.as_f64().unwrap_or(f64::NAN),
        Value::String(s) => string_to_number(s),
        Value::Array(_) => string_to_number(&to_js_string(v)),
        Value::Object(_) => f64::NAN,
    }
}

/// `String(x)` for a value from JSON.
pub fn to_js_string(v: &Value) -> String {
    match v {
        Value::Null => "null".into(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => number_to_string(n.as_f64().unwrap_or(f64::NAN)),
        Value::String(s) => s.clone(),
        Value::Array(a) => {
            a.iter().map(|x| if x.is_null() { String::new() } else { to_js_string(x) }).collect::<Vec<_>>().join(",")
        }
        Value::Object(_) => "[object Object]".into(),
    }
}

/// JavaScript truthiness of a value from JSON.
pub fn truthy(v: &Value) -> bool {
    match v {
        Value::Null => false,
        Value::Bool(b) => *b,
        Value::Number(n) => n.as_f64().is_some_and(|x| x != 0.0 && !x.is_nan()),
        Value::String(s) => !s.is_empty(),
        Value::Array(_) | Value::Object(_) => true,
    }
}

/// A double as a JSON value the way JSON.stringify writes it: a whole number as an integer, a non-finite one as null.
pub fn num(x: f64) -> Value {
    if !x.is_finite() {
        return Value::Null;
    }
    if x.fract() == 0.0 && x.abs() < 9_007_199_254_740_992.0 {
        // -0 reads back as 0, as JSON.stringify(-0) is "0".
        return Value::Number(Number::from(x as i64));
    }
    Number::from_f64(x).map(Value::Number).unwrap_or(Value::Null)
}

fn quote(s: &str, out: &mut String) {
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\u{8}' => out.push_str("\\b"),
            '\u{c}' => out.push_str("\\f"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
}

fn stringify_into(v: &Value, out: &mut String) {
    match v {
        Value::Null => out.push_str("null"),
        Value::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
        Value::Number(n) => match n.as_f64() {
            Some(x) if x.is_finite() => {
                // Integers that do not fit a double exactly are written as JavaScript would after reading them.
                if let Some(i) = n.as_i64().filter(|i| i.unsigned_abs() < (1 << 53)) {
                    out.push_str(&i.to_string());
                    return;
                }
                out.push_str(&number_to_string(x))
            }
            _ => out.push_str("null"),
        },
        Value::String(s) => quote(s, out),
        Value::Array(a) => {
            out.push('[');
            for (i, x) in a.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                stringify_into(x, out);
            }
            out.push(']');
        }
        Value::Object(m) => {
            out.push('{');
            // A JavaScript object lists its array-index keys ("0", "17", ...) first, in numeric order, then the others
            // in the order they were added.
            let mut index: Vec<(u32, &String, &Value)> =
                m.iter().filter_map(|(k, x)| array_index(k).map(|n| (n, k, x))).collect();
            index.sort_by_key(|e| e.0);
            let rest = m.iter().filter(|(k, _)| array_index(k).is_none());
            for (i, (k, x)) in index.into_iter().map(|(_, k, x)| (k, x)).chain(rest).enumerate() {
                if i > 0 {
                    out.push(',');
                }
                quote(k, out);
                out.push(':');
                stringify_into(x, out);
            }
            out.push('}');
        }
    }
}

/// A key JavaScript treats as an array index: "0" or digits without a leading zero, below 2^32 - 1.
fn array_index(k: &str) -> Option<u32> {
    if k.is_empty() || k.len() > 10 || !k.bytes().all(|b| b.is_ascii_digit()) || (k.len() > 1 && k.starts_with('0')) {
        return None;
    }
    k.parse::<u64>().ok().filter(|&n| n < u64::from(u32::MAX)).map(|n| n as u32)
}

/// `JSON.stringify(v)`, keys in the order a JavaScript object would hold them: array indexes first, then the rest in
/// the order the map holds them (serde_json's preserve_order keeps insertion order, as JSON.parse does).
pub fn stringify(v: &Value) -> String {
    let mut out = String::new();
    stringify_into(v, &mut out);
    out
}

/// `new TextDecoder().decode(bytes)`: bad UTF-8 becomes U+FFFD and a leading byte-order mark is dropped.
pub fn decode_text(bytes: &[u8]) -> Zeroizing<String> {
    let text = String::from_utf8_lossy(bytes);
    Zeroizing::new(text.strip_prefix('\u{feff}').unwrap_or(&text).to_string())
}

/// `JSON.parse(new TextDecoder().decode(bytes))`: bad UTF-8 becomes U+FFFD and a leading byte-order mark is dropped.
/// What it accepts is what JSON.parse accepts (see [`json_parse`]). Every decrypted payload goes through this one
/// parser (channel and group messages, DMs, tags, vault items, backgrounds), so formats never disagree.
pub fn parse_text(bytes: &[u8]) -> Result<Value, Error> {
    json_parse(&decode_text(bytes))
}

/// How deep arrays and objects may nest. JSON.parse has no fixed limit; this one only keeps dropping and printing the
/// value (both recursive) well inside a small thread stack, such as the iOS notification extension's. No Cindrly
/// client nests a payload more than a few levels.
pub const MAX_JSON_DEPTH: usize = 1000;

enum Frame {
    Array(Vec<Value>),
    Object(Map<String, Value>, String),
}

struct Reader<'a> {
    s: &'a str,
    b: &'a [u8],
    i: usize,
}

const BAD: Error = Error::Invalid("JSON");

impl Reader<'_> {
    fn ws(&mut self) {
        while matches!(self.b.get(self.i), Some(b' ' | b'\t' | b'\n' | b'\r')) {
            self.i += 1;
        }
    }

    fn eat(&mut self, c: u8) -> Result<(), Error> {
        if self.b.get(self.i) == Some(&c) {
            self.i += 1;
            Ok(())
        } else {
            Err(BAD)
        }
    }

    fn hex4(&mut self) -> Result<u32, Error> {
        let h = self.s.get(self.i..self.i + 4).ok_or(BAD)?;
        if !h.bytes().all(|c| c.is_ascii_hexdigit()) {
            return Err(BAD);
        }
        self.i += 4;
        u32::from_str_radix(h, 16).map_err(|_| BAD)
    }

    /// A string, the opening quote next. A lone surrogate escape becomes U+FFFD (module doc).
    fn string(&mut self) -> Result<String, Error> {
        self.eat(b'"')?;
        let mut out = String::new();
        loop {
            let start = self.i;
            while matches!(self.b.get(self.i), Some(&c) if c >= 0x20 && c != b'"' && c != b'\\') {
                self.i += 1;
            }
            // Only ASCII bytes stop the run, so both ends are character boundaries.
            out.push_str(&self.s[start..self.i]);
            match self.b.get(self.i) {
                Some(b'"') => {
                    self.i += 1;
                    return Ok(out);
                }
                Some(b'\\') => {
                    self.i += 1;
                    let e = *self.b.get(self.i).ok_or(BAD)?;
                    self.i += 1;
                    match e {
                        b'"' => out.push('"'),
                        b'\\' => out.push('\\'),
                        b'/' => out.push('/'),
                        b'b' => out.push('\u{8}'),
                        b'f' => out.push('\u{c}'),
                        b'n' => out.push('\n'),
                        b'r' => out.push('\r'),
                        b't' => out.push('\t'),
                        b'u' => {
                            let u = self.hex4()?;
                            let c = if (0xd800..0xdc00).contains(&u) && self.s[self.i..].starts_with("\\u") {
                                let save = self.i;
                                self.i += 2;
                                let lo = self.hex4()?;
                                if (0xdc00..0xe000).contains(&lo) {
                                    char::from_u32(0x10000 + ((u - 0xd800) << 10) + (lo - 0xdc00))
                                } else {
                                    // Not a pair: this half alone, and the next escape read on its own.
                                    self.i = save;
                                    None
                                }
                            } else {
                                char::from_u32(u)
                            };
                            out.push(c.unwrap_or('\u{fffd}'));
                        }
                        _ => return Err(BAD),
                    }
                }
                // End of text, or a control character JSON does not allow unescaped.
                _ => return Err(BAD),
            }
        }
    }

    /// A number as JSON.parse reads it. One too large for a double reads as null (module doc).
    fn number(&mut self) -> Result<Value, Error> {
        let start = self.i;
        let digits = |r: &mut Self| {
            let s = r.i;
            while matches!(r.b.get(r.i), Some(c) if c.is_ascii_digit()) {
                r.i += 1;
            }
            r.i - s
        };
        if self.b.get(self.i) == Some(&b'-') {
            self.i += 1;
        }
        match self.b.get(self.i) {
            Some(b'0') => self.i += 1,
            Some(b'1'..=b'9') => {
                digits(self);
            }
            _ => return Err(BAD),
        }
        if self.b.get(self.i) == Some(&b'.') {
            self.i += 1;
            if digits(self) == 0 {
                return Err(BAD);
            }
        }
        if matches!(self.b.get(self.i), Some(b'e' | b'E')) {
            self.i += 1;
            if matches!(self.b.get(self.i), Some(b'+' | b'-')) {
                self.i += 1;
            }
            if digits(self) == 0 {
                return Err(BAD);
            }
        }
        let token = &self.s[start..self.i];
        // Whole numbers that fit stay integers (as serde_json keeps them); everything else is the double JSON.parse
        // reads, correctly rounded (Rust's parse is; serde_json's own float reading can be one unit off).
        if !token.contains(['.', 'e', 'E']) && token != "-0" {
            if let Ok(i) = token.parse::<i64>() {
                return Ok(Value::Number(i.into()));
            }
            if let Ok(u) = token.parse::<u64>() {
                return Ok(Value::Number(u.into()));
            }
        }
        let x: f64 = token.parse().map_err(|_| BAD)?;
        Ok(Number::from_f64(x).map_or(Value::Null, Value::Number))
    }

    fn literal(&mut self, word: &str, v: Value) -> Result<Value, Error> {
        if self.s[self.i..].starts_with(word) {
            self.i += word.len();
            Ok(v)
        } else {
            Err(BAD)
        }
    }
}

/// `JSON.parse(text)`: the same grammar (ECMA-404, white space being space, tab, CR and LF), the last of repeated keys
/// wins at the first one's place, and nothing JSON.parse reads is refused except nesting deeper than
/// [`MAX_JSON_DEPTH`]. Lone surrogates and out-of-range numbers: see the module doc. Not recursive.
pub fn json_parse(text: &str) -> Result<Value, Error> {
    let mut r = Reader { s: text, b: text.as_bytes(), i: 0 };
    let mut stack: Vec<Frame> = Vec::new();
    loop {
        r.ws();
        let opens = matches!(r.b.get(r.i), Some(b'{' | b'['));
        if opens && stack.len() >= MAX_JSON_DEPTH {
            return Err(Error::Invalid("JSON nested too deep"));
        }
        let mut v = match r.b.get(r.i).ok_or(BAD)? {
            b'{' => {
                r.i += 1;
                r.ws();
                if r.b.get(r.i) == Some(&b'}') {
                    r.i += 1;
                    Value::Object(Map::new())
                } else {
                    let k = r.string()?;
                    r.ws();
                    r.eat(b':')?;
                    stack.push(Frame::Object(Map::new(), k));
                    continue;
                }
            }
            b'[' => {
                r.i += 1;
                r.ws();
                if r.b.get(r.i) == Some(&b']') {
                    r.i += 1;
                    Value::Array(Vec::new())
                } else {
                    stack.push(Frame::Array(Vec::new()));
                    continue;
                }
            }
            b'"' => Value::String(r.string()?),
            b't' => r.literal("true", Value::Bool(true))?,
            b'f' => r.literal("false", Value::Bool(false))?,
            b'n' => r.literal("null", Value::Null)?,
            _ => r.number()?,
        };
        // Hand the finished value to the array or object it is in, closing every one that ends here.
        loop {
            match stack.last_mut() {
                None => {
                    r.ws();
                    return if r.i == r.b.len() { Ok(v) } else { Err(BAD) };
                }
                Some(Frame::Array(a)) => {
                    a.push(v);
                    r.ws();
                    match r.b.get(r.i) {
                        Some(b',') => {
                            r.i += 1;
                            break;
                        }
                        Some(b']') => {
                            r.i += 1;
                            let Some(Frame::Array(a)) = stack.pop() else { unreachable!() };
                            v = Value::Array(a);
                        }
                        _ => return Err(BAD),
                    }
                }
                Some(Frame::Object(m, k)) => {
                    m.insert(std::mem::take(k), v);
                    r.ws();
                    match r.b.get(r.i) {
                        Some(b',') => {
                            r.i += 1;
                            r.ws();
                            *k = r.string()?;
                            r.ws();
                            r.eat(b':')?;
                            break;
                        }
                        Some(b'}') => {
                            r.i += 1;
                            let Some(Frame::Object(m, _)) = stack.pop() else { unreachable!() };
                            v = Value::Object(m);
                        }
                        _ => return Err(BAD),
                    }
                }
            }
        }
    }
}

/// An empty JSON object.
pub fn object() -> Map<String, Value> {
    Map::new()
}

/// Test helpers for files.rs, blobs.rs and push.rs.
#[cfg(test)]
pub(crate) mod fuzz {
    /// A small deterministic generator for the fuzz-style tests (xorshift64*).
    pub struct Rng(pub u64);

    impl Rng {
        pub fn next(&mut self) -> u64 {
            self.0 ^= self.0 >> 12;
            self.0 ^= self.0 << 25;
            self.0 ^= self.0 >> 27;
            self.0.wrapping_mul(0x2545_f491_4f6c_dd1d)
        }

        pub fn below(&mut self, n: usize) -> usize {
            (self.next() % n.max(1) as u64) as usize
        }

        /// Flips, cuts, duplicates or inserts bytes, a few at a time.
        pub fn mutate(&mut self, b: &mut Vec<u8>) {
            for _ in 0..1 + self.below(3) {
                let at = self.below(b.len() + 1);
                match self.below(6) {
                    0 if !b.is_empty() => {
                        let i = at.min(b.len() - 1);
                        b[i] ^= 1 << self.below(8);
                    }
                    1 => b.truncate(at),
                    2 => b.insert(at, self.next() as u8),
                    3 if !b.is_empty() => {
                        b.remove(at.min(b.len() - 1));
                    }
                    4 => b.insert(at, b"::{}\"\\0="[self.below(8)]),
                    _ => {
                        let n = self.below(64);
                        let start = self.below(b.len() + 1);
                        let chunk: Vec<u8> = b[start..(start + n).min(b.len())].to_vec();
                        b.splice(at..at, chunk);
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn atob_is_forgiving_like_a_browser() {
        assert_eq!(atob("aGk=").unwrap(), b"hi");
        assert_eq!(atob("aGk").unwrap(), b"hi");
        assert_eq!(atob(" a G\nk = ").unwrap(), b"hi");
        assert_eq!(atob("aGl=").unwrap(), b"hi", "leftover bits are dropped");
        assert_eq!(atob("").unwrap(), b"");
        assert!(atob("a").is_err());
        assert!(atob("aGk==").is_err());
        assert!(atob("aG-_").is_err(), "base64url is not atob");
        assert!(atob("aGk=a").is_err());
    }

    #[test]
    fn numbers_print_as_javascript_prints_them() {
        for (x, s) in [
            (0.0, "0"),
            (-0.0, "0"),
            (1.0, "1"),
            (-1.5, "-1.5"),
            (0.1, "0.1"),
            (1e21, "1e+21"),
            (1e20, "100000000000000000000"),
            (123456789012345680000.0, "123456789012345680000"),
            (1.5e-7, "1.5e-7"),
            (0.000001, "0.000001"),
            (1e-7, "1e-7"),
            (2.5e300, "2.5e+300"),
            (2208545687094781.2, "2208545687094781.2"),
            (5e-324, "5e-324"),
            (1.7976931348623157e308, "1.7976931348623157e+308"),
            (0.1 + 0.2, "0.30000000000000004"),
            (f64::INFINITY, "Infinity"),
            (f64::NAN, "NaN"),
        ] {
            assert_eq!(number_to_string(x), s, "{x}");
        }
    }

    #[test]
    fn numbers_match_javascript_for_thousands_of_doubles() {
        let v = crate::tests::vectors("blobs.json");
        let list = v["numbers"].as_array().unwrap();
        assert!(list.len() > 2000);
        for c in list {
            let bits: [u8; 8] = hex::decode(c["x"].as_str().unwrap()).unwrap().try_into().unwrap();
            let x = f64::from_le_bytes(bits);
            assert_eq!(number_to_string(x), c["js"].as_str().unwrap(), "{x:e}");
        }
    }

    #[test]
    fn to_number_is_unary_plus() {
        for (v, x) in [
            (json!("12"), 12.0),
            (json!(" 12\n"), 12.0),
            (json!(""), 0.0),
            (json!("0x10"), 16.0),
            (json!("1e3"), 1000.0),
            (json!(".5"), 0.5),
            (json!("5."), 5.0),
            (json!("-Infinity"), f64::NEG_INFINITY),
            (json!(true), 1.0),
            (json!(null), 0.0),
            (json!([]), 0.0),
            (json!([7]), 7.0),
        ] {
            assert_eq!(to_number(&v), x, "{v}");
        }
        for v in [json!("abc"), json!("1e"), json!("inf"), json!("-0x1"), json!({}), json!([1, 2]), json!("1_0")] {
            assert!(to_number(&v).is_nan(), "{v}");
        }
    }

    #[test]
    fn strings_and_slices() {
        assert_eq!(to_js_string(&json!([1, null, "a", [2, 3]])), "1,,a,2,3");
        assert_eq!(to_js_string(&json!({"a": 1})), "[object Object]");
        assert_eq!(slice_utf16("a🔥b", 2), "a\u{fffd}");
        assert_eq!(slice_utf16("a🔥b", 3), "a🔥");
        assert_eq!(trim("\u{feff}\u{3000} x \u{2028}"), "x");
        assert_eq!(trim("\u{85}x"), "\u{85}x", "U+0085 is not white space to JavaScript");
    }

    #[test]
    fn json_parse_accepts_what_json_parse_accepts() {
        // A cut emoji (JSON.stringify of "x".slice that splits a pair), alone and before another escape.
        assert_eq!(parse_text(br#"{"t":"\ud83d"}"#).unwrap(), json!({"t": "\u{fffd}"}));
        assert_eq!(
            parse_text(br#"["a\ud83d\u0041","\udd25","\ud83d\ud83d\udd25"]"#).unwrap(),
            json!(["a\u{fffd}A", "\u{fffd}", "\u{fffd}🔥"])
        );
        assert_eq!(parse_text(br#""\ud83d\udd25\u00e9\/\b""#).unwrap(), json!("🔥é/\u{8}"));
        // Out of a double's range: JSON.parse gives ±Infinity, JSON.stringify writes null.
        assert_eq!(parse_text(b"[1e400,-1e400,1e-400,12345678901234567890,-0]").unwrap()[0], Value::Null);
        assert_eq!(parse_text(b"[1e400,-1e400]").unwrap(), json!([null, null]));
        // Correctly rounded, as JSON.parse reads it (serde_json's own reading gives 88888888888888590000 here).
        let big = parse_text(b"88888888888888600000").unwrap();
        assert_eq!(stringify(&big), "88888888888888600000");
        assert_eq!(big.as_f64(), Some(88888888888888600000.0));
        // Deep nesting (serde_json stops at 128).
        let deep = format!("{}1{}", "[".repeat(200), "]".repeat(200));
        assert!(parse_text(deep.as_bytes()).is_ok());
        let deep = format!("{}{}", "[".repeat(MAX_JSON_DEPTH), "]".repeat(MAX_JSON_DEPTH));
        assert!(parse_text(deep.as_bytes()).is_ok());
        let deep = format!("{}{}", "{\"a\":".repeat(MAX_JSON_DEPTH), "1".to_string() + &"}".repeat(MAX_JSON_DEPTH));
        assert!(parse_text(deep.as_bytes()).is_ok());
        let deeper = format!("{}{}", "[".repeat(MAX_JSON_DEPTH + 1), "]".repeat(MAX_JSON_DEPTH + 1));
        assert!(parse_text(deeper.as_bytes()).is_err());
        // A byte-order mark TextDecoder drops, white space JSON allows, repeated keys.
        assert_eq!(
            parse_text(b"\xef\xbb\xbf \t\r\n{\"a\":1,\"b\":2,\"a\":3} ").unwrap().to_string(),
            r#"{"a":3,"b":2}"#
        );
        assert_eq!(parse_text(b"0").unwrap(), json!(0));
        for bad in [
            &b""[..],
            b" ",
            b"{",
            b"[1,]",
            b"{\"a\":1,}",
            b"01",
            b"1.",
            b".5",
            b"+1",
            b"-",
            b"1e",
            b"1e+",
            b"tru",
            b"nul",
            b"\"\x01\"",
            b"\"\\x\"",
            b"\"\\u12\"",
            b"\"\\u12g4\"",
            b"\"abc",
            b"[1]x",
            b"{1:2}",
            b"{\"a\" 1}",
            b"NaN",
            b"Infinity",
            b"\xef\xbb\xbf\xef\xbb\xbf{}",
            b"[\"a\" \"b\"]",
            b"\x0c1",
        ] {
            assert!(parse_text(bad).is_err(), "{}", String::from_utf8_lossy(bad));
        }
    }

    #[test]
    fn json_parse_agrees_with_serde_on_ordinary_json() {
        let mut rng = fuzz::Rng(7);
        let v = crate::tests::vectors("group.json");
        let seeds: Vec<String> =
            v["c2"].as_array().unwrap().iter().map(|c| c["payloadJson"].as_str().unwrap().to_string()).collect();
        for seed in &seeds {
            assert_eq!(json_parse(seed).unwrap(), serde_json::from_str::<Value>(seed).unwrap());
            for _ in 0..2000 {
                let mut b = seed.as_bytes().to_vec();
                rng.mutate(&mut b);
                let Ok(t) = std::str::from_utf8(&b) else { continue };
                // Where serde_json reads it, the two agree (serde_json refuses the lone surrogates and huge numbers
                // this parser reads).
                if let Ok(x) = serde_json::from_str::<Value>(t) {
                    assert_eq!(json_parse(t).unwrap(), x, "{t}");
                }
            }
        }
    }

    #[test]
    fn stringify_matches_json_stringify() {
        let v: Value = serde_json::from_str(r#"{"b":1.0,"a":"x\u0001\n\"\\/","c":[true,null,1e21,0.5]}"#).unwrap();
        assert_eq!(stringify(&v), r#"{"b":1,"a":"x\u0001\n\"\\/","c":[true,null,1e+21,0.5]}"#);
        let v: Value =
            serde_json::from_str(r#"{"b":1,"10":2,"a":3,"2":4,"01":5,"4294967295":6,"4294967294":7}"#).unwrap();
        assert_eq!(stringify(&v), r#"{"2":4,"10":2,"4294967294":7,"b":1,"a":3,"01":5,"4294967295":6}"#);
        assert_eq!(parse_text(b"\xef\xbb\xbf{\"a\":\"\xff\"}  ").unwrap(), json!({"a": "\u{fffd}"}));
    }
}
