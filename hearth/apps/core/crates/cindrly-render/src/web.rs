//! Writing a render back out as HTML, for the tests only (M4 spec §6.8): [web_html] writes exactly what markdown.js
//! writes for the same text (the template with every atom filled in by the same resolvers the vector generator used),
//! and [dom_html] writes the tree from tree.rs the way a browser's `innerHTML` writes the tree it built. The vectors
//! compare the first with markdown.js's string and the second with Chromium's.
use crate::js::escape_html as esc;
use crate::markdown::{pieces, Atom, Piece, Rendered, SPOILER_OPEN};
use crate::tree::{mention_name, El, Node};

pub struct Emoji {
    pub url: String,
}
pub struct Role {
    pub name: String,
    pub mine: bool,
    pub color: Option<String>,
}
pub struct Channel {
    pub name: String,
    pub voice: bool,
    pub server_id: Option<String>,
}

/// What markdown.js's resolvers and Intl give (the generator's fixed stand-ins).
pub trait Resolve {
    fn emoji(&self, id: &str) -> Option<Emoji>;
    fn role(&self, id: &str) -> Option<Role>;
    fn channel(&self, id: &str) -> Option<Channel>;
    /// formatStamp(seconds, style).
    fn stamp(&self, seconds: i64, style: char) -> String;
    /// util.js icons.speaker, as written (`dom`: as Chromium writes it back).
    fn speaker(&self, dom: bool) -> String;
}

/// `new Date(seconds * 1000).toISOString()`.
pub fn iso(seconds: i64) -> String {
    let days = seconds.div_euclid(86400);
    let secs = seconds.rem_euclid(86400);
    // civil_from_days (H. Hinnant)
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let mut y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    if m <= 2 {
        y += 1;
    }
    let year = if (0..=9999).contains(&y) {
        format!("{y:04}")
    } else if y < 0 {
        format!("-{:06}", -y)
    } else {
        format!("+{y:06}")
    };
    format!("{year}-{m:02}-{d:02}T{:02}:{:02}:{:02}.000Z", secs / 3600, secs % 3600 / 60, secs % 60)
}

fn atom_html(a: &Atom, inline: bool, r: &dyn Resolve) -> String {
    match a {
        Atom::CodeBlock { text, .. } => format!("<pre class=\"md-pre\"><code>{}</code></pre>", esc(text)),
        Atom::InlineCode(t) => format!("<code class=\"md-code\">{}</code>", esc(t)),
        Atom::CustomEmoji { name, id, .. } => match r.emoji(id) {
            Some(e) => format!(
                "<img class=\"cemoji\" src=\"{}\" alt=\":{name}:\" title=\":{name}:\" draggable=\"false\" loading=\"lazy\">",
                esc(&e.url)
            ),
            None => esc(&format!(":{name}:")),
        },
        Atom::RoleMention(id) => match r.role(id) {
            None => "<span class=\"mention\">@deleted-role</span>".into(),
            Some(x) => format!(
                "<span class=\"mention role-mention{}\"{}>@{}</span>",
                if x.mine { " mention-me" } else { "" },
                x.color.map(|c| format!(" style=\"--rc:{}\"", esc(&c))).unwrap_or_default(),
                esc(&x.name)
            ),
        },
        Atom::ChannelMention(id) => match r.channel(id) {
            None if inline => "#unknown-channel".into(),
            None => "<span class=\"channel-unknown\">#unknown-channel</span>".into(),
            Some(c) if inline => format!("#{}", esc(&c.name)),
            Some(c) => {
                let name = esc(&c.name);
                format!(
                    "<a class=\"mention channel-mention\" href=\"#c/{}\" data-channel=\"{}\" data-server=\"{}\"{}>{}{name}</a>",
                    esc(id),
                    esc(id),
                    esc(c.server_id.as_deref().unwrap_or("")),
                    if c.voice { format!(" aria-label=\"{name} (voice channel)\"") } else { String::new() },
                    if c.voice { format!("<span class=\"ic\">{}</span>", r.speaker(false)) } else { "#".into() }
                )
            }
        },
        Atom::Timestamp { seconds, style } => {
            let words = r.stamp(*seconds, style.unwrap_or('f'));
            if inline {
                esc(&words)
            } else {
                format!(
                    "<time class=\"md-time\" datetime=\"{}\" title=\"{}\">{}</time>",
                    iso(*seconds),
                    esc(&r.stamp(*seconds, 'F')),
                    esc(&words)
                )
            }
        }
        Atom::Link(u) => {
            format!("<a href=\"{}\" target=\"_blank\" rel=\"noopener noreferrer nofollow\">{}</a>", esc(u), esc(u))
        }
    }
}

/// markdown.js render()'s string.
pub fn web_html(r: &Rendered, res: &dyn Resolve) -> String {
    let mut out = String::new();
    for p in pieces(&r.template, r.atoms.len()) {
        match p {
            Piece::Html(h) => out.push_str(h),
            Piece::Atom(Some(k)) => out.push_str(&atom_html(&r.atoms[k], r.inline, res)),
            Piece::Atom(None) => out.push_str("undefined"),
        }
    }
    out
}

fn norm(s: &str) -> String {
    s.replace("\r\n", "\n").replace('\r', "\n")
}

/// Text as innerHTML writes it (NUL never reaches the tree).
fn dom_text(s: &str) -> String {
    let mut o = String::new();
    for c in norm(s).chars() {
        match c {
            '&' => o.push_str("&amp;"),
            '<' => o.push_str("&lt;"),
            '>' => o.push_str("&gt;"),
            '\u{a0}' => o.push_str("&nbsp;"),
            '\0' => {}
            c => o.push(c),
        }
    }
    o
}

