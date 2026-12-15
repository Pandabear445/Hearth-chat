//! cindrly-filter against out/filter.json, made by running the real public/js/wordfilter.js (vectors/gen-filter.mjs):
//! every answer must be the same.
use serde_json::{json, Value};

fn vectors() -> Value {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../vectors/out/filter.json");
    let doc: Value = serde_json::from_str(&std::fs::read_to_string(path).expect("vectors/out/filter.json")).unwrap();
    doc["vectors"].clone()
}

fn s(v: &Value) -> &str {
    v.as_str().unwrap()
}

#[test]
fn limits_are_the_web_s() {
    let v = vectors();
    assert_eq!(
        v["limits"],
        json!({ "entries": cindrly_filter::ENTRIES, "length": cindrly_filter::LENGTH,
        "words": cindrly_filter::WORDS, "wildcards": cindrly_filter::WILDCARDS, "letters": cindrly_filter::LETTERS,
        "text": cindrly_filter::TEXT })
    );
    assert_eq!(s(&v["tooCostly"]), cindrly_filter::TOO_COSTLY);
}

#[test]
fn fold_matches() {
    let v = vectors();
    let mut bad = vec![];
    for c in v["fold"].as_array().unwrap() {
        let got = cindrly_filter::fold(s(&c["text"]));
        if got != s(&c["out"]) {
            bad.push(format!("{:?}: want {:?} got {:?}", s(&c["text"]), s(&c["out"]), got));
        }
    }
    assert!(bad.is_empty(), "{} of {}:\n{}", bad.len(), v["fold"].as_array().unwrap().len(), bad.join("\n"));
}

#[test]
fn words_of_matches() {
    let v = vectors();
    let mut bad = vec![];
    for c in v["wordsOf"].as_array().unwrap() {
        let got = json!(cindrly_filter::words_of(s(&c["text"])));
        if got != c["out"] {
            bad.push(format!("{:?}: want {} got {}", s(&c["text"]), c["out"], got));
        }
    }
    assert!(bad.is_empty(), "{}:\n{}", bad.len(), bad.join("\n"));
}

#[test]
fn entries_match() {
    let v = vectors();
    let mut bad = vec![];
    for c in v["parseEntry"].as_array().unwrap() {
        let got = match cindrly_filter::entry_summary(s(&c["entry"])) {
            Ok((text, key)) => json!({ "text": text, "key": key }),
            Err(e) => json!({ "error": e }),
        };
        if got != c["out"] {
            bad.push(format!("{:?}: want {} got {}", s(&c["entry"]), c["out"], got));
        }
    }
    assert!(bad.is_empty(), "{}:\n{}", bad.len(), bad.join("\n"));
}

#[test]
fn lists_match() {
    let v = vectors();
    let mut bad = vec![];
    for c in v["parseList"].as_array().unwrap() {
        let p = cindrly_filter::parse_list_text(s(&c["input"]));
        let errors: Vec<Value> = p.errors.iter().map(|(e, w)| json!({ "entry": e, "error": w })).collect();
        let got = json!({ "entries": p.entries, "errors": errors });
        if got != c["out"] {
            bad.push(format!("{:?}: want {} got {}", s(&c["input"]), c["out"], got));
        }
    }
    assert!(bad.is_empty(), "{}:\n{}", bad.len(), bad.join("\n"));
}

#[test]
fn matches_match() {
    let v = vectors();
    let mut bad = vec![];
    let mut costly = 0;
    for c in v["find"].as_array().unwrap() {
        let list: Vec<String> = c["list"].as_array().unwrap().iter().map(|x| s(x).to_owned()).collect();
        let got = cindrly_filter::Matcher::compile(&list).find(&[s(&c["text"]).to_owned()]);
        if got.as_deref() == Some(cindrly_filter::TOO_COSTLY) {
            costly += 1;
        }
        if json!(got) != c["out"] {
            bad.push(format!("{:?} in {:?}: want {} got {:?}", list, s(&c["text"]), c["out"], got));
        }
    }
    assert!(bad.is_empty(), "{}:\n{}", bad.len(), bad.iter().take(30).cloned().collect::<Vec<_>>().join("\n"));
    assert!(costly >= 1, "the costly case is covered");
}
