//! cindrly-filter (M4 spec §6.7): the word filter, `public/js/wordfilter.js` in Rust. Owned by package TRUST.
//!
//! The rules, in wordfilter.js's words: whole words in any capitalization, a `*` for any letters inside one word,
//! scripts written without spaces matched anywhere in a run, and the same folding on both sides (NFKC, small
//! capitals, boxed letters, accents on Latin/Greek/Cyrillic, invisible characters, look-alike letters with the
//! "rest of the message suggests a disguise" rule, spelled-out letters, stretched letters). Every comparison is a
//! bounded walk; a message that would take more than the budget counts as matching ([`TOO_COSTLY`]).
//!
//! JavaScript measures strings in UTF-16 code units in a few places (the text limit, `w.length > MAX_WORD`, the gap
//! between spelled-out letters, the lookup of `*` entries by their letters, the 80-character cut of an error's
//! entry); those places count UTF-16 units here too, so the answers match wordfilter.js's (tests/vectors.rs).
//!
//! Not here yet: reading a message "as shown", with its formatting applied (wordfilter.js asShown, through
//! markdown.js). That needs cindrly-render's markdown, which package MESSAGES builds; until it lands, [`readings`]
//! is the text as typed only.

use regex_syntax::hir::{Class, HirKind};
use serde_json::{Map, Value};
use std::collections::{HashMap, HashSet};
use std::sync::LazyLock;
use unicode_normalization::UnicodeNormalization;

/// wordfilter.js LIMITS.
pub const ENTRIES: usize = 200;
pub const LENGTH: usize = 60;
pub const WORDS: usize = 5;
pub const WILDCARDS: usize = 4;
pub const LETTERS: usize = 2;
pub const TEXT: usize = 140_000;
/// What [`Matcher::find`] answers when a message would take too long to check.
pub const TOO_COSTLY: &str = "\u{2026}";
/// wordfilter-app.js PAD: the sealed list's body is padded to a multiple of this.
pub const PAD: usize = 8192;
/// wordfilter-app.js OFF_MAX.
pub const OFF_MAX: usize = 500;
const MAX_WORD: usize = 256;
const BUDGET: i64 = 1_000_000;
const VISIT: i64 = 8;
const WALK: i64 = 32;
const CUT: char = '\u{0}';

// ------------------------------------------------------------------------------------------- character classes

/// A set of code points, from a regular-expression class (Unicode property tables of regex-syntax).
struct Set(Vec<(u32, u32)>);

impl Set {
    fn of(pattern: &str) -> Set {
        let hir = regex_syntax::ParserBuilder::new().build().parse(pattern).expect("a valid class");
        match hir.kind() {
            HirKind::Class(Class::Unicode(c)) => {
                Set(c.ranges().iter().map(|r| (r.start() as u32, r.end() as u32)).collect())
            }
            _ => panic!("not a class: {pattern}"),
        }
    }
    fn has(&self, c: char) -> bool {
        let c = c as u32;
        self.0
            .binary_search_by(|&(a, b)| {
                if b < c {
                    std::cmp::Ordering::Less
                } else if a > c {
                    std::cmp::Ordering::Greater
                } else {
                    std::cmp::Ordering::Equal
                }
            })
            .is_ok()
    }
}

static IGNORABLE: LazyLock<Set> = LazyLock::new(|| Set::of(r"[\p{Default_Ignorable_Code_Point}\p{Cf}]"));
static MARK: LazyLock<Set> = LazyLock::new(|| Set::of(r"\p{M}"));
static LETTER: LazyLock<Set> = LazyLock::new(|| Set::of(r"\p{L}"));
static WORD_CHAR: LazyLock<Set> = LazyLock::new(|| Set::of(r"[\p{L}\p{N}\p{M}]"));
static LGC: LazyLock<Set> = LazyLock::new(|| Set::of(r"[\p{Script=Latin}\p{Script=Greek}\p{Script=Cyrillic}]"));
static LATIN: LazyLock<Set> = LazyLock::new(|| Set::of(r"\p{Script=Latin}"));
static CYRILLIC: LazyLock<Set> = LazyLock::new(|| Set::of(r"\p{Script=Cyrillic}"));
static GREEK: LazyLock<Set> = LazyLock::new(|| Set::of(r"\p{Script=Greek}"));
static SPACELESS: LazyLock<Set> = LazyLock::new(|| {
    Set::of(
        r"[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]",
    )
});
static CONTROL: LazyLock<Set> = LazyLock::new(|| Set::of(r"[\p{Cc}\p{Zl}\p{Zp}]"));

