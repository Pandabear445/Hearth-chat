//! cindrly-render against the web client's own JavaScript (apps/vectors/out/render.json, made by gen-render.mjs from the
//! real markdown.js, linkpreview.js, attachments.js, disappear.js, binding.js and secure.js's cleanPoll).
use cindrly_crypto::jscompat::{number_to_string, to_number};
use cindrly_render::doc::{render_doc, DocKind};
use cindrly_render::link::{clean_img, clean_links, clean_text, host_label, previewable_url};
use cindrly_render::markdown::{is_jumbo, linked_urls, mentions_user, readable, render, Opts, Readable};
use cindrly_render::payload::{clean_payload, clean_poll, clean_x, deadline, Ctx};
use cindrly_render::web::{dom_html, web_html, Channel, Emoji, Resolve, Role};
use serde_json::Value;

fn vectors() -> Value {
    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../vectors/out/render.json");
    let doc: Value = serde_json::from_str(&std::fs::read_to_string(path).expect("render.json")).expect("json");
    doc["vectors"].clone()
}

struct Stub<'a> {
    v: &'a Value,
}

impl Resolve for Stub<'_> {
    fn emoji(&self, id: &str) -> Option<Emoji> {
        let e = self.v["resolvers"]["emoji"].get(id)?;
        Some(Emoji { url: e["url"].as_str()?.into() })
    }
    fn role(&self, id: &str) -> Option<Role> {
        let r = self.v["resolvers"]["role"].get(id)?;
        Some(Role {
            name: r["name"].as_str()?.into(),
            mine: r.get("mine").and_then(Value::as_bool).unwrap_or(false),
            color: r.get("color").and_then(Value::as_str).filter(|c| !c.is_empty()).map(str::to_string),
        })
    }
    fn channel(&self, id: &str) -> Option<Channel> {
        let c = self.v["resolvers"]["channel"].get(id)?;
        Some(Channel {
            name: c["name"].as_str()?.into(),
            voice: c["type"] == "voice",
            server_id: c.get("serverId").and_then(Value::as_str).map(str::to_string),
        })
    }
    fn stamp(&self, seconds: i64, style: char) -> String {
        let ms = seconds as f64 * 1000.0;
        if style == 'R' {
            let now = self.v["now"].as_f64().unwrap();
            let diff = (ms - now) / 1000.0;
            let units = [
                ("year", 31536000.0),
                ("month", 2592000.0),
                ("week", 604800.0),
                ("day", 86400.0),
                ("hour", 3600.0),
                ("minute", 60.0),
                ("second", 1.0),
            ];
            let (unit, size) = units.iter().find(|(_, n)| diff.abs() >= *n).copied().unwrap_or(("second", 1.0));
            return format!("R[{} {unit}]", number_to_string((diff / size + 0.5).floor()));
        }
        let o = match style {
            't' => "timeStyle=short",
            'T' => "timeStyle=medium",
            'd' => "dateStyle=short",
            'D' => "dateStyle=long",
            'F' => "dateStyle=full,timeStyle=short",
            _ => "dateStyle=long,timeStyle=short",
        };
        format!("D[{o}]{}", number_to_string(ms))
    }
    fn speaker(&self, dom: bool) -> String {
        self.v[if dom { "speakerDom" } else { "speaker" }].as_str().unwrap().into()
    }
}

fn opts(o: &Value) -> Opts {
    Opts {
        mention_name: o["mentionName"].as_str().unwrap().into(),
        inline: o["inline"].as_bool().unwrap(),
        everyone: o["everyone"].as_bool().unwrap(),
    }
}