fn dom_attr(s: &str) -> String {
    let mut o = String::new();
    for c in norm(s).chars() {
        match c {
            '&' => o.push_str("&amp;"),
            '"' => o.push_str("&quot;"),
            '<' => o.push_str("&lt;"),
            '>' => o.push_str("&gt;"),
            '\u{a0}' => o.push_str("&nbsp;"),
            '\0' => o.push('\u{fffd}'),
            c => o.push(c),
        }
    }
    o
}

fn dom_atom(a: &Atom, inline: bool, r: &dyn Resolve) -> String {
    match a {
        Atom::CodeBlock { text, .. } => format!("<pre class=\"md-pre\"><code>{}</code></pre>", dom_text(text)),
        Atom::InlineCode(t) => format!("<code class=\"md-code\">{}</code>", dom_text(t)),
        Atom::CustomEmoji { name, id, .. } => match r.emoji(id) {
            Some(e) => format!(
                "<img class=\"cemoji\" src=\"{}\" alt=\":{name}:\" title=\":{name}:\" draggable=\"false\" loading=\"lazy\">",
                dom_attr(&e.url)
            ),
            None => dom_text(&format!(":{name}:")),
        },
        Atom::RoleMention(id) => match r.role(id) {
            None => "<span class=\"mention\">@deleted-role</span>".into(),
            Some(x) => format!(
                "<span class=\"mention role-mention{}\"{}>@{}</span>",
                if x.mine { " mention-me" } else { "" },
                x.color.map(|c| format!(" style=\"--rc:{}\"", dom_attr(&c))).unwrap_or_default(),
                dom_text(&x.name)
            ),
        },
        Atom::ChannelMention(id) => match r.channel(id) {
            None if inline => "#unknown-channel".into(),
            None => "<span class=\"channel-unknown\">#unknown-channel</span>".into(),
            Some(c) if inline => format!("#{}", dom_text(&c.name)),
            Some(c) => format!(
                "<a class=\"mention channel-mention\" href=\"#c/{}\" data-channel=\"{}\" data-server=\"{}\"{}>{}{}</a>",
                dom_attr(id),
                dom_attr(id),
                dom_attr(c.server_id.as_deref().unwrap_or("")),
                if c.voice { format!(" aria-label=\"{} (voice channel)\"", dom_attr(&c.name)) } else { String::new() },
                if c.voice { format!("<span class=\"ic\">{}</span>", r.speaker(true)) } else { "#".into() },
                dom_text(&c.name)
            ),
        },
        Atom::Timestamp { seconds, style } => {
            let words = r.stamp(*seconds, style.unwrap_or('f'));
            if inline {
                dom_text(&words)
            } else {
                format!(
                    "<time class=\"md-time\" datetime=\"{}\" title=\"{}\">{}</time>",
                    iso(*seconds),
                    dom_attr(&r.stamp(*seconds, 'F')),
                    dom_text(&words)
                )
            }
        }
        Atom::Link(u) => format!(
            "<a href=\"{}\" target=\"_blank\" rel=\"noopener noreferrer nofollow\">{}</a>",
            dom_attr(u),
            dom_text(u)
        ),
    }
}

fn el_open(e: El) -> String {
    match e {
        El::Strong => "<strong>".into(),
        El::Underline => "<u>".into(),
        El::Emphasis => "<em>".into(),
        El::Strike => "<s>".into(),
        El::Spoiler => SPOILER_OPEN.into(),
        El::Mention { me } => format!("<span class=\"mention{}\">", if me { " mention-me" } else { "" }),
        El::Heading(l) => format!("<span class=\"md-h{l}\">"),
        El::Subtext => "<span class=\"md-sub\">".into(),
        El::Quote => "<span class=\"md-quote\">".into(),
        El::ListItem { ordered, level, n } => format!(
            "<span class=\"md-li{}{}\"{}>",
            if ordered { " md-ol" } else { "" },
            if level > 0 { format!(" md-lv{level}") } else { String::new() },
            if ordered { format!(" data-n=\"{n}\"") } else { String::new() }
        ),
    }
}

fn el_close(e: El) -> &'static str {
    match e {
        El::Strong => "</strong>",
        El::Underline => "</u>",
        El::Emphasis => "</em>",
        El::Strike => "</s>",
        _ => "</span>",
    }
}

/// The tree, as a browser's innerHTML writes it.
pub fn dom_html(nodes: &[Node], inline: bool, r: &dyn Resolve) -> String {
    let mut out = String::new();
    for n in nodes {
        match n {
            Node::Text(t) => out.push_str(&dom_text(t)),
            Node::LineBreak => out.push_str("<br>"),
            Node::Atom(a) => out.push_str(&dom_atom(a, inline, r)),
            Node::El(El::Mention { me }, c) => {
                out.push_str(&el_open(El::Mention { me: *me }));
                out.push_str(&dom_text(&format!("@{}", mention_name(c))));
                out.push_str("</span>");
            }
            Node::El(e, c) => {
                out.push_str(&el_open(*e));
                out.push_str(&dom_html(c, inline, r));
                out.push_str(el_close(*e));
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    #[test]
    fn iso_dates() {
        assert_eq!(super::iso(0), "1970-01-01T00:00:00.000Z");
        assert_eq!(super::iso(1_700_000_000), "2023-11-14T22:13:20.000Z");
        assert_eq!(super::iso(-62_198_755_200), "-000001-01-01T00:00:00.000Z");
        assert_eq!(super::iso(8_640_000_000_000), "+275760-09-13T00:00:00.000Z");
    }
}