/// JavaScript's `\s` (WhiteSpace and LineTerminator).
fn js_space(c: char) -> bool {
    matches!(
        c,
        '\t' | '\n'
            | '\u{b}'
            | '\u{c}'
            | '\r'
            | ' '
            | '\u{a0}'
            | '\u{1680}'
            | '\u{2028}'
            | '\u{2029}'
            | '\u{202f}'
            | '\u{205f}'
            | '\u{3000}'
            | '\u{feff}'
    ) || ('\u{2000}'..='\u{200a}').contains(&c)
}

/// JavaScript's `.` (with the u flag): anything but a line terminator.
fn js_dot(c: char) -> bool {
    !matches!(c, '\n' | '\r' | '\u{2028}' | '\u{2029}')
}

/// Letters NFD doesn't take apart, small capitals, and Greek's final sigma.
fn plain(c: char) -> Option<&'static str> {
    Some(match c {
        'ß' => "ss",
        'æ' => "ae",
        'œ' => "oe",
        'ø' => "o",
        'ł' => "l",
        'đ' => "d",
        'ð' => "d",
        'ħ' => "h",
        'ı' => "i",
        'ŧ' => "t",
        'ƀ' => "b",
        'ɨ' => "i",
        'ʉ' => "u",
        'þ' => "th",
        'ŀ' => "l",
        'ς' => "σ",
        'ᴀ' => "a",
        'ʙ' => "b",
        'ᴄ' => "c",
        'ᴅ' => "d",
        'ᴇ' => "e",
        'ꜰ' => "f",
        'ɢ' => "g",
        'ʜ' => "h",
        'ɪ' => "i",
        'ᴊ' => "j",
        'ᴋ' => "k",
        'ʟ' => "l",
        'ᴍ' => "m",
        'ɴ' => "n",
        'ᴏ' => "o",
        'ᴘ' => "p",
        'ʀ' => "r",
        'ꜱ' => "s",
        'ᴛ' => "t",
        'ᴜ' => "u",
        'ᴠ' => "v",
        'ᴡ' => "w",
        'ʏ' => "y",
        'ᴢ' => "z",
        _ => return None,
    })
}

/// Cyrillic and Greek letters (lower case) that pass for Latin ones.
const LOOKS: [(char, char); 36] = [
    ('а', 'a'),
    ('в', 'b'),
    ('е', 'e'),
    ('к', 'k'),
    ('м', 'm'),
    ('н', 'h'),
    ('о', 'o'),
    ('р', 'p'),
    ('с', 'c'),
    ('т', 't'),
    ('у', 'y'),
    ('х', 'x'),
    ('ѕ', 's'),
    ('і', 'i'),
    ('ј', 'j'),
    ('ԁ', 'd'),
    ('һ', 'h'),
    ('ӏ', 'l'),
    ('ԛ', 'q'),
    ('ԝ', 'w'),
    ('ү', 'y'),
    ('α', 'a'),
    ('β', 'b'),
    ('γ', 'y'),
    ('ε', 'e'),
    ('η', 'n'),
    ('ι', 'i'),
    ('κ', 'k'),
    ('ν', 'v'),
    ('ο', 'o'),
    ('ρ', 'p'),
    ('τ', 't'),
    ('υ', 'u'),
    ('χ', 'x'),
    ('ω', 'w'),
    ('ϲ', 'c'),
];

fn look(c: char) -> Option<char> {
    LOOKS.iter().find(|(k, _)| *k == c).map(|(_, v)| *v)
}

fn skeleton(w: &str) -> String {
    w.chars().map(|c| look(c).unwrap_or(c)).collect()
}

/// The one script a word's letters are all in, of the three that share look-alikes ('L', 'C', 'G'), or None.
fn script_of(w: &str) -> Option<char> {
    let all = |s: &Set| w.chars().filter(|c| LETTER.has(*c)).all(|c| s.has(c));
    if all(&LATIN) {
        Some('L')
    } else if all(&CYRILLIC) {
        Some('C')
    } else if all(&GREEK) {
        Some('G')
    } else {
        None
    }
}

/// A Cyrillic (or Greek) letter with no Latin look-alike: text that has one is written in that script.
fn real(script: &Set, c: char) -> bool {
    LETTER.has(c) && script.has(c) && !LOOKS.iter().any(|(k, _)| *k == c)
}

