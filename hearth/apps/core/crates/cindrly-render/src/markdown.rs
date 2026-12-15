//! public/js/markdown.js render(), line for line (M4 spec §6.3).
//!
//! The port does what the original does, in the same order, on the same strings: code and the other atoms are
//! stashed behind `\u{0}N\u{0}` markers, everything else is HTML-escaped, then the line and inline patterns insert the
//! same tags markdown.js inserts. The result, [Rendered], is that HTML with the atoms still stashed. It is never shown
//! as HTML: [Rendered::nodes] reads it back into the typed tree Dart draws (tree.rs), and the tests write it out again
//! with the atoms filled in (web.rs), which must equal markdown.js's output byte for byte.
use crate::js::{self, chars, is_space, is_word, run, starts, string};

/// Something markdown.js stashes: never formatted, filled in last.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Atom {
    /// A fenced block (lang as written, which markdown.js drops; text without its first and last newline).
    CodeBlock {
        lang: Option<String>,
        text: String,
    },
    InlineCode(String),
    CustomEmoji {
        animated: bool,
        name: String,
        id: String,
    },
    RoleMention(String),
    ChannelMention(String),
    /// A `<t:…>` the reader's app writes in words (always a valid date).
    Timestamp {
        seconds: i64,
        style: Option<char>,
    },
    /// A link as URL_RE found it.
    Link(String),
}

/// render()'s options.
#[derive(Debug, Clone, Default)]
pub struct Opts {
    pub mention_name: String,
    pub inline: bool,
    pub everyone: bool,
}

/// markdown.js's HTML before the stash is filled back in.
#[derive(Debug, Clone)]
pub struct Rendered {
    pub template: String,
    pub atoms: Vec<Atom>,
    pub inline: bool,
}

pub const SPOILER_OPEN: &str =
    r#"<span class="md-spoiler" tabindex="0" role="button" aria-label="Spoiler, select to reveal">"#;

/// One line block (lineBlock).
struct LineBlock {
    cls: &'static str,
    list: Option<bool>, // Some(ordered)
    lvl: usize,
    n: u64,
    body: Vec<char>,
}

fn level(indent: usize) -> usize {
    2.min(indent.div_ceil(2))
}

/// `(?=\S)` after a run of literal spaces starting at `p` (` +(?=\S)`): the position of the non-space, if any.
fn spaces_then_text(s: &[char], p: usize) -> Option<usize> {
    let n = run(s, p, |c| c == ' ');
    (n >= 1 && s.get(p + n).is_some_and(|c| !is_space(*c))).then_some(p + n)
}

fn line_block(line: &[char]) -> Option<LineBlock> {
    // HEADING ^(#{1,3}) +(?=\S)
    let h = run(line, 0, |c| c == '#');
    if (1..=3).contains(&h)
        && let Some(b) = spaces_then_text(line, h)
    {
        let cls = ["md-h1", "md-h2", "md-h3"][h - 1];
        return Some(LineBlock { cls, list: None, lvl: 0, n: 0, body: line[b..].to_vec() });
    }
    // SUBTEXT ^-# +(?=\S)
    if starts(line, 0, "-#")
        && let Some(b) = spaces_then_text(line, 2)
    {
        return Some(LineBlock { cls: "md-sub", list: None, lvl: 0, n: 0, body: line[b..].to_vec() });
    }
    let ind = run(line, 0, |c| c == ' ');
    if ind <= 8 {
        // BULLET ^( {0,8})[-*] +(?=\S)
        if matches!(line.get(ind), Some('-' | '*'))
            && let Some(b) = spaces_then_text(line, ind + 1)
        {
            return Some(LineBlock {
                cls: "md-li",
                list: Some(false),
                lvl: level(ind),
                n: 0,
                body: line[b..].to_vec(),
            });
        }
        // NUMBERED ^( {0,8})(\d{1,3})\. +(?=\S)
        let d = run(line, ind, |c| c.is_ascii_digit());
        if (1..=3).contains(&d)
            && line.get(ind + d) == Some(&'.')
            && let Some(b) = spaces_then_text(line, ind + d + 1)
        {
            let n = string(&line[ind..ind + d]).parse().unwrap_or(0);
            return Some(LineBlock {
                cls: "md-li md-ol",
                list: Some(true),
                lvl: level(ind),
                n,
                body: line[b..].to_vec(),
            });
        }
    }
    None
}