#[test]
fn render_matches_markdown_js_and_chromium() {
    let v = vectors();
    let stub = Stub { v: &v };
    let all = v["opts"].as_array().unwrap().iter().map(opts).collect::<Vec<_>>();
    let (mut n, mut bad_html, mut bad_dom) = (0, Vec::new(), Vec::new());
    for c in v["render"].as_array().unwrap() {
        let t = c["t"].as_str().unwrap();
        let o = &all[c["o"].as_u64().unwrap() as usize];
        let r = render(t, o);
        if web_html(&r, &stub) != c["html"].as_str().unwrap() {
            bad_html.push((t.to_string(), web_html(&r, &stub), c["html"].clone()));
        }
        if let Some(dom) = c.get("dom").and_then(Value::as_str)
            && dom_html(&r.nodes(), o.inline, &stub) != dom
        {
            bad_dom.push((t.to_string(), dom_html(&r.nodes(), o.inline, &stub), dom.to_string()));
        }
        n += 1;
    }
    for b in bad_html.iter().take(5) {
        eprintln!("HTML {:?}\n  rust: {:?}\n  js:   {}", b.0, b.1, b.2);
    }
    for b in bad_dom.iter().take(5) {
        eprintln!("DOM {:?}\n  rust:     {:?}\n  chromium: {:?}", b.0, b.1, b.2);
    }
    assert!(
        bad_html.is_empty() && bad_dom.is_empty(),
        "{} html and {} dom mismatches of {n}",
        bad_html.len(),
        bad_dom.len()
    );
    assert!(n > 4000);
}

#[test]
fn render_doc_matches() {
    let v = vectors();
    let stub = Stub { v: &v };
    for c in v["docs"].as_array().unwrap() {
        let t = c["t"].as_str().unwrap();
        let mut out = String::new();
        let blocks = render_doc(t);
        for (i, b) in blocks.iter().enumerate() {
            let lines = b.lines.iter().map(|l| web_html(l, &stub)).collect::<Vec<_>>();
            match b.kind {
                DocKind::Paragraph => out.push_str(&format!("<p>{}</p>", lines.join("<br>"))),
                DocKind::Heading(n) => out.push_str(&format!("<h{n}>{}</h{n}>", lines[0])),
                DocKind::ListItem { first } => {
                    if first {
                        out.push_str("<ul>");
                    }
                    out.push_str(&format!("<li>{}</li>", lines[0]));
                    let last = !matches!(blocks.get(i + 1), Some(b) if b.kind == DocKind::ListItem { first: false });
                    if last {
                        out.push_str("</ul>");
                    }
                }
            }
        }
        assert_eq!(out, c["html"].as_str().unwrap(), "renderDoc({t:?})");
    }
}

#[test]
fn text_helpers_match() {
    let v = vectors();
    let stub = Stub { v: &v };
    let strs = |x: &Value| x.as_array().unwrap().iter().map(|s| s.as_str().unwrap().to_string()).collect::<Vec<_>>();
    for c in v["text"].as_array().unwrap() {
        let t = c["t"].as_str().unwrap();
        assert_eq!(is_jumbo(t), c["jumbo"].as_bool().unwrap(), "isJumbo({t:?})");
        assert_eq!(mentions_user(t, "bob"), c["mentions"].as_bool().unwrap(), "mentionsUser({t:?})");
        assert_eq!(linked_urls(t, false), strs(&c["linked"]), "linkedUrls({t:?})");
        assert_eq!(linked_urls(t, true), strs(&c["linkedNoSpoilers"]), "linkedUrls({t:?}, skipSpoilers)");
        let words: String = readable(t)
            .into_iter()
            .map(|r| match r {
                Readable::Text(s) => s,
                Readable::Channel(id) => {
                    stub.channel(&id).map(|c| format!("#{}", c.name)).unwrap_or("#unknown-channel".into())
                }
                Readable::Role(id) => stub.role(&id).map(|r| format!("@{}", r.name)).unwrap_or("@deleted-role".into()),
                Readable::Emoji { name, .. } => format!(":{name}:"),
                Readable::Timestamp { seconds, style, .. } => stub.stamp(seconds, style),
            })
            .collect();
        assert_eq!(words, c["readable"].as_str().unwrap(), "readableText({t:?})");
    }
    for c in v["mentionCases"].as_array().unwrap() {
        let (t, u) = (c["t"].as_str().unwrap(), c["u"].as_str().unwrap());
        assert_eq!(mentions_user(t, u), c["out"].as_bool().unwrap(), "mentionsUser({t:?}, {u:?})");
    }
}