/// JavaScript's `String.prototype.slice(0, n)` (UTF-16 code units; a pair cut in half loses its second half).
fn js_slice(s: &str, n: usize) -> String {
    let mut out = String::new();
    let mut used = 0;
    for c in s.chars() {
        let w = c.len_utf16();
        if used + w > n {
            if w == 2 && used + 1 == n {
                // JavaScript keeps the lone high surrogate; Rust strings can't, and the replacement it would get
                // on the way in is what the app sees anyway.
                out.push('\u{fffd}');
            }
            break;
        }
        out.push(c);
        used += w;
    }
    out
}

fn utf16_len(s: &str) -> usize {
    s.chars().map(char::len_utf16).sum()
}

/// wordfilter.js fold(): the text as the filter reads it. Longer text is cut at [`TEXT`] characters.
pub fn fold(text: &str) -> String {
    let s: String = js_slice(text, TEXT).nfkc().collect();
    let s: String = s
        .chars()
        .map(|c| {
            let cp = c as u32;
            if (0x1F150..=0x1F169).contains(&cp) || (0x1F170..=0x1F189).contains(&cp) {
                char::from(97 + ((cp - 0x1F150) % 32) as u8)
            } else {
                c
            }
        })
        .filter(|c| !IGNORABLE.has(*c))
        .collect();
    let s = s.to_lowercase();
    let nfd: String = s.nfd().collect();
    // ([Latin Greek Cyrillic])\p{M}+ -> $1, scanned left to right as the regular expression is.
    let mut unmarked = String::with_capacity(nfd.len());
    let mut dropping = false;
    for c in nfd.chars() {
        if MARK.has(c) {
            if dropping {
                continue;
            }
            unmarked.push(c);
            dropping = LGC.has(c);
            continue;
        }
        unmarked.push(c);
        dropping = LGC.has(c);
    }
    let nfc: String = unmarked.nfc().collect();
    let mut out = String::with_capacity(nfc.len());
    for c in nfc.chars() {
        match plain(c) {
            Some(p) => out.push_str(p),
            None => out.push(c),
        }
    }
    out
}

/// Runs of more than three of one letter count as three.
fn clamp_runs(w: &str) -> String {
    let mut out = String::with_capacity(w.len());
    let mut prev: Option<char> = None;
    let mut n = 0;
    for c in w.chars() {
        if Some(c) == prev && js_dot(c) {
            n += 1;
        } else {
            prev = Some(c);
            n = 1;
        }
        if n <= 3 || !js_dot(c) {
            out.push(c);
        }
    }
    out
}

/// One letter per run.
fn squash(w: &str) -> String {
    let mut out = String::with_capacity(w.len());
    let mut prev: Option<char> = None;
    for c in w.chars() {
        if Some(c) == prev && js_dot(c) {
            continue;
        }
        prev = Some(c);
        out.push(c);
    }
    out
}

/// The text as the filter compares it: as typed and, when its formatting changes it, as shown (see the crate
/// documentation: "as shown" comes with cindrly-render).
pub fn readings(text: &str) -> Vec<String> {
    vec![text.to_owned()]
}

/// The words of a folded text (`[\p{L}\p{N}\p{M}]+`), with their start (UTF-16 units) and end.
fn words_in(s: &str) -> Vec<(usize, usize, String)> {
    let mut out = vec![];
    let mut cur = String::new();
    let mut start = 0;
    let mut at = 0;
    for c in s.chars() {
        if WORD_CHAR.has(c) {
            if cur.is_empty() {
                start = at;
            }
            cur.push(c);
        } else if !cur.is_empty() {
            out.push((start, at, std::mem::take(&mut cur)));
        }
        at += c.len_utf16();
    }
    if !cur.is_empty() {
        out.push((start, at, cur));
    }
    out
}

#[derive(Clone, Copy, Default)]
struct Ctx {
    c: bool,
    g: bool,
}

/// wordfilter.js read(): the words in order and, when letters are spelled out, the same with each run joined.
fn read(text: &str) -> (Vec<Vec<String>>, Ctx) {
    let s = fold(text);
    let units: Vec<u16> = s.encode_utf16().collect();
    let mut words = vec![];
    let mut joined: Vec<String> = vec![];
    let mut run: Vec<String> = vec![];
    let mut spelled = false;
    let mut end: Option<usize> = None;
    let flush = |run: &mut Vec<String>, joined: &mut Vec<String>, spelled: &mut bool| {
        if run.len() >= 2 {
            joined.push(run.concat());
            *spelled = true;
        } else {
            joined.append(run);
        }
        run.clear();
    };
    for (start, stop, w) in words_in(&s) {
        words.push(w.clone());
        let gap: &[u16] = match end {
            None => &[],
            Some(e) => &units[e..start],
        };
        end = Some(stop);
        let single = w.chars().count() == 1;
        let breaks = gap.iter().any(|u| *u == 10 || *u == 13);
        if single && !run.is_empty() && gap.len() <= 3 && !breaks {
            run.push(w);
            continue;
        }
        flush(&mut run, &mut joined, &mut spelled);
        if single {
            run.push(w);
        } else {
            joined.push(w);
        }
    }
    flush(&mut run, &mut joined, &mut spelled);
    let ctx = Ctx { c: s.chars().any(|c| real(&CYRILLIC, c)), g: s.chars().any(|c| real(&GREEK, c)) };
    (if spelled { vec![words, joined] } else { vec![words] }, ctx)
}

