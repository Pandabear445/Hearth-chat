//! Reading markdown.js's HTML (the template, whose every tag and entity this crate wrote itself) back into a tree.
//!
//! The inline patterns run one after another on the same string, so their tags can overlap: `*a __b* c__` gives
//! `<em>a <u>b</em> c</u>`. A browser builds a tree from that by the HTML parser's rules; for the elements here
//! (formatting elements em, strong, u, s, and spans) those come down to: closing an element closes everything opened
//! inside it, and formatting elements closed that way open again before the next content. That is what this does, and
//! the vectors compare the result with what Chromium builds (`innerHTML` of the same HTML).
use crate::markdown::{pieces, Atom, Piece, Rendered, SPOILER_OPEN};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum El {
    Strong,
    Underline,
    Emphasis,
    Strike,
    Spoiler,
    /// `@name` (me: it mentions the reader). Its children are the text `@name`.
    Mention {
        me: bool,
    },
    Heading(u8),
    Subtext,
    ListItem {
        ordered: bool,
        level: u8,
        n: u64,
    },
    Quote,
}

impl El {
    fn formatting(self) -> bool {
        matches!(self, El::Strong | El::Underline | El::Emphasis | El::Strike)
    }
    fn is_span(self) -> bool {
        !self.formatting()
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Node {
    Text(String),
    LineBreak,
    Atom(Atom),
    El(El, Vec<Node>),
}

struct Builder {
    stack: Vec<(El, Vec<Node>)>,
    root: Vec<Node>,
    pending: Vec<El>,
}

impl Builder {
    fn cur(&mut self) -> &mut Vec<Node> {
        match self.stack.last_mut() {
            Some((_, c)) => c,
            None => &mut self.root,
        }
    }
    fn materialize(&mut self) {
        for el in std::mem::take(&mut self.pending) {
            self.stack.push((el, Vec::new()));
        }
    }
    fn text(&mut self, t: &str) {
        let t: String = t.chars().filter(|c| *c != '\0').collect::<String>().replace("\r\n", "\n").replace('\r', "\n");
        if t.is_empty() {
            return;
        }
        self.materialize();
        let cur = self.cur();
        if let Some(Node::Text(prev)) = cur.last_mut() {
            prev.push_str(&t);
        } else {
            cur.push(Node::Text(t));
        }
    }
    fn push(&mut self, n: Node) {
        self.materialize();
        self.cur().push(n);
    }
    fn open(&mut self, el: El) {
        self.materialize();
        self.stack.push((el, Vec::new()));
    }
    fn pop(&mut self) -> El {
        let (el, children) = self.stack.pop().expect("pop with an open element");
        self.cur().push(Node::El(el, children));
        el
    }
    /// An end tag: `span` closes the nearest span, the others the nearest element of their kind.
    fn close(&mut self, matches: impl Fn(El) -> bool) {
        let Some(at) = self.stack.iter().rposition(|(e, _)| matches(*e)) else {
            // Not open: a formatting element waiting to open again is dropped instead (the browser ignores the tag).
            if let Some(i) = self.pending.iter().rposition(|e| matches(*e)) {
                self.pending.remove(i);
            }
            return;
        };
        let mut reopen = Vec::new();
        while self.stack.len() > at + 1 {
            let el = self.pop();
            if el.formatting() {
                reopen.insert(0, el);
            }
        }
        self.pop();
        reopen.extend(std::mem::take(&mut self.pending));
        self.pending = reopen;
    }
}

fn span_el(tag: &str) -> El {
    if tag == SPOILER_OPEN {
        return El::Spoiler;
    }
    let cls = tag.strip_prefix("<span class=\"").and_then(|t| t.split('"').next()).unwrap_or("");
    let n = tag.split("data-n=\"").nth(1).and_then(|t| t.split('"').next()).and_then(|t| t.parse().ok()).unwrap_or(0);
    let mut words = cls.split(' ');
    let first = words.next().unwrap_or("");
    let rest: Vec<&str> = words.collect();
    let level = rest.iter().find_map(|w| w.strip_prefix("md-lv")).and_then(|l| l.parse().ok()).unwrap_or(0);
    match first {
        "mention" => El::Mention { me: rest.contains(&"mention-me") },
        "md-quote" => El::Quote,
        "md-h1" => El::Heading(1),
        "md-h2" => El::Heading(2),
        "md-h3" => El::Heading(3),
        "md-sub" => El::Subtext,
        _ => El::ListItem { ordered: rest.contains(&"md-ol"), level, n },
    }
}

fn entity(e: &str) -> &'static str {
    match e {
        "&amp;" => "&",
        "&lt;" => "<",
        "&gt;" => ">",
        "&quot;" => "\"",
        _ => "'",
    }
}

fn parse_html(b: &mut Builder, html: &str) {
    let mut i = 0;
    let bytes = html.as_bytes();
    let mut text_start = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'<' => {
                b.text(&html[text_start..i]);
                let end = i + html[i..].find('>').expect("a tag this crate wrote") + 1;
                let tag = &html[i..end];
                match tag {
                    "<strong>" => b.open(El::Strong),
                    "<u>" => b.open(El::Underline),
                    "<em>" => b.open(El::Emphasis),
                    "<s>" => b.open(El::Strike),
                    "<br>" => b.push(Node::LineBreak),
                    "</strong>" => b.close(|e| e == El::Strong),
                    "</u>" => b.close(|e| e == El::Underline),
                    "</em>" => b.close(|e| e == El::Emphasis),
                    "</s>" => b.close(|e| e == El::Strike),
                    "</span>" => b.close(El::is_span),
                    _ => b.open(span_el(tag)),
                }
                i = end;
                text_start = i;
            }
            b'&' => {
                b.text(&html[text_start..i]);
                let end = i + html[i..].find(';').expect("an entity this crate wrote") + 1;
                b.text(entity(&html[i..end]));
                i = end;
                text_start = i;
            }
            _ => i += 1,
        }
    }
    b.text(&html[text_start..]);
}

