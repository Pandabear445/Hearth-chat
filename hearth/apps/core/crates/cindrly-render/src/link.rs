//! public/js/linkpreview.js (previewableUrl, cleanText, cleanImg, cleanLinks, hostLabel) and the app's own link
//! filter (M4 spec §6.4), which decides what a tap on a link may do.
use cindrly_crypto::jscompat::{self, atob, slice_utf16, trim};
use serde_json::{json, Map, Value};
use url::{Host, Url};

pub const URL_MAX: usize = 2048;
pub const TITLE_MAX: usize = 200;
pub const DESC_MAX: usize = 300;
pub const SITE_MAX: usize = 60;
pub const THUMB_MAX_BYTES: usize = 16384;
pub const THUMB_B64_MAX: usize = 4 * THUMB_MAX_BYTES.div_ceil(3);
pub const THUMB_SIDE: f64 = 400.0;
const KINDS: [&str; 5] = ["web", "video", "post", "repo", "image"];
const RESERVED_TLDS: [&str; 13] = [
    "localhost",
    "local",
    "lan",
    "internal",
    "test",
    "example",
    "invalid",
    "onion",
    "i2p",
    "arpa",
    "home",
    "corp",
    "localdomain",
];
const RESERVED_HOSTS: [&str; 3] = ["example.com", "example.net", "example.org"];

/// SNEAKY: bidi overrides and isolates, and box-drawing characters.
pub fn sneaky(c: char) -> bool {
    matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}' | '\u{2500}'..='\u{25ff}')
}

fn utf16_len(s: &str) -> usize {
    s.encode_utf16().count()
}

/// The host as written in an https URL (`/^https:\/\/([^/?#]*)/i`), port and dots removed.
fn written_host(url: &str, scheme: &str) -> String {
    let pre = scheme.len() + 3;
    let raw = match url.get(..pre) {
        Some(p) if p.eq_ignore_ascii_case(&format!("{scheme}://")) => &url[pre..],
        _ => "",
    };
    let raw: &str = raw.split(['/', '?', '#']).next().unwrap_or("");
    // .replace(/:\d*$/, '')
    let cut = match raw.rfind(':') {
        Some(i) if raw[i + 1..].bytes().all(|b| b.is_ascii_digit()) => &raw[..i],
        _ => raw,
    };
    cut.replace('.', "")
}

fn mixed(written: &str) -> bool {
    written.chars().any(|c| c.is_ascii()) && !written.is_ascii()
}