/// wordfilter.js wordsOf(), for the vectors.
pub fn words_of(text: &str) -> Vec<Vec<String>> {
    read(text).0
}

fn scripts_fit(tw: Option<char>, pw: Option<char>, ctx: Ctx) -> bool {
    let (Some(tw), Some(pw)) = (tw, pw) else { return true };
    if tw == pw {
        return true;
    }
    let has = |x: char| match x {
        'C' => ctx.c,
        'G' => ctx.g,
        _ => false,
    };
    if tw == 'L' {
        has(pw)
    } else {
        !has(tw)
    }
}

// ----------------------------------------------------------------------------------------------------- entries

/// wordfilter.js cleanEntry(): invisible characters out, control characters and runs of spaces one space, trimmed.
pub fn clean_entry(raw: &str) -> String {
    let s: String = raw.chars().filter(|c| !IGNORABLE.has(*c)).map(|c| if CONTROL.has(c) { ' ' } else { c }).collect();
    let mut out = String::with_capacity(s.len());
    let mut space = false;
    for c in s.chars() {
        if js_space(c) {
            space = true;
            continue;
        }
        if space && !out.is_empty() {
            out.push(' ');
        }
        space = false;
        out.push(c);
    }
    out
}

#[derive(Debug, Clone, PartialEq)]
enum El {
    Star,
    Ch(char, u8),
}

#[derive(Debug, Clone)]
struct PWord {
    els: Vec<El>,
    sc: Option<char>,
    need: String,
    min: usize,
    first: Option<char>,
    last: Option<char>,
}

#[derive(Debug, Clone)]
struct Entry {
    text: String,
    words: Vec<PWord>,
    key: Option<String>,
    i: usize,
}

fn entry_words(t: &str) -> Vec<String> {
    let mut out = vec![];
    let mut cur = String::new();
    for c in t.chars() {
        if WORD_CHAR.has(c) || c == '*' {
            cur.push(c);
        } else if !cur.is_empty() {
            out.push(std::mem::take(&mut cur));
        }
    }
    if !cur.is_empty() {
        out.push(cur);
    }
    out
}

fn collapse_stars(w: &str) -> String {
    let mut out = String::with_capacity(w.len());
    for c in w.chars() {
        if c == '*' && out.ends_with('*') {
            continue;
        }
        out.push(c);
    }
    out
}

/// wordfilter.js parseEntry(): an entry ready to match, or the web's sentence ("empty" for nothing at all).
fn parse_entry(raw: &str) -> Result<Entry, String> {
    let text = clean_entry(raw);
    if text.is_empty() {
        return Err("empty".into());
    }
    if text.chars().count() > LENGTH {
        return Err(format!("Up to {LENGTH} characters."));
    }
    let parts = entry_words(&fold(&text));
    if parts.is_empty() {
        return Err("Needs letters or numbers.".into());
    }
    if parts.len() > WORDS {
        return Err(format!("Up to {WORDS} words."));
    }
    let mut stars = 0;
    let mut letters = 0;
    let mut words = vec![];
    for p0 in &parts {
        let p1 = collapse_stars(p0);
        if p1 == "*" {
            return Err("A * goes inside a word (cat*), not on its own.".into());
        }
        let p = clamp_runs(&skeleton(&p1));
        let mut els: Vec<El> = vec![];
        for c in p.chars() {
            if c == '*' {
                stars += 1;
                els.push(El::Star);
                continue;
            }
            letters += 1;
            match els.last_mut() {
                Some(El::Ch(lc, k)) if *lc == c => *k += 1,
                _ => els.push(El::Ch(c, 1)),
            }
        }
        let min = els.iter().map(|e| if let El::Ch(_, k) = e { *k as usize } else { 0 }).sum();
        if p.chars().any(|c| SPACELESS.has(c)) {
            if els.first() != Some(&El::Star) {
                els.insert(0, El::Star);
            }
            if els.last() != Some(&El::Star) {
                els.push(El::Star);
            }
        }
        let mut wneed = String::new();
        for seg in p.split('*') {
            let sq = squash(seg);
            if sq.chars().count() > wneed.chars().count() {
                wneed = sq;
            }
        }
        let first = match els.first() {
            Some(El::Ch(c, _)) => Some(*c),
            _ => None,
        };
        let last = match els.last() {
            Some(El::Ch(c, _)) => Some(*c),
            _ => None,
        };
        words.push(PWord { els, sc: script_of(&p1), need: wneed, min, first, last });
    }
    if stars > WILDCARDS {
        return Err(format!("Up to {WILDCARDS} *\u{2019}s."));
    }
    if letters < LETTERS {
        return Err(format!("At least {LETTERS} letters or numbers."));
    }
    let first = &words[0].els;
    let key = if first.contains(&El::Star) {
        None
    } else {
        Some(first.iter().map(|e| if let El::Ch(c, _) = e { *c } else { '*' }).collect())
    };
    Ok(Entry { text, words, key, i: 0 })
}