/// The pair patterns: `open([^c\n]+)close` (bold, underline, strike, spoiler).
fn pair(s: &[char], delim: &str, stop: char, open: &str, close: &str) -> String {
    let dl = delim.chars().count();
    js::replace_all(s, |s, p| {
        if !starts(s, p, delim) {
            return None;
        }
        let n = run(s, p + dl, |c| c != stop && c != '\n');
        if n == 0 || !starts(s, p + dl + n, delim) {
            return None;
        }
        Some((p + dl + n + dl, format!("{open}{}{close}", string(&s[p + dl..p + dl + n]))))
    })
}

/// `(^|pre)<d>([^d\n]+)<d>` plus an optional check after the closing delimiter: `$1<em>$2</em>`.
fn em(s: &[char], d: char, pre: impl Fn(char) -> bool, after_ok: impl Fn(Option<char>) -> bool) -> String {
    let body = |s: &[char], q: usize| -> Option<(usize, String)> {
        if s.get(q) != Some(&d) {
            return None;
        }
        let n = run(s, q + 1, |c| c != d && c != '\n');
        if n == 0 || s.get(q + 1 + n) != Some(&d) || !after_ok(s.get(q + 2 + n).copied()) {
            return None;
        }
        Some((q + 2 + n, format!("<em>{}</em>", string(&s[q + 1..q + 1 + n]))))
    };
    js::replace_all(s, |s, p| {
        if p == 0
            && let Some(r) = body(s, 0)
        {
            return Some(r);
        }
        if pre(s[p])
            && let Some((end, html)) = body(s, p + 1)
        {
            return Some((end, format!("{}{html}", s[p])));
        }
        None
    })
}

fn fmt(t: &[char], o: &Opts) -> String {
    let t = chars(&pair(t, "**", '*', "<strong>", "</strong>"));
    let t = chars(&pair(&t, "__", '_', "<u>", "</u>"));
    let t = chars(&em(&t, '*', |c| c != '*', |_| true));
    let t = chars(&em(&t, '_', |c| !is_word(c), |c| !c.is_some_and(is_word)));
    let t = chars(&pair(&t, "~~", '~', "<s>", "</s>"));
    let t = chars(&pair(&t, "||", '|', SPOILER_OPEN, "</span>"));
    let mention_lc = o.mention_name.to_lowercase();
    let name_char = |c: char| c.is_ascii_alphanumeric() || c == '_' || c == '.';
    js::replace_all(&t, |s, p| {
        let at = if p == 0 && s[0] == '@' {
            Some((String::new(), 1))
        } else if is_space(s[p]) && s.get(p + 1) == Some(&'@') {
            Some((s[p].to_string(), p + 2))
        } else {
            None
        };
        let (pre, q) = at?;
        let n = run(s, q, name_char).min(24);
        if n < 2 {
            // `^` failed: the `\s` alternative can still match at p=0 when s[0] is a space; handled above.
            return None;
        }
        let name = string(&s[q..q + n]);
        let lc = name.to_ascii_lowercase();
        let special = matches!(lc.as_str(), "everyone" | "channel" | "here");
        if special && !o.everyone {
            return Some((q + n, format!("{pre}@{name}")));
        }
        let me = !o.mention_name.is_empty() && (lc == mention_lc || special);
        Some((q + n, format!("{pre}<span class=\"mention{}\">@{name}</span>", if me { " mention-me" } else { "" })))
    })
}

const QUOTE: &str = "&gt; ";