fn label_ok(l: &str) -> bool {
    (1..=63).contains(&l.len()) && l.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

fn host_of(s: &str) -> String {
    let u = if s.contains("://") { s.to_string() } else { format!("https://{s}") };
    Url::parse(&u).ok().and_then(|u| u.host_str().map(str::to_string)).unwrap_or_default()
}

fn dotted_quad(h: &str) -> bool {
    let p: Vec<&str> = h.split('.').collect();
    p.len() == 4 && p.iter().all(|x| !x.is_empty() && x.bytes().all(|b| b.is_ascii_digit()))
}

/// linkpreview.js previewableUrl (anyPort is a test-only server setting the app never has).
pub fn previewable_url(url: &str, origin: &str) -> bool {
    if url.is_empty() || utf16_len(url) > URL_MAX || url.chars().any(sneaky) {
        return false;
    }
    let Ok(u) = Url::parse(url) else { return false };
    if u.scheme() != "https" || !u.username().is_empty() || u.password().is_some_and(|p| !p.is_empty()) {
        return false;
    }
    if u.port().is_some() {
        return false;
    }
    if mixed(&written_host(url, "https")) {
        return false;
    }
    let host = u.host_str().unwrap_or("");
    if host.is_empty() || host.len() > 253 || host.contains('%') || host.starts_with('[') || dotted_quad(host) {
        return false;
    }
    let labels: Vec<&str> = host.split('.').collect();
    if labels.len() < 2 || !labels.iter().all(|l| label_ok(l)) {
        return false;
    }
    if RESERVED_TLDS.contains(labels.last().unwrap_or(&""))
        || RESERVED_HOSTS.contains(&labels[labels.len() - 2..].join(".").as_str())
    {
        return false;
    }
    !(!origin.is_empty() && host == host_of(origin))
}

fn invisible(c: char) -> bool {
    matches!(c,
        '\u{0}'..='\u{8}' | '\u{b}' | '\u{c}' | '\u{e}'..='\u{1f}' | '\u{7f}'..='\u{9f}' | '\u{ad}' | '\u{61c}' | '\u{180e}'
        | '\u{200b}' | '\u{200e}' | '\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2060}'..='\u{2064}' | '\u{2066}'..='\u{2069}'
        | '\u{feff}' | '\u{fff9}'..='\u{fffb}')
}

/// linkpreview.js cleanText.
pub fn clean_text(s: Option<&Value>, max: usize) -> String {
    let Some(Value::String(s)) = s else { return String::new() };
    let cut = slice_utf16(s, 4 * max + 100);
    let mut t = String::new();
    let mut space = false;
    for c in cut.chars().filter(|c| !invisible(*c)) {
        if jscompat::is_js_space(c) {
            if !space {
                t.push(' ');
            }
            space = true;
        } else {
            t.push(c);
            space = false;
        }
    }
    let t = trim(&t).to_string();
    let cps: Vec<char> = t.chars().collect();
    if cps.len() > max {
        let head: String = cps[..max - 1].iter().collect();
        return format!("{}…", head.trim_end_matches(jscompat::is_js_space));
    }
    t
}

fn is_integer_in(v: Option<&Value>, lo: f64, hi: f64) -> bool {
    v.and_then(Value::as_f64).is_some_and(|x| x.fract() == 0.0 && x >= lo && x <= hi)
}

/// linkpreview.js cleanImg.
pub fn clean_img(img: Option<&Value>) -> Option<Value> {
    let Some(Value::Object(img)) = img else { return None };
    let ty = img.get("type").and_then(Value::as_str)?;
    if ty != "image/webp" && ty != "image/jpeg" {
        return None;
    }
    let data = img.get("data").and_then(Value::as_str).filter(|d| !d.is_empty())?;
    let body = data.trim_end_matches('=');
    let pad = data.len() - body.len();
    if data.len() > THUMB_B64_MAX
        || !data.len().is_multiple_of(4)
        || pad > 2
        || body.is_empty()
        || !body.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'+' || b == b'/')
    {
        return None;
    }
    if data.len() / 4 * 3 - pad > THUMB_MAX_BYTES {
        return None;
    }
    let (w, h) = (img.get("w"), img.get("h"));
    if !is_integer_in(w, 1.0, THUMB_SIDE) || !is_integer_in(h, 1.0, THUMB_SIDE) {
        return None;
    }
    let b = atob(&data[..data.len().min(16)]).unwrap_or_default();
    let ok = if ty == "image/jpeg" {
        b.len() >= 3 && b[..3] == [0xff, 0xd8, 0xff]
    } else {
        b.len() >= 12 && &b[..4] == b"RIFF" && &b[8..12] == b"WEBP"
    };
    ok.then(|| json!({ "type": ty, "data": data, "w": w, "h": h }))
}

/// linkpreview.js cleanLinks: at most one preview, for a link really in the text. None for "undefined".
pub fn clean_links(list: &Value, text: &str, origin: &str) -> Option<Value> {
    let Value::Array(list) = list else { return None };
    let linked = crate::markdown::linked_urls(text, true);
    for x in list.iter().take(3) {
        let Value::Object(x) = x else { continue };
        if x.get("v").and_then(Value::as_f64) != Some(1.0) {
            continue;
        }
        let url = x.get("url").and_then(Value::as_str).unwrap_or("");
        if !linked.iter().any(|l| l == url) || !previewable_url(url, origin) {
            continue;
        }
        let kind = x.get("kind").and_then(Value::as_str).filter(|k| KINDS.contains(k)).unwrap_or("web");
        let mut out = Map::new();
        out.insert("v".into(), json!(1));
        out.insert("url".into(), json!(url));
        out.insert("title".into(), json!(clean_text(x.get("title"), TITLE_MAX)));
        out.insert("desc".into(), json!(clean_text(x.get("desc"), DESC_MAX)));
        out.insert("site".into(), json!(clean_text(x.get("site"), SITE_MAX)));
        out.insert("kind".into(), json!(kind));
        let img = clean_img(x.get("img"));
        let any = !out["title"].as_str().unwrap_or("").is_empty()
            || !out["desc"].as_str().unwrap_or("").is_empty()
            || img.is_some();
        if let Some(img) = img {
            out.insert("img".into(), img);
        }
        if any {
            return Some(Value::Array(vec![Value::Object(out)]));
        }
    }
    None
}