/// Whether an entry can go on a list: Err with the web's sentence ("empty" for an empty entry).
pub fn validate_entry(raw: &str) -> Result<(), String> {
    parse_entry(raw).map(|_| ())
}

/// wordfilter.js parseEntry()'s cleaned text and lookup key (for the vectors), or its error.
#[doc(hidden)]
pub fn entry_summary(raw: &str) -> Result<(String, Option<String>), String> {
    parse_entry(raw).map(|e| (e.text, e.key))
}

/// wordfilter.js parseList()'s answer.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct ParsedList {
    pub entries: Vec<String>,
    /// (the entry, cut to 80 characters, or "" for the list as a whole; why).
    pub errors: Vec<(String, String)>,
}

/// wordfilter.js parseList() over a list typed one entry per line (or separated by commas).
pub fn parse_list_text(input: &str) -> ParsedList {
    let raw: Vec<String> = input.split(['\n', ',']).map(str::to_owned).collect();
    parse_list(&raw)
}

/// wordfilter.js parseList() over an array of entries.
pub fn parse_list(raw: &[String]) -> ParsedList {
    let mut out = ParsedList::default();
    let mut seen = HashSet::new();
    for r in raw.iter().take(5000) {
        let p = match parse_entry(r) {
            Err(e) if e == "empty" => continue,
            Err(e) => {
                out.errors.push((js_slice(&clean_entry(r), 80), e));
                continue;
            }
            Ok(p) => p,
        };
        if !seen.insert(fold(&p.text)) {
            continue;
        }
        if out.entries.len() >= ENTRIES {
            out.errors.push((p.text, format!("A list holds up to {ENTRIES} entries.")));
            continue;
        }
        out.entries.push(p.text);
    }
    if raw.len() > 5000 {
        out.errors.push((String::new(), format!("A list holds up to {ENTRIES} entries.")));
    }
    out
}

// ---------------------------------------------------------------------------------------------------- matching

fn word_matches(els: &[El], t: &[char], runs: &[u8]) -> bool {
    let n = t.len();
    let mut cur = vec![false; n + 1];
    let mut next = vec![false; n + 1];
    cur[0] = true;
    for el in els {
        next.iter_mut().for_each(|x| *x = false);
        let mut any = false;
        match el {
            El::Star => {
                let mut j = 0;
                while j <= n && !cur[j] {
                    j += 1;
                }
                while j <= n {
                    next[j] = true;
                    any = true;
                    j += 1;
                }
            }
            El::Ch(c, k) => {
                for j in 0..n {
                    if !cur[j] || t[j] != *c {
                        continue;
                    }
                    let avail = runs[j];
                    if *k <= avail {
                        next[j + *k as usize] = true;
                        any = true;
                    }
                    if avail == 3 && *k < 3 {
                        next[j + 3] = true;
                        any = true;
                    }
                }
            }
        }
        if !any {
            return false;
        }
        std::mem::swap(&mut cur, &mut next);
    }
    cur[n]
}

#[derive(Clone, Copy, PartialEq)]
enum Fit {
    No,
    Yes,
    Over,
}

/// A text word ready to compare (wordfilter.js prep/full).
struct TWord {
    w: String,
    key: String,
    key16: Vec<u16>,
    t: Option<Vec<char>>,
    runs: Vec<u8>,
    sc: Option<char>,
    /// (entry index, word index) -> fits.
    memo: HashMap<(usize, usize), bool>,
    starts: Option<Vec<usize>>,
    firsts: Option<Vec<usize>>,
}