/// Mention elements become their name; empty text goes.
fn tidy(nodes: Vec<Node>) -> Vec<Node> {
    nodes
        .into_iter()
        .map(|n| match n {
            Node::El(e, c) => Node::El(e, tidy(c)),
            n => n,
        })
        .collect()
}

impl Rendered {
    /// The tree a browser builds from markdown.js's HTML for this text.
    pub fn nodes(&self) -> Vec<Node> {
        let mut b = Builder { stack: Vec::new(), root: Vec::new(), pending: Vec::new() };
        for p in pieces(&self.template, self.atoms.len()) {
            match p {
                Piece::Html(h) => parse_html(&mut b, h),
                Piece::Atom(Some(k)) => b.push(Node::Atom(self.atoms[k].clone())),
                Piece::Atom(None) => b.text("undefined"),
            }
        }
        while !b.stack.is_empty() {
            b.pop();
        }
        tidy(b.root)
    }
}

/// The text of a mention element's children (`@name` without the `@`).
pub fn mention_name(children: &[Node]) -> String {
    let mut s = String::new();
    for c in children {
        if let Node::Text(t) = c {
            s.push_str(t);
        }
    }
    s.strip_prefix('@').map(str::to_string).unwrap_or(s)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::markdown::{render, Opts};

    fn tree(t: &str) -> Vec<Node> {
        render(t, &Opts { everyone: true, ..Opts::default() }).nodes()
    }

    #[test]
    fn misnested_reopens() {
        let t = tree("*a __b* c__");
        let em = |c| Node::El(El::Emphasis, c);
        let u = |c| Node::El(El::Underline, c);
        let txt = |s: &str| Node::Text(s.into());
        assert_eq!(t, vec![em(vec![txt("a "), u(vec![txt("b")])]), u(vec![txt(" c")])]);
    }

    #[test]
    fn spoiler_cut_short() {
        let t = tree("*a ||b* c||");
        assert_eq!(
            t,
            vec![
                Node::El(
                    El::Emphasis,
                    vec![Node::Text("a ".into()), Node::El(El::Spoiler, vec![Node::Text("b".into())])]
                ),
                Node::Text(" c".into())
            ]
        );
    }
}