/// QUOTE_REST `^&gt;&gt;&gt;(?: |$)`: the length to cut, if it matches.
fn quote_rest(t: &[char]) -> Option<usize> {
    if !starts(t, 0, "&gt;&gt;&gt;") {
        return None;
    }
    match t.get(12) {
        None => Some(12),
        Some(' ') => Some(13),
        _ => None,
    }
}

/// markdown.js render().
pub fn render(text: &str, o: &Opts) -> Rendered {
    let mut atoms: Vec<Atom> = Vec::new();
    let mut keep = |a: Atom| -> String {
        atoms.push(a);
        format!("\u{0}{}\u{0}", atoms.len() - 1)
    };
    let s = chars(text);
    let mut no_close = usize::MAX;
    let s = chars(&js::replace_all(&s, |s, p| {
        let (end, lang, code) = js::code_block_at(s, p, &mut no_close)?;
        let mut c = chars(&code);
        if c.first() == Some(&'\n') {
            c.remove(0);
        }
        if c.last() == Some(&'\n') {
            c.pop();
        }
        Some((end, keep(Atom::CodeBlock { lang, text: string(&c) })))
    }));
    let s = chars(&js::replace_all(&s, |s, p| {
        let (end, code) = js::inline_code_at(s, p)?;
        Some((end, keep(Atom::InlineCode(code))))
    }));
    let s = chars(&js::replace_all(&s, |s, p| {
        let (end, animated, name, id) = js::custom_emoji_at(s, p)?;
        Some((end, keep(Atom::CustomEmoji { animated, name, id })))
    }));
    let s = chars(&js::replace_all(&s, |s, p| {
        let (end, id) = js::id_tag_at(s, p, "<@&")?;
        Some((end, keep(Atom::RoleMention(id))))
    }));
    let s = chars(&js::replace_all(&s, |s, p| {
        let (end, id) = js::id_tag_at(s, p, "<#")?;
        Some((end, keep(Atom::ChannelMention(id))))
    }));
    let s = chars(&js::replace_all(&s, |s, p| {
        let (end, seconds, style) = js::timestamp_at(s, p)?;
        // formatStamp returns null for a time no date can hold: the text stays as it was.
        js::stamp_valid(seconds).then(|| (end, keep(Atom::Timestamp { seconds, style })))
    }));
    let s = chars(&js::replace_all(&s, |s, p| {
        let end = js::url_at(s, p)?;
        Some((end, keep(Atom::Link(string(&s[p..end])))))
    }));
    let s = js::escape_html(&string(&s));

    let lines: Vec<Vec<char>> = s.split('\n').map(chars).collect();
    let template = if o.inline {
        let mut parts = Vec::with_capacity(lines.len());
        for line in &lines {
            let mut t: &[char] = line;
            if let Some(n) = quote_rest(t) {
                t = &t[n..];
            }
            if starts(t, 0, QUOTE) {
                t = &t[5..];
            }
            parts.push(match line_block(t) {
                None => fmt(t, o),
                Some(b) => {
                    let pre = match b.list {
                        Some(false) => "• ".to_string(),
                        Some(true) => format!("{}. ", b.n),
                        None => String::new(),
                    };
                    pre + &fmt(&b.body, o)
                }
            });
        }
        parts.join(" ")
    } else {
        struct Row {
            html: String,
            block: bool,
        }
        let mut rows: Vec<Row> = Vec::with_capacity(lines.len());
        let mut quote_rest_on = false;
        let mut ol: Vec<Option<u64>> = Vec::new();
        for line in &lines {
            let mut t: &[char] = line;
            let mut quoted = quote_rest_on;
            if !quoted && let Some(n) = quote_rest(t) {
                quote_rest_on = true;
                quoted = true;
                t = &t[n..];
            } else if !quoted && starts(t, 0, QUOTE) {
                quoted = true;
                t = &t[5..];
            }
            let mut b = line_block(t);
            match &mut b {
                Some(b) if b.list == Some(true) => {
                    b.n = match ol.get(b.lvl).copied().flatten() {
                        Some(prev) => prev + 1,
                        None => b.n,
                    };
                    if ol.len() <= b.lvl {
                        ol.resize(b.lvl + 1, None);
                    }
                    ol[b.lvl] = Some(b.n);
                    ol.truncate(b.lvl + 1);
                }
                Some(b) if b.list == Some(false) => ol.resize(b.lvl, None),
                _ => ol.clear(),
            }
            let mut html = match &b {
                Some(b) => format!(
                    "<span class=\"{}{}\"{}>{}</span>",
                    b.cls,
                    if b.lvl > 0 { format!(" md-lv{}", b.lvl) } else { String::new() },
                    if b.list == Some(true) { format!(" data-n=\"{}\"", b.n) } else { String::new() },
                    fmt(&b.body, o)
                ),
                None => fmt(t, o),
            };
            if quoted {
                html = format!("<span class=\"md-quote\">{html}</span>");
            }
            rows.push(Row { html, block: quoted || b.is_some() });
        }
        let mut out = String::new();
        for (i, r) in rows.iter().enumerate() {
            if i > 0 {
                let prev = &rows[i - 1];
                if !prev.block && (!r.block || prev.html.is_empty()) {
                    out.push_str("<br>");
                }
            }
            out.push_str(&r.html);
        }
        out
    };
    Rendered { template, atoms, inline: o.inline }
}

