//! cindrly-render as Dart sees it (M4 spec §6.2): markdown to typed nodes (never HTML), the link and attachment URL
//! filters, reader-side payload cleaning and the payload builder. Owned by package MESSAGES.
//!
//! The signatures were fixed by SHELL in phase A (the generated Dart API does not change); the bodies call the
//! cindrly-render crate, which matches the web client's JavaScript (its tests/vectors.rs).
//!
//! The AST is a flat struct with a kind tag rather than a Rust enum with fields: flutter_rust_bridge would map such an
//! enum to freezed classes, which would add freezed and a second code generator to the app for no gain.

use flutter_rust_bridge::frb;

/// Options for [render_markdown] (markdown.js render's opts).
pub struct RenderOpts {
    /// The reader's username: `@name` for it renders as a mention of "me".
    pub mention_name: String,
    /// Inline mode (replies, previews): line markers dropped, lines joined by spaces.
    pub inline: bool,
    /// `@everyone`, `@here`, `@channel` are mentions (the author may use them).
    pub everyone: bool,
}

/// What a [Node] is. Inline kinds first, then the line blocks.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NodeKind {
    Text,
    Strong,
    Underline,
    Emphasis,
    Strike,
    Spoiler,
    InlineCode,
    /// `lang` (optional) and `text`.
    CodeBlock,
    /// `url` (already passed the link filter's syntax rule) and `text`.
    Link,
    /// `name`, and `me` when it mentions the reader.
    Mention,
    /// `id`: resolved in Dart (unknown: `@deleted-role`).
    RoleMention,
    /// `id`: resolved in Dart (unknown: `#unknown-channel`).
    ChannelMention,
    /// `name`, `id`, `animated`.
    CustomEmoji,
    /// `seconds` and `style` (one of tTdDfFR, or none).
    Timestamp,
    LineBreak,
    /// `level` 1-3, `children`.
    Heading,
    Subtext,
    /// `ordered`, `level` (nesting 0-2), `n` (the number shown), `children`.
    ListItem,
    Quote,
}

/// One node of rendered markdown. Only the fields its [NodeKind] names are set.
#[derive(Debug, Clone)]
pub struct Node {
    pub kind: NodeKind,
    pub text: String,
    pub url: Option<String>,
    pub lang: Option<String>,
    pub id: Option<String>,
    pub name: Option<String>,
    pub me: bool,
    pub animated: bool,
    pub seconds: Option<i64>,
    pub style: Option<String>,
    pub level: u8,
    pub ordered: bool,
    pub n: u32,
    pub children: Vec<Node>,
}

impl Node {
    fn of(kind: NodeKind) -> Node {
        Node {
            kind,
            text: String::new(),
            url: None,
            lang: None,
            id: None,
            name: None,
            me: false,
            animated: false,
            seconds: None,
            style: None,
            level: 0,
            ordered: false,
            n: 0,
            children: Vec::new(),
        }
    }
}

/// A block of a longer document (Terms of Service), as markdown.js renderDoc.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BlockKind {
    Paragraph,
    Heading,
    ListItem,
    Quote,
    CodeBlock,
    Rule,
}

#[derive(Debug, Clone)]
pub struct Block {
    pub kind: BlockKind,
    pub level: u8,
    pub nodes: Vec<Node>,
}

/// readableText's pieces: plain text, or an id Dart resolves to a name.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TokenKind {
    Text,
    Role,
    Channel,
    Emoji,
    Timestamp,
}

#[derive(Debug, Clone)]
pub struct Token {
    pub kind: TokenKind,
    pub text: String,
    pub id: Option<String>,
}

/// What [clean_payload] needs to know about the message as the server listed it.
pub struct PayloadCtx {
    pub message_id: String,
    pub created_at_ms: f64,
    pub reply_to: Option<String>,
    pub thread_id: Option<String>,
    /// The disappearing timers this server offers (seconds); a payload's `x` counts only if it is one of them.
    pub offered_timers: Vec<u32>,
    /// Whether the message opened with a trusted key (binding.js trustedBinding).
    pub trusted: bool,
}