impl TWord {
    fn prep(w: &str) -> TWord {
        let mut tw = TWord {
            w: w.to_owned(),
            key: String::new(),
            key16: vec![],
            t: None,
            runs: vec![],
            sc: None,
            memo: HashMap::new(),
            starts: None,
            firsts: None,
        };
        if utf16_len(w) > MAX_WORD {
            tw.full();
        } else {
            tw.set_key(squash(&skeleton(w)));
        }
        tw
    }
    fn set_key(&mut self, k: String) {
        self.key16 = k.encode_utf16().collect();
        self.key = k;
    }
    fn full(&mut self) {
        if self.t.is_some() {
            return;
        }
        let mut t: Vec<char> = clamp_runs(&skeleton(&self.w)).chars().collect();
        if t.len() > MAX_WORD {
            let mut cut: Vec<char> = t[..MAX_WORD / 2].to_vec();
            cut.push(CUT);
            cut.extend_from_slice(&t[t.len() - MAX_WORD / 2..]);
            t = cut;
            let k: String = t.iter().collect();
            self.set_key(squash(&k));
        } else if self.key.is_empty() {
            let k: String = t.iter().collect();
            self.set_key(squash(&k));
        }
        let mut runs = vec![0u8; t.len()];
        for j in (0..t.len()).rev() {
            runs[j] = if j + 1 < t.len() && t[j + 1] == t[j] { runs[j + 1].saturating_add(1) } else { 1 };
        }
        self.runs = runs;
        self.sc = script_of(&self.w);
        self.t = Some(t);
    }
}

/// A list of entries compiled for matching (wordfilter.js compile()).
#[derive(Debug, Clone)]
pub struct Matcher {
    entries: Vec<Entry>,
    exact: HashMap<String, Vec<usize>>,
    /// The letters a `*` entry's first word can't do without (UTF-16 units) -> those entries.
    loose: HashMap<Vec<u16>, Vec<usize>>,
    lens: Vec<usize>,
    lookups: i64,
}

struct Budget(i64);

impl Matcher {
    pub fn compile(list: &[String]) -> Matcher {
        let mut entries = vec![];
        let mut exact: HashMap<String, Vec<usize>> = HashMap::new();
        let mut loose: HashMap<Vec<u16>, Vec<usize>> = HashMap::new();
        let mut loose_order = vec![];
        for raw in list.iter().take(ENTRIES) {
            let Ok(mut e) = parse_entry(raw) else { continue };
            e.i = entries.len();
            match &e.key {
                Some(k) => exact.entry(k.clone()).or_default().push(e.i),
                None => {
                    let k: Vec<u16> = e.words[0].need.encode_utf16().collect();
                    if !loose.contains_key(&k) {
                        loose_order.push(k.clone());
                    }
                    loose.entry(k).or_default().push(e.i);
                }
            }
            entries.push(e);
        }
        let mut lens: Vec<usize> = vec![];
        for k in &loose_order {
            if !lens.contains(&k.len()) {
                lens.push(k.len());
            }
        }
        let lookups = lens.iter().map(|n| 1 + (n >> 3) as i64).sum();
        Matcher { entries, exact, loose, lens, lookups }
    }

    /// How many entries the list has (those parseEntry refused are left out).
    pub fn size(&self) -> usize {
        self.entries.len()
    }

    fn starts(&self, tw: &mut TWord, budget: &mut Budget) -> Vec<usize> {
        if let Some(s) = &tw.starts {
            return s.clone();
        }
        let k = &tw.key16;
        budget.0 -= k.len() as i64 * self.lookups;
        // A Set of the lists found, in the order found, then flattened.
        let mut found: Vec<&Vec<u16>> = vec![];
        for n in &self.lens {
            let mut j = 0;
            while j + n <= k.len() {
                if let Some((key, _)) = self.loose.get_key_value(&k[j..j + n])
                    && !found.contains(&key)
                {
                    found.push(key);
                }
                j += 1;
            }
        }
        let out: Vec<usize> = found.iter().flat_map(|k| self.loose[*k].iter().copied()).collect();
        tw.starts = Some(out.clone());
        out
    }