/// linkpreview.js hostLabel: the host (with its port), without a leading "www.".
pub fn host_label(url: &str) -> String {
    let Ok(u) = Url::parse(url) else { return String::new() };
    let host = match (u.host_str(), u.port()) {
        (Some(h), Some(p)) => format!("{h}:{p}"),
        (Some(h), None) => h.to_string(),
        _ => return String::new(),
    };
    host.strip_prefix("www.").map(str::to_string).unwrap_or(host)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Action {
    Open,
    Confirm,
    InApp,
    Refuse,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Verdict {
    pub action: Action,
    pub url: String,
    pub host_label: String,
    pub punycode: Option<String>,
}

/// What a tap on a link may do (M4 spec §6.4).
pub fn safe_link(url: &str, origin: &str) -> Verdict {
    let refuse = || Verdict { action: Action::Refuse, url: url.to_string(), host_label: String::new(), punycode: None };
    if url.is_empty() || utf16_len(url) > URL_MAX || url.chars().any(|c| sneaky(c) || c.is_control() || invisible(c)) {
        return refuse();
    }
    let Ok(u) = Url::parse(url) else { return refuse() };
    let scheme = u.scheme();
    if scheme != "https" && scheme != "http" {
        return refuse();
    }
    if !u.username().is_empty() || u.password().is_some() {
        return refuse();
    }
    let Some(host) = u.host() else { return refuse() };
    let ascii_host = u.host_str().unwrap_or("").to_string();
    if ascii_host.is_empty() {
        return refuse();
    }
    let puny = ascii_host.split('.').any(|l| l.starts_with("xn--"));
    let unicode = if puny { url::quirks::domain_to_unicode(&ascii_host) } else { ascii_host.clone() };
    let label = {
        let h = match u.port() {
            Some(p) => format!("{unicode}:{p}"),
            None => unicode.clone(),
        };
        h.strip_prefix("www.").map(str::to_string).unwrap_or(h)
    };
    let verdict = |action| Verdict {
        action,
        url: u.as_str().to_string(),
        host_label: label.clone(),
        punycode: puny.then(|| ascii_host.clone()),
    };
    if let Ok(o) = Url::parse(origin)
        && o.origin() == u.origin()
    {
        let frag = u.fragment().unwrap_or("");
        let path = u.path();
        let in_app = path.starts_with("/invite/")
            || (path == "/" && (frag.starts_with("m/") || frag.starts_with("c/")) && frag.len() > 2);
        if in_app {
            return verdict(Action::InApp);
        }
    }
    let ip = matches!(host, Host::Ipv4(_) | Host::Ipv6(_));
    if scheme == "http" || ip || puny || mixed(&written_host(url, scheme)) {
        return verdict(Action::Confirm);
    }
    verdict(Action::Open)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn link_filter() {
        let o = "https://ember.example";
        assert_eq!(safe_link("https://example.org/x", o).action, Action::Open);
        assert_eq!(safe_link("http://example.org/x", o).action, Action::Confirm);
        assert_eq!(safe_link("https://user:pw@example.org/", o).action, Action::Refuse);
        assert_eq!(safe_link("javascript:alert(1)", o).action, Action::Refuse);
        assert_eq!(safe_link("https://10.0.0.1/", o).action, Action::Confirm);
        let p = safe_link("https://xn--80ak6aa92e.com/", o);
        assert_eq!(p.action, Action::Confirm);
        assert_eq!(p.host_label, "аррӏе.com");
        assert_eq!(p.punycode.as_deref(), Some("xn--80ak6aa92e.com"));
        assert_eq!(safe_link("https://аpple.com/", o).action, Action::Confirm);
        assert_eq!(safe_link("https://ember.example/invite/abc", o).action, Action::InApp);
        assert_eq!(safe_link("https://ember.example/#m/abc", o).action, Action::InApp);
        assert_eq!(safe_link("https://ember.example/x", o).action, Action::Open);
        assert_eq!(safe_link("https://a.com/\u{202e}x", o).action, Action::Refuse);
        assert_eq!(safe_link("https://www.a.com:8443/", o).host_label, "a.com:8443");
    }
}