/// A cleaned payload as JSON (`t f p x l ph` and the binding fields kept), plus what the reader should know.
#[derive(Debug, Clone)]
pub struct CleanPayload {
    pub json: String,
    /// The payload declares a version above what this app reads: show "needs a newer version".
    pub newer_version: bool,
    /// binding.js checkBinding failed for a trusted message: TRUST decides how to flag it.
    pub binding_mismatch: bool,
}

/// What the composer hands over for a new message or an edit.
pub struct PayloadInput {
    pub text: String,
    /// The files' JSON array (after upload), or None.
    pub files_json: Option<String>,
    pub reply_to: Option<String>,
    pub thread_id: Option<String>,
    /// Disappearing timer in seconds, if any.
    pub expires_in: Option<u32>,
    /// Link previews the composer made, as JSON, or None.
    pub links_json: Option<String>,
    /// For an edit: the original payload's JSON (its `u r th ts` are kept and `v` goes up).
    pub edit_of_json: Option<String>,
    pub now_ms: f64,
}

/// What [classify_ciphertext] found.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CiphertextClass {
    /// A format this core reads (`format` says which).
    Known,
    /// Looks like ciphertext with a prefix this core does not read (`prefix`): "needs a newer version".
    Unknown,
    /// Not ciphertext at all (a legacy plaintext or bot message).
    NotCiphertext,
}

#[derive(Debug, Clone)]
pub struct CiphertextKind {
    pub class: CiphertextClass,
    pub format: Option<String>,
    pub prefix: Option<String>,
}

