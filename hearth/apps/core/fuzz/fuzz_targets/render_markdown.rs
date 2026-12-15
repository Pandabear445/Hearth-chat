//! render_markdown (package MESSAGES fills this; SHELL phase A stub): never panics, and every Link node's URL passes
//! the link filter's syntax rule (http or https only).
#![no_main]
use cindrly_ffi::api::render::{render_markdown, Node, NodeKind, RenderOpts};
use libfuzzer_sys::fuzz_target;

fn check(nodes: &[Node]) {
    for n in nodes {
        if n.kind == NodeKind::Link {
            let u = n.url.as_deref().unwrap_or("");
            assert!(u.starts_with("http://") || u.starts_with("https://"), "{u:?}");
        }
        check(&n.children);
    }
}

fuzz_target!(|text: &str| {
    for inline in [false, true] {
        let opts = RenderOpts { mention_name: "me".into(), inline, everyone: false };
        check(&render_markdown(text.to_owned(), opts));
    }
});