    fn word_fits(&self, e: usize, x: usize, tw: &mut TWord, ctx: Ctx, budget: &mut Budget) -> Fit {
        if let Some(r) = tw.memo.get(&(e, x)) {
            return if *r { Fit::Yes } else { Fit::No };
        }
        let pw = &self.entries[e].words[x];
        let mut r = false;
        if pw.need.is_empty() || tw.key.contains(pw.need.as_str()) {
            tw.full();
            let t = tw.t.as_ref().expect("full");
            let n = t.len();
            if n >= pw.min
                && pw.first.is_none_or(|c| t.first() == Some(&c))
                && pw.last.is_none_or(|c| t.last() == Some(&c))
                && scripts_fit(tw.sc, pw.sc, ctx)
            {
                budget.0 -= WALK + (n as i64 + 1) * pw.els.len() as i64;
                if budget.0 < 0 {
                    return Fit::Over;
                }
                r = word_matches(&pw.els, t, &tw.runs);
            }
        }
        tw.memo.insert((e, x), r);
        if r {
            Fit::Yes
        } else {
            Fit::No
        }
    }

    fn firsts(&self, tw: &mut TWord, ctx: Ctx, budget: &mut Budget) -> Option<Vec<usize>> {
        if let Some(f) = &tw.firsts {
            return Some(f.clone());
        }
        let mut cands: Vec<usize> = self.exact.get(&tw.key).cloned().unwrap_or_default();
        cands.extend(self.starts(tw, budget));
        let mut out = vec![];
        for e in cands {
            budget.0 -= VISIT;
            if budget.0 < 0 {
                return None;
            }
            match self.word_fits(e, 0, tw, ctx, budget) {
                Fit::Over => return None,
                Fit::Yes => out.push(e),
                Fit::No => {}
            }
        }
        out.sort_unstable();
        tw.firsts = Some(out.clone());
        Some(out)
    }

    fn rest(&self, e: usize, seq: &[usize], i: usize, words: &mut [TWord], ctx: Ctx, budget: &mut Budget) -> Fit {
        let n = self.entries[e].words.len();
        if n == 1 {
            return Fit::Yes;
        }
        budget.0 -= VISIT;
        if budget.0 < 0 {
            return Fit::Over;
        }
        if i + n > seq.len() {
            return Fit::No;
        }
        for x in 1..n {
            let r = self.word_fits(e, x, &mut words[seq[i + x]], ctx, budget);
            if r != Fit::Yes {
                return r;
            }
        }
        Fit::Yes
    }

    fn find_in(&self, text: &str, budget: &mut Budget) -> Option<String> {
        let (raw, ctx) = read(text);
        let mut index: HashMap<String, usize> = HashMap::new();
        let mut words: Vec<TWord> = vec![];
        let seqs: Vec<Vec<usize>> = raw
            .iter()
            .map(|ws| {
                ws.iter()
                    .map(|w| {
                        *index.entry(w.clone()).or_insert_with(|| {
                            words.push(TWord::prep(w));
                            words.len() - 1
                        })
                    })
                    .collect()
            })
            .collect();
        for seq in &seqs {
            for i in 0..seq.len() {
                let Some(fs) = self.firsts(&mut words[seq[i]], ctx, budget) else {
                    return Some(TOO_COSTLY.to_owned());
                };
                for e in fs {
                    match self.rest(e, seq, i, &mut words, ctx, budget) {
                        Fit::Yes => return Some(self.entries[e].text.clone()),
                        Fit::Over => return Some(TOO_COSTLY.to_owned()),
                        Fit::No => {}
                    }
                }
            }
        }
        None
    }

    /// The first entry that matches somewhere in any of the texts, [`TOO_COSTLY`], or None.
    pub fn find(&self, texts: &[String]) -> Option<String> {
        if self.entries.is_empty() {
            return None;
        }
        let mut budget = Budget(BUDGET);
        for t in texts {
            if let Some(r) = self.find_in(t, &mut budget) {
                return Some(r);
            }
        }
        None
    }

    pub fn test(&self, texts: &[String]) -> bool {
        self.find(texts).is_some()
    }
}

// --------------------------------------------------------------------------------------------- the own list