/// Where a link would lead from.
pub struct LinkCtx {
    /// This session's server origin (scheme://host[:port]).
    pub origin: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LinkAction {
    /// Open in the system browser at once.
    Open,
    /// Ask first ("Open link? host — url").
    Confirm,
    /// An invite, channel or message link of this server: open inside the app.
    InApp,
    /// Never open.
    Refuse,
}

#[derive(Debug, Clone)]
pub struct LinkVerdict {
    pub action: LinkAction,
    pub url: String,
    /// The host as shown to the person (computed from the URL, never from the message).
    pub host_label: String,
    /// The punycode form when the host has `xn--` labels.
    pub punycode: Option<String>,
}

use cindrly_render::markdown::{Atom, Readable};
use cindrly_render::tree::{self, El};

fn atom(a: Atom) -> Node {
    match a {
        Atom::CodeBlock { lang, text } => Node { lang, text, ..Node::of(NodeKind::CodeBlock) },
        Atom::InlineCode(text) => Node { text, ..Node::of(NodeKind::InlineCode) },
        Atom::CustomEmoji { animated, name, id } => Node {
            animated,
            text: format!(":{name}:"),
            name: Some(name),
            id: Some(id),
            ..Node::of(NodeKind::CustomEmoji)
        },
        Atom::RoleMention(id) => Node { id: Some(id), ..Node::of(NodeKind::RoleMention) },
        Atom::ChannelMention(id) => Node { id: Some(id), ..Node::of(NodeKind::ChannelMention) },
        Atom::Timestamp { seconds, style } => {
            Node { seconds: Some(seconds), style: style.map(String::from), ..Node::of(NodeKind::Timestamp) }
        }
        Atom::Link(url) => Node { text: url.clone(), url: Some(url), ..Node::of(NodeKind::Link) },
    }
}

fn nodes(list: Vec<tree::Node>) -> Vec<Node> {
    list.into_iter()
        .map(|n| match n {
            tree::Node::Text(text) => Node { text, ..Node::of(NodeKind::Text) },
            tree::Node::LineBreak => Node::of(NodeKind::LineBreak),
            tree::Node::Atom(a) => atom(a),
            tree::Node::El(El::Mention { me }, c) => {
                let name = tree::mention_name(&c);
                Node { text: format!("@{name}"), name: Some(name), me, ..Node::of(NodeKind::Mention) }
            }
            tree::Node::El(e, c) => {
                let children = nodes(c);
                match e {
                    El::Strong => Node { children, ..Node::of(NodeKind::Strong) },
                    El::Underline => Node { children, ..Node::of(NodeKind::Underline) },
                    El::Emphasis => Node { children, ..Node::of(NodeKind::Emphasis) },
                    El::Strike => Node { children, ..Node::of(NodeKind::Strike) },
                    El::Spoiler => Node { children, ..Node::of(NodeKind::Spoiler) },
                    El::Heading(level) => Node { level, children, ..Node::of(NodeKind::Heading) },
                    El::Subtext => Node { children, ..Node::of(NodeKind::Subtext) },
                    El::ListItem { ordered, level, n } => Node {
                        ordered,
                        level,
                        n: u32::try_from(n).unwrap_or(u32::MAX),
                        children,
                        ..Node::of(NodeKind::ListItem)
                    },
                    El::Quote => Node { children, ..Node::of(NodeKind::Quote) },
                    El::Mention { .. } => unreachable!("handled above"),
                }
            }
        })
        .collect()
}

/// Markdown -> nodes, as public/js/markdown.js render().
#[frb(sync)]
pub fn render_markdown(text: String, opts: RenderOpts) -> Vec<Node> {
    let o = cindrly_render::markdown::Opts {
        mention_name: opts.mention_name,
        inline: opts.inline,
        everyone: opts.everyone,
    };
    nodes(cindrly_render::markdown::render(&text, &o).nodes())
}

/// Longer documents (Terms of Service), as renderDoc(). A list item with `level` 1 starts a new list.
#[frb(sync)]
pub fn render_doc(text: String) -> Vec<Block> {
    use cindrly_render::doc::DocKind;
    cindrly_render::doc::render_doc(&text)
        .into_iter()
        .map(|b| {
            let mut out = Vec::new();
            for (i, l) in b.lines.iter().enumerate() {
                if i > 0 {
                    out.push(Node::of(NodeKind::LineBreak));
                }
                out.extend(nodes(l.nodes()));
            }
            let (kind, level) = match b.kind {
                DocKind::Paragraph => (BlockKind::Paragraph, 0),
                DocKind::Heading(n) => (BlockKind::Heading, n),
                DocKind::ListItem { first } => (BlockKind::ListItem, u8::from(first)),
            };
            Block { kind, level, nodes: out }
        })
        .collect()
}

/// Plain text for previews and notifications, as readableText().
#[frb(sync)]
pub fn readable_tokens(text: String) -> Vec<Token> {
    cindrly_render::markdown::readable(&text)
        .into_iter()
        .map(|r| match r {
            Readable::Text(text) => Token { kind: TokenKind::Text, text, id: None },
            Readable::Channel(id) => Token { kind: TokenKind::Channel, text: String::new(), id: Some(id) },
            Readable::Role(id) => Token { kind: TokenKind::Role, text: String::new(), id: Some(id) },
            Readable::Emoji { name, id } => Token { kind: TokenKind::Emoji, text: format!(":{name}:"), id: Some(id) },
            // The style letter is the text; the seconds are the id.
            Readable::Timestamp { seconds, style, .. } => {
                Token { kind: TokenKind::Timestamp, text: style.to_string(), id: Some(seconds.to_string()) }
            }
        })
        .collect()
}

#[frb(sync)]
pub fn is_jumbo(text: String) -> bool {
    cindrly_render::markdown::is_jumbo(&text)
}

#[frb(sync)]
pub fn mentions_user(text: String, username: String) -> bool {
    cindrly_render::markdown::mentions_user(&text, &username)
}

#[frb(sync)]
pub fn linked_urls(text: String, skip_spoilers: bool) -> Vec<String> {
    cindrly_render::markdown::linked_urls(&text, skip_spoilers)
}

/// What a reader keeps of a decrypted payload (secure.js 974 / 1225).
#[frb(sync)]
pub fn clean_payload(payload_json: String, ctx: PayloadCtx) -> Result<CleanPayload, String> {
    let _ = &ctx.message_id;
    let payload = cindrly_render::payload::parse(&payload_json)?;
    let offered: Vec<i64> = ctx.offered_timers.iter().map(|t| i64::from(*t)).collect();
    let c = cindrly_render::payload::Ctx {
        reply_to: ctx.reply_to.as_deref(),
        thread_id: ctx.thread_id.as_deref(),
        created_at_ms: ctx.created_at_ms,
        offered_timers: &offered,
        trusted: ctx.trusted,
        origin: "",
    };
    let out = cindrly_render::payload::clean_payload(&payload, &c)?;
    Ok(CleanPayload {
        json: out.value.to_string(),
        newer_version: out.newer_version,
        binding_mismatch: out.binding_mismatch,
    })
}

/// The payload for a new message or an edit (binding.js bindNew / bindEdit + the app's fields).
#[frb(sync)]
pub fn build_payload(input: PayloadInput) -> Result<String, String> {
    use cindrly_render::payload::parse;
    let files = input.files_json.as_deref().map(parse).transpose()?;
    let links = input.links_json.as_deref().map(parse).transpose()?;
    let edit_of = input.edit_of_json.as_deref().map(parse).transpose()?;
    let i = cindrly_render::payload::Input {
        text: &input.text,
        files,
        reply_to: input.reply_to.as_deref(),
        thread_id: input.thread_id.as_deref(),
        expires_in: input.expires_in.map(i64::from),
        links,
        edit_of,
        now_ms: input.now_ms,
    };
    cindrly_render::payload::build_payload(&i).map(|v| v.to_string())
}

/// Which format a message's ciphertext is in, without opening it (M4 spec §2.4).
#[frb(sync)]
pub fn classify_ciphertext(text: String) -> CiphertextKind {
    match cindrly_render::classify_ciphertext(&text) {
        cindrly_render::Ciphertext::Known(f) => {
            CiphertextKind { class: CiphertextClass::Known, format: Some(f.into()), prefix: None }
        }
        cindrly_render::Ciphertext::Unknown(p) => {
            CiphertextKind { class: CiphertextClass::Unknown, format: None, prefix: Some(p) }
        }
        cindrly_render::Ciphertext::NotCiphertext => {
            CiphertextKind { class: CiphertextClass::NotCiphertext, format: None, prefix: None }
        }
    }
}

/// What a tap on a link may do (§6.4).
#[frb(sync)]
pub fn safe_link(url: String, ctx: LinkCtx) -> LinkVerdict {
    use cindrly_render::link::Action;
    let v = cindrly_render::link::safe_link(&url, &ctx.origin);
    LinkVerdict {
        action: match v.action {
            Action::Open => LinkAction::Open,
            Action::Confirm => LinkAction::Confirm,
            Action::InApp => LinkAction::InApp,
            Action::Refuse => LinkAction::Refuse,
        },
        url: v.url,
        host_label: v.host_label,
        punycode: v.punycode,
    }
}

/// attachments.js isUploadUrl: `/uploads/<id>[.ext]` on this server only.
#[frb(sync)]
pub fn safe_attachment_url(url: String) -> bool {
    cindrly_crypto::files::is_upload_url(&url)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nodes_come_through() {
        let n = render_markdown(
            "**hi** @me <t:0:R> https://a.org".into(),
            RenderOpts { mention_name: "me".into(), inline: false, everyone: false },
        );
        assert_eq!(n[0].kind, NodeKind::Strong);
        assert_eq!(n[0].children[0].text, "hi");
        assert!(n.iter().any(|x| x.kind == NodeKind::Mention && x.me && x.name.as_deref() == Some("me")));
        assert!(n
            .iter()
            .any(|x| x.kind == NodeKind::Timestamp && x.seconds == Some(0) && x.style.as_deref() == Some("R")));
        assert!(n.iter().any(|x| x.kind == NodeKind::Link && x.url.as_deref() == Some("https://a.org")));
        assert_eq!(classify_ciphertext("zz9:AAAA".into()).class, CiphertextClass::Unknown);
        let p = build_payload(PayloadInput {
            text: "x".into(),
            files_json: None,
            reply_to: None,
            thread_id: None,
            expires_in: None,
            links_json: None,
            edit_of_json: None,
            now_ms: 1.0e12,
        })
        .unwrap();
        let c = clean_payload(
            p,
            PayloadCtx {
                message_id: "m".into(),
                created_at_ms: 1.0e12,
                reply_to: None,
                thread_id: None,
                offered_timers: vec![],
                trusted: true,
            },
        )
        .unwrap();
        assert!(!c.binding_mismatch);
        assert!(c.json.starts_with(r#"{"t":"x","f":[],"b":{"#));
    }
}