/// Visits the template: text pieces and stash markers, the way the final `replace(/\u0000(\d+)\u0000/g)` sees them.
pub enum Piece<'a> {
    Html(&'a str),
    /// The atom at that index, or None for an index the stash does not have (JavaScript writes "undefined").
    Atom(Option<usize>),
}

pub fn pieces(template: &str, n_atoms: usize) -> Vec<Piece<'_>> {
    let b = template.as_bytes();
    let mut out = Vec::new();
    let mut last = 0;
    let mut i = 0;
    while i < b.len() {
        if b[i] == 0 {
            let d = b[i + 1..].iter().take_while(|c| c.is_ascii_digit()).count();
            if d >= 1 && b.get(i + 1 + d) == Some(&0) {
                if last < i {
                    out.push(Piece::Html(&template[last..i]));
                }
                let digits = &template[i + 1..i + 1 + d];
                // +"007" is 7; a number past the stash (or too long for one) is undefined.
                let idx = digits.trim_start_matches('0');
                let idx = if idx.is_empty() {
                    Some(0)
                } else if idx.len() > 15 {
                    None
                } else {
                    idx.parse::<usize>().ok()
                };
                out.push(Piece::Atom(idx.filter(|&k| k < n_atoms)));
                i += d + 2;
                last = i;
                continue;
            }
        }
        i += 1;
    }
    if last < b.len() {
        out.push(Piece::Html(&template[last..]));
    }
    out
}

/// markdown.js isJumbo.
pub fn is_jumbo(text: &str) -> bool {
    let s = chars(text);
    let replaced =
        js::replace_all(&s, |s, p| js::custom_emoji_at(s, p).map(|(end, ..)| (end, "\u{1F642}".to_string())));
    let t = cindrly_crypto::jscompat::trim(&replaced);
    if t.is_empty() || t.chars().any(|c| c.is_ascii_digit() || c == '#' || c == '*') {
        return false;
    }
    t.chars().all(|c| crate::emoji::is_emoji_char(c) || c == '\u{200d}' || c == '\u{fe0f}' || is_space(c))
        && t.chars().filter(|c| !is_space(*c)).count() <= 27
}