/// wordfilter-app.js clean() of an opened own list, with its number: `{n, words, action, off}`.
pub fn clean_own_list(body: &Value) -> Value {
    let o = body.as_object().cloned().unwrap_or_default();
    let words: Vec<String> = o
        .get("words")
        .and_then(Value::as_array)
        .map_or(vec![], |a| a.iter().filter_map(|w| w.as_str().map(str::to_owned)).collect());
    let action = match o.get("action").and_then(Value::as_str) {
        Some("blur") => "blur",
        _ => "hide",
    };
    let mut off: Vec<String> = vec![];
    for x in o.get("off").and_then(Value::as_array).into_iter().flatten() {
        if let Some(s) = x.as_str()
            && utf16_len(s) <= 64
            && !off.iter().any(|o| o == s)
        {
            off.push(s.to_owned());
        }
    }
    if off.len() > OFF_MAX {
        off.drain(..off.len() - OFF_MAX);
    }
    let n = match o.get("n") {
        Some(Value::Number(n)) if n.as_u64().is_some_and(|n| n > 0 && n <= 9_007_199_254_740_991) => {
            Value::Number(n.clone())
        }
        _ => Value::from(0),
    };
    let mut out = Map::new();
    out.insert("n".into(), n);
    out.insert("words".into(), Value::from(parse_list(&words).entries));
    out.insert("action".into(), Value::from(action));
    out.insert("off".into(), Value::from(off));
    Value::Object(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn m(list: &[&str]) -> Matcher {
        Matcher::compile(&list.iter().map(|s| (*s).to_owned()).collect::<Vec<_>>())
    }
    fn hit(list: &[&str], text: &str) -> Option<String> {
        m(list).find(&[text.to_owned()])
    }

    #[test]
    fn whole_words_and_stars() {
        assert_eq!(hit(&["cat"], "A Cat!").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "category"), None);
        assert_eq!(hit(&["cat*"], "category").as_deref(), Some("cat*"));
        assert_eq!(hit(&["*cat"], "bobcat").as_deref(), Some("*cat"));
        assert_eq!(hit(&["c*t"], "cut").as_deref(), Some("c*t"));
        assert_eq!(hit(&["bad word"], "a bad  word here").as_deref(), Some("bad word"));
        assert_eq!(hit(&["bad word"], "a bad thing"), None);
    }

    #[test]
    fn disguises_fold_away() {
        assert_eq!(hit(&["cat"], "ｃａｔ").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "ᴄᴀᴛ").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "🅒🅐🅣").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "cât").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "c\u{200b}at").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "c a t").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "c.a.t").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "caaaat").as_deref(), Some("cat"));
        assert_eq!(hit(&["cat"], "caat"), None, "a doubled letter isn't stretched");
        assert_eq!(hit(&["god"], "good"), None);
        // A Cyrillic с in Latin text, both ways round; a Russian word in Russian text stays itself.
        assert_eq!(hit(&["cat"], "my сat").as_deref(), Some("cat"));
        assert_eq!(hit(&["ho"], "но это"), None);
    }

    #[test]
    fn spaceless_scripts_match_inside_runs() {
        assert_eq!(hit(&["猫咪"], "我的猫咪很好").as_deref(), Some("猫咪"));
        assert_eq!(validate_entry("猫").unwrap_err(), "At least 2 letters or numbers.");
    }

    #[test]
    fn entries_are_checked_with_the_web_s_sentences() {
        assert_eq!(validate_entry("*").unwrap_err(), "A * goes inside a word (cat*), not on its own.");
        assert_eq!(validate_entry("!!").unwrap_err(), "Needs letters or numbers.");
        assert_eq!(validate_entry("a").unwrap_err(), "At least 2 letters or numbers.");
        assert_eq!(validate_entry("a b c d e f").unwrap_err(), "Up to 5 words.");
        assert_eq!(validate_entry("ab *").unwrap_err(), "A * goes inside a word (cat*), not on its own.");
        assert_eq!(validate_entry(&"x".repeat(61)).unwrap_err(), "Up to 60 characters.");
        assert_eq!(validate_entry("a*b*c*d*e*f").unwrap_err(), "Up to 4 *\u{2019}s.");
        assert!(validate_entry("cat").is_ok());
        let p = parse_list_text("cat\nCat\n,dog\nx\n");
        assert_eq!(p.entries, vec!["cat", "dog"]);
        assert_eq!(p.errors, vec![("x".to_owned(), "At least 2 letters or numbers.".to_owned())]);
    }

    #[test]
    fn the_own_list_is_cleaned() {
        let v = clean_own_list(&serde_json::json!({"n": 3, "words": ["cat", "x", "cat"], "action": "blur",
                                                    "off": ["s1", "s1", "x".repeat(65)]}));
        assert_eq!(v, serde_json::json!({"n": 3, "words": ["cat"], "action": "blur", "off": ["s1"]}));
        let v = clean_own_list(&serde_json::json!({"n": -1}));
        assert_eq!(v, serde_json::json!({"n": 0, "words": [], "action": "hide", "off": []}));
    }
}
