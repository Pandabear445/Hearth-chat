//! The pieces of JavaScript's regular expressions and string functions the ports need, written out by hand: the web
//! client's patterns use look-ahead, JavaScript's own `\s` and ASCII-only `\w`, which no regex engine in the workspace
//! matches exactly.

pub use cindrly_crypto::jscompat::is_js_space as is_space;

/// `\w` without the `u` flag: ASCII letters, digits and `_`.
pub fn is_word(c: char) -> bool {
    c.is_ascii_alphanumeric() || c == '_'
}

/// util.js escapeHtml.
pub fn escape_html(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(c),
        }
    }
    out
}

/// `String.prototype.replace` with a global pattern: `m(s, p)` tries a match at `p` and gives its end and the
/// replacement. After a match the search goes on at its end, after a miss one character later.
pub fn replace_all(s: &[char], mut m: impl FnMut(&[char], usize) -> Option<(usize, String)>) -> String {
    let mut out = String::with_capacity(s.len() + 16);
    let mut p = 0;
    while p < s.len() {
        match m(s, p) {
            Some((end, rep)) if end > p => {
                out.push_str(&rep);
                p = end;
            }
            _ => {
                out.push(s[p]);
                p += 1;
            }
        }
    }
    out
}

/// The length of the run of characters from `p` that `f` accepts.
pub fn run(s: &[char], p: usize, f: impl Fn(char) -> bool) -> usize {
    s[p.min(s.len())..].iter().take_while(|&&c| f(c)).count()
}

pub fn starts(s: &[char], p: usize, lit: &str) -> bool {
    lit.chars().enumerate().all(|(k, c)| s.get(p + k) == Some(&c))
}

pub fn string(s: &[char]) -> String {
    s.iter().collect()
}

pub fn chars(s: &str) -> Vec<char> {
    s.chars().collect()
}

/// `/\bhttps?:\/\/[^\s<]+[^\s<.,:;"')\]!?]/` tried at `p`: the end of the URL, or None.
pub fn url_at(s: &[char], p: usize) -> Option<usize> {
    if p > 0 && is_word(s[p - 1]) {
        return None;
    }
    if !is_word(*s.get(p)?) {
        return None;
    }
    let after = if starts(s, p, "https://") {
        p + 8
    } else if starts(s, p, "http://") {
        p + 7
    } else {
        return None;
    };
    let n = run(s, after, |c| !is_space(c) && c != '<');
    // [^\s<]+ then one more that is not punctuation: the last such character at index >= 1 of the run.
    // JavaScript counts UTF-16 units: an astral character alone is two, so it can be both parts.
    (0..n)
        .rev()
        .find(|&k| {
            (k >= 1 || s[after].len_utf16() == 2)
                && !matches!(s[after + k], '.' | ',' | ':' | ';' | '"' | '\'' | ')' | ']' | '!' | '?')
        })
        .map(|k| after + k + 1)
}

/// Every URL_RE match in `s`, in order (`s.match(URL_RE) || []`).
pub fn urls(s: &[char]) -> Vec<String> {
    let mut out = Vec::new();
    let mut p = 0;
    while p < s.len() {
        if let Some(end) = url_at(s, p) {
            out.push(string(&s[p..end]));
            p = end;
        } else {
            p += 1;
        }
    }
    out
}

/// "```(?:[a-zA-Z0-9_+-]{1,20}\n)?([\s\S]*?)```" at `p`: (end, lang, code). `no_close_from` remembers the first
/// position from which no closing fence exists, so a text full of unclosed fences stays linear.
pub fn code_block_at(s: &[char], p: usize, no_close_from: &mut usize) -> Option<(usize, Option<String>, String)> {
    if !starts(s, p, "```") {
        return None;
    }
    let lang_char = |c: char| c.is_ascii_alphanumeric() || matches!(c, '_' | '+' | '-');
    let l = run(s, p + 3, lang_char);
    let (lang, start) = if (1..=20).contains(&l) && s.get(p + 3 + l) == Some(&'\n') {
        (Some(string(&s[p + 3..p + 3 + l])), p + 4 + l)
    } else {
        (None, p + 3)
    };
    if start >= *no_close_from {
        return None;
    }
    let mut i = start;
    while i + 3 <= s.len() {
        if starts(s, i, "```") {
            return Some((i + 3, lang, string(&s[start..i])));
        }
        i += 1;
    }
    *no_close_from = start.min(*no_close_from);
    None
}