/// JSON values as JavaScript compares them after JSON.parse (1 and 1.0 are the same number).
fn same(a: &Value, b: &Value) -> bool {
    match (a, b) {
        (Value::Number(x), Value::Number(y)) => x.as_f64() == y.as_f64(),
        (Value::Array(x), Value::Array(y)) => x.len() == y.len() && x.iter().zip(y).all(|(a, b)| same(a, b)),
        (Value::Object(x), Value::Object(y)) => {
            x.len() == y.len() && x.iter().zip(y).all(|((ka, va), (kb, vb))| ka == kb && same(va, vb))
        }
        _ => a == b,
    }
}

fn opt(c: &Value, k: &str) -> Option<Value> {
    if c["undef"].as_bool() == Some(true) {
        None
    } else {
        Some(c[k].clone())
    }
}

#[test]
fn link_previews_match() {
    let v = vectors();
    let origin = v["origin"].as_str().unwrap();
    for c in v["urls"].as_array().unwrap() {
        let u = c["url"].as_str().unwrap();
        assert_eq!(previewable_url(u, origin), c["previewable"].as_bool().unwrap(), "previewableUrl({u:?})");
        assert_eq!(host_label(u), c["hostLabel"].as_str().unwrap(), "hostLabel({u:?})");
    }
    for c in v["img"].as_array().unwrap() {
        let i = opt(c, "img");
        assert!(same(&clean_img(i.as_ref()).unwrap_or(Value::Null), &c["out"]), "cleanImg({i:?})");
    }
    for c in v["cleanText"].as_array().unwrap() {
        let s = opt(c, "s");
        let max = c["max"].as_u64().unwrap() as usize;
        assert_eq!(clean_text(s.as_ref(), max), c["out"].as_str().unwrap(), "cleanText({s:?})");
    }
    for c in v["links"].as_array().unwrap() {
        let l = opt(c, "list").unwrap_or(Value::Null);
        let out = clean_links(&l, c["text"].as_str().unwrap(), origin).unwrap_or(Value::Null);
        assert!(same(&out, &c["out"]), "cleanLinks({l})\n rust {out}\n js   {}", c["out"]);
    }
}

#[test]
fn payload_pieces_match() {
    let v = vectors();
    for c in v["timers"].as_array().unwrap() {
        let offered: Vec<i64> = c["offered"]
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|x| x.as_f64())
            .filter(|x| x.fract() == 0.0)
            .map(|x| x as i64)
            .collect();
        let x = opt(c, "x");
        assert_eq!(
            clean_x(x.as_ref(), &offered).map(|x| x as f64),
            c["out"].as_f64(),
            "cleanX({x:?}) with {offered:?}"
        );
    }
    for c in v["deadlines"].as_array().unwrap() {
        let e = to_number(&c["expiresAt"]);
        let created = c["createdAt"].as_f64().unwrap_or(f64::NAN);
        let x = clean_x(Some(&c["x"]), &[]);
        let d = deadline(Some(e).filter(|e| !e.is_nan()), created, x);
        assert_eq!(d, c["out"].as_f64(), "deadline({c})");
    }
    for c in v["polls"].as_array().unwrap() {
        let p = opt(c, "p");
        assert!(same(&clean_poll(p.as_ref()).unwrap_or(Value::Null), &c["out"]), "cleanPoll({p:?})");
    }
    let origin = v["origin"].as_str().unwrap();
    for c in v["opened"].as_array().unwrap() {
        let ctx =
            Ctx { reply_to: None, thread_id: None, created_at_ms: 0.0, offered_timers: &[], trusted: false, origin };
        let got = clean_payload(&c["payload"], &ctx).map(|c| c.value).unwrap_or(Value::Null);
        assert!(same(&got, &c["out"]), "opened {}\n rust {got}\n js   {}", c["payload"], c["out"]);
    }
}