/// markdown.js mentionsUser.
pub fn mentions_user(text: &str, username: &str) -> bool {
    if username.is_empty() {
        return false;
    }
    let s = chars(text);
    let alts: [Vec<char>; 3] = [chars(username), chars("everyone"), chars("here")];
    let tail_ok = |c: Option<&char>| !c.is_some_and(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '.');
    for p in 0..s.len() {
        let q = if p == 0 && s[0] == '@' {
            Some(1)
        } else if is_space(s[p]) && s.get(p + 1) == Some(&'@') {
            Some(p + 2)
        } else {
            None
        };
        let check = |q: usize| {
            alts.iter().any(|a| {
                q + a.len() <= s.len()
                    && a.iter().zip(&s[q..]).all(|(x, y)| js::fold(*x) == js::fold(*y))
                    && tail_ok(s.get(q + a.len()))
            })
        };
        if let Some(q) = q
            && check(q)
        {
            return true;
        }
    }
    false
}

/// markdown.js linkedUrls.
pub fn linked_urls(text: &str, skip_spoilers: bool) -> Vec<String> {
    let s = chars(text);
    let mut nc = usize::MAX;
    let s = chars(&js::replace_all(&s, |s, p| js::code_block_at(s, p, &mut nc).map(|(end, ..)| (end, " ".into()))));
    let mut s = chars(&js::replace_all(&s, |s, p| js::inline_code_at(s, p).map(|(end, _)| (end, " ".into()))));
    if skip_spoilers {
        s = chars(&js::replace_all(&s, |s, p| {
            if !starts(s, p, "||") {
                return None;
            }
            let n = run(s, p + 2, |c| c != '|' && c != '\n');
            (n > 0 && starts(s, p + 2 + n, "||")).then(|| (p + 4 + n, " ".into()))
        }));
    }
    js::urls(&s)
}

/// A piece of readableText.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Readable {
    Text(String),
    Channel(String),
    Role(String),
    /// `:name:` (readableText writes the name, never an image).
    Emoji {
        name: String,
        id: String,
    },
    Timestamp {
        seconds: i64,
        style: char,
        raw: String,
    },
}

/// markdown.js readableText, as pieces: the four replace passes run on the text pieces the earlier ones left.
pub fn readable(text: &str) -> Vec<Readable> {
    let mut out = vec![Readable::Text(text.to_string())];
    type Finder = fn(&[char], usize) -> Option<(usize, Readable)>;
    let passes: [Finder; 4] = [
        |s, p| js::id_tag_at(s, p, "<#").map(|(e, id)| (e, Readable::Channel(id))),
        |s, p| js::id_tag_at(s, p, "<@&").map(|(e, id)| (e, Readable::Role(id))),
        |s, p| js::custom_emoji_at(s, p).map(|(e, _, name, id)| (e, Readable::Emoji { name, id })),
        |s, p| {
            let (e, seconds, style) = js::timestamp_at(s, p)?;
            js::stamp_valid(seconds)
                .then(|| (e, Readable::Timestamp { seconds, style: style.unwrap_or('f'), raw: string(&s[p..e]) }))
        },
    ];
    for find in passes {
        let mut next = Vec::new();
        for piece in out {
            let Readable::Text(t) = piece else {
                next.push(piece);
                continue;
            };
            let s = chars(&t);
            let mut buf = String::new();
            let mut p = 0;
            while p < s.len() {
                if let Some((e, r)) = find(&s, p) {
                    if !buf.is_empty() {
                        next.push(Readable::Text(std::mem::take(&mut buf)));
                    }
                    next.push(r);
                    p = e;
                } else {
                    buf.push(s[p]);
                    p += 1;
                }
            }
            if !buf.is_empty() {
                next.push(Readable::Text(buf));
            }
        }
        out = next;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn levels() {
        assert_eq!([0, 1, 2, 3, 4, 8].map(level), [0, 1, 1, 2, 2, 2]);
    }

    #[test]
    fn mention_basics() {
        assert!(mentions_user("hi @Bob!", "bob"));
        assert!(!mentions_user("hi @bobby", "bob"));
        assert!(mentions_user("@here x", "zz"));
        assert!(!mentions_user("a@bob", "bob"));
    }
}
