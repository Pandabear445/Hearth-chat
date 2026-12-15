//! markdown.js renderDoc: longer documents (Terms of Service) as headings, bullet lists and paragraphs, each line
//! rendered inline.
use crate::js::{chars, is_space};
use crate::markdown::{render, Opts, Rendered};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DocKind {
    Paragraph,
    Heading(u8),
    /// One `<li>`; `first` starts a new `<ul>`.
    ListItem {
        first: bool,
    },
}

/// A block and its lines (a paragraph's lines are joined with line breaks).
#[derive(Debug, Clone)]
pub struct DocBlock {
    pub kind: DocKind,
    pub lines: Vec<Rendered>,
}

fn inline(t: &str) -> Rendered {
    render(t, &Opts { mention_name: String::new(), inline: true, everyone: true })
}

fn terminator(c: char) -> bool {
    matches!(c, '\n' | '\r' | '\u{2028}' | '\u{2029}')
}

/// `^(#{1,3})\s+(.*)$`
fn heading(line: &[char]) -> Option<(u8, String)> {
    let h = line.iter().take_while(|c| **c == '#').count();
    if !(1..=3).contains(&h) {
        return None;
    }
    let w = line[h..].iter().take_while(|c| is_space(**c)).count();
    let rest = &line[h + w..];
    (w >= 1 && !rest.iter().any(|c| terminator(*c))).then(|| (h as u8, rest.iter().collect()))
}

/// `^\s*[-*]\s+(.*)$`
fn bullet(line: &[char]) -> Option<String> {
    let i = line.iter().take_while(|c| is_space(**c)).count();
    if !matches!(line.get(i), Some('-' | '*')) {
        return None;
    }
    let w = line[i + 1..].iter().take_while(|c| is_space(**c)).count();
    let rest = &line[i + 1 + w..];
    (w >= 1 && !rest.iter().any(|c| terminator(*c))).then(|| rest.iter().collect())
}

pub fn render_doc(text: &str) -> Vec<DocBlock> {
    let mut out = Vec::new();
    let mut list: Option<Vec<String>> = None;
    let mut para: Vec<String> = Vec::new();
    fn flush_para(out: &mut Vec<DocBlock>, para: &mut Vec<String>) {
        if !para.is_empty() {
            out.push(DocBlock { kind: DocKind::Paragraph, lines: para.drain(..).map(|l| inline(&l)).collect() });
        }
    }
    fn flush_list(out: &mut Vec<DocBlock>, list: &mut Option<Vec<String>>) {
        if let Some(items) = list.take() {
            for (i, l) in items.iter().enumerate() {
                out.push(DocBlock { kind: DocKind::ListItem { first: i == 0 }, lines: vec![inline(l)] });
            }
        }
    }
    for raw in text.split('\n') {
        let line = raw.trim_end_matches(is_space);
        let lc = chars(line);
        if let Some((n, body)) = heading(&lc) {
            flush_para(&mut out, &mut para);
            flush_list(&mut out, &mut list);
            out.push(DocBlock { kind: DocKind::Heading(n), lines: vec![inline(&body)] });
            continue;
        }
        if let Some(body) = bullet(&lc) {
            flush_para(&mut out, &mut para);
            list.get_or_insert_with(Vec::new).push(body);
            continue;
        }
        if cindrly_crypto::jscompat::trim(line).is_empty() {
            flush_para(&mut out, &mut para);
            flush_list(&mut out, &mut list);
            continue;
        }
        flush_list(&mut out, &mut list);
        para.push(line.to_string());
    }
    flush_para(&mut out, &mut para);
    flush_list(&mut out, &mut list);
    out
}
