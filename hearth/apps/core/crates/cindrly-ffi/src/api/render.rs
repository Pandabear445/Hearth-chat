//! cindrly-render as Dart sees it (M4 spec §6.2): markdown to typed nodes (never HTML), the link and attachment URL
//! filters, reader-side payload cleaning and the payload builder. Owned by package MESSAGES.
//!
//! SHELL phase A: these are the final signatures with stub bodies, so the generated Dart API does not change while
//! MESSAGES fills them in. The stubs are on the safe side: text renders as one plain text node, every link is
//! refused, no payload is cleaned or built.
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
    fn text(t: String) -> Node {
        Node {
            kind: NodeKind::Text,
            text: t,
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

const NOT_BUILT: &str = "not built yet";

/// Markdown -> nodes, as public/js/markdown.js render().
#[frb(sync)]
pub fn render_markdown(text: String, opts: RenderOpts) -> Vec<Node> {
    let _ = opts;
    vec![Node::text(text)]
}

/// Longer documents (Terms of Service), as renderDoc().
#[frb(sync)]
pub fn render_doc(text: String) -> Vec<Block> {
    vec![Block { kind: BlockKind::Paragraph, level: 0, nodes: vec![Node::text(text)] }]
}

/// Plain text for previews and notifications, as readableText().
#[frb(sync)]
pub fn readable_tokens(text: String) -> Vec<Token> {
    vec![Token { kind: TokenKind::Text, text, id: None }]
}

#[frb(sync)]
pub fn is_jumbo(text: String) -> bool {
    let _ = text;
    false
}

#[frb(sync)]
pub fn mentions_user(text: String, username: String) -> bool {
    let _ = (text, username);
    false
}

#[frb(sync)]
pub fn linked_urls(text: String, skip_spoilers: bool) -> Vec<String> {
    let _ = (text, skip_spoilers);
    Vec::new()
}

/// What a reader keeps of a decrypted payload (secure.js 974 / 1225).
#[frb(sync)]
pub fn clean_payload(payload_json: String, ctx: PayloadCtx) -> Result<CleanPayload, String> {
    let _ = (payload_json, ctx);
    Err(NOT_BUILT.into())
}

/// The payload for a new message or an edit (binding.js bindNew / bindEdit + the app's fields).
#[frb(sync)]
pub fn build_payload(input: PayloadInput) -> Result<String, String> {
    let _ = input;
    Err(NOT_BUILT.into())
}

/// Which format a message's ciphertext is in, without opening it (M4 spec §2.4).
#[frb(sync)]
pub fn classify_ciphertext(text: String) -> CiphertextKind {
    let _ = text;
    CiphertextKind { class: CiphertextClass::NotCiphertext, format: None, prefix: None }
}

/// What a tap on a link may do (§6.4).
#[frb(sync)]
pub fn safe_link(url: String, ctx: LinkCtx) -> LinkVerdict {
    let _ = ctx;
    LinkVerdict { action: LinkAction::Refuse, url, host_label: String::new(), punycode: None }
}

/// attachments.js isUploadUrl: `/uploads/<id>[.ext]` on this server only.
#[frb(sync)]
pub fn safe_attachment_url(url: String) -> bool {
    cindrly_crypto::files::is_upload_url(&url)
}