/// "`([^`\n]+)`" at `p`: (end, code).
pub fn inline_code_at(s: &[char], p: usize) -> Option<(usize, String)> {
    if s.get(p) != Some(&'`') {
        return None;
    }
    let n = run(s, p + 1, |c| c != '`' && c != '\n');
    (n >= 1 && s.get(p + 1 + n) == Some(&'`')).then(|| (p + n + 2, string(&s[p + 1..p + 1 + n])))
}

/// `<(a?):([A-Za-z0-9_]{2,32}):([a-z0-9]{6,40})>` at `p`: (end, animated, name, id).
pub fn custom_emoji_at(s: &[char], p: usize) -> Option<(usize, bool, String, String)> {
    if s.get(p) != Some(&'<') {
        return None;
    }
    let (animated, q) = if starts(s, p + 1, "a:") {
        (true, p + 3)
    } else if s.get(p + 1) == Some(&':') {
        (false, p + 2)
    } else {
        return None;
    };
    let n = run(s, q, is_word);
    if !(2..=32).contains(&n) || s.get(q + n) != Some(&':') {
        return None;
    }
    let r = q + n + 1;
    let m = run(s, r, |c| c.is_ascii_lowercase() || c.is_ascii_digit());
    if !(6..=40).contains(&m) || s.get(r + m) != Some(&'>') {
        return None;
    }
    Some((r + m + 1, animated, string(&s[q..q + n]), string(&s[r..r + m])))
}

/// `<prefix([a-z0-9]{6,40})>` at `p` (role mentions `<@&`, channel mentions `<#`): (end, id).
pub fn id_tag_at(s: &[char], p: usize, prefix: &str) -> Option<(usize, String)> {
    if !starts(s, p, prefix) {
        return None;
    }
    let q = p + prefix.chars().count();
    let m = run(s, q, |c| c.is_ascii_lowercase() || c.is_ascii_digit());
    ((6..=40).contains(&m) && s.get(q + m) == Some(&'>')).then(|| (q + m + 1, string(&s[q..q + m])))
}

/// `<t:(-?\d{1,13})(?::([tTdDfFR]))?>` at `p`: (end, seconds, style).
pub fn timestamp_at(s: &[char], p: usize) -> Option<(usize, i64, Option<char>)> {
    if !starts(s, p, "<t:") {
        return None;
    }
    let mut q = p + 3;
    let neg = s.get(q) == Some(&'-');
    if neg {
        q += 1;
    }
    let n = run(s, q, |c| c.is_ascii_digit());
    if !(1..=13).contains(&n) {
        return None;
    }
    let digits: i64 = string(&s[q..q + n]).parse().ok()?;
    let secs = if neg { -digits } else { digits };
    let r = q + n;
    if s.get(r) == Some(&':') && s.get(r + 1).is_some_and(|c| "tTdDfFR".contains(*c)) && s.get(r + 2) == Some(&'>') {
        return Some((r + 3, secs, Some(s[r + 1])));
    }
    (s.get(r) == Some(&'>')).then_some((r + 1, secs, None))
}

/// Whether `new Date(seconds * 1000)` is a valid date (formatStamp returns null otherwise).
pub fn stamp_valid(seconds: i64) -> bool {
    seconds.unsigned_abs() <= 8_640_000_000_000
}

/// JavaScript's `Canonicalize` for a case-insensitive pattern without the `u` flag, on one character.
pub fn fold(c: char) -> char {
    if c.len_utf16() > 1 {
        return c;
    }
    let mut up = c.to_uppercase();
    match (up.next(), up.next()) {
        (Some(u), None) if u.len_utf16() == 1 && !((c as u32) >= 128 && (u as u32) < 128) => u,
        _ => c,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn url_end_punctuation() {
        assert_eq!(urls(&chars("see https://a.b/c). and http://x.")), vec!["https://a.b/c".to_string()]);
        assert_eq!(urls(&chars("xhttps://a.b")), Vec::<String>::new());
        assert_eq!(urls(&chars("(https://a.b/x_y)")), vec!["https://a.b/x_y".to_string()]);
    }

    #[test]
    fn fences() {
        let mut nc = usize::MAX;
        let s = chars("```js\nx```");
        assert_eq!(code_block_at(&s, 0, &mut nc), Some((10, Some("js".into()), "x".into())));
        let s = chars("``````");
        assert_eq!(code_block_at(&s, 0, &mut nc), Some((6, None, String::new())));
    }
}
