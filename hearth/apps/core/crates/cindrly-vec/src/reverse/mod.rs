//! The reverse harness (plan section 4.3): Rust makes `n` cases of one format with real randomness (fresh keys, IVs,
//! signatures, ML-KEM m), and apps/vectors/reverse-<area>.mjs opens or verifies every one with the real e2ee.js.
//!   cindrly-vec reverse <area> <n> <out.json>
//! Each area is a module here with `pub fn make(n: usize) -> Vec<Value>`, listed once in AREAS (one line per area;
//! see apps/vectors/README.md).

use serde_json::{json, Value};

mod keys;
mod mlkem;

type Maker = fn(usize) -> Vec<Value>;

/// One line per area (rustfmt::skip keeps it that way, so packages merge cleanly).
#[rustfmt::skip]
const AREAS: &[(&str, Maker)] = &[
    ("dm-identity", crate::dm_identity::make),
    ("mlkem", mlkem::make),
    ("keys", keys::make),
];

pub fn main(args: &[String]) -> i32 {
    let (Some(area), Some(n), Some(out)) = (args.first(), args.get(1).and_then(|n| n.parse().ok()), args.get(2)) else {
        eprintln!("usage: cindrly-vec reverse <area> <n> <out.json>   (areas: {})", names());
        return 2;
    };
    let Some((_, make)) = AREAS.iter().find(|(name, _)| name == area) else {
        eprintln!("cindrly-vec: no reverse maker for area {area:?} (areas: {})", names());
        return 2;
    };
    let cases = make(n);
    let doc = json!({ "area": area, "maker": "cindrly-vec", "cases": cases });
    if let Err(e) = std::fs::write(out, serde_json::to_string(&doc).expect("JSON") + "\n") {
        eprintln!("cindrly-vec: {out}: {e}");
        return 1;
    }
    println!("Rust made {n} {area} cases");
    0
}

fn names() -> String {
    AREAS.iter().map(|(n, _)| *n).collect::<Vec<_>>().join(", ")
}
