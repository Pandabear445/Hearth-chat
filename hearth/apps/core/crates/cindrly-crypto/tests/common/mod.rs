//! Shared by the integration tests: reading the vector files the real e2ee.js made (apps/vectors/out/<area>.json,
//! see apps/vectors/README.md). Each tests/<area>.rs starts with `mod common;`.
#![allow(dead_code)]

use serde_json::Value;

/// The whole vector file for an area.
pub fn vector_file(area: &str) -> Value {
    let path =
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../vectors/out").join(format!("{area}.json"));
    let text = std::fs::read_to_string(&path)
        .unwrap_or_else(|e| panic!("{}: {e} (run `npm run gen` in hearth/apps/vectors)", path.display()));
    let v: Value = serde_json::from_str(&text).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
    assert_eq!(v["area"], area, "{} is not the {area} vector file", path.display());
    v
}

/// The `vectors` object of an area's file.
pub fn vectors(area: &str) -> Value {
    vector_file(area)["vectors"].clone()
}

/// A string field, with a clear message if it is missing.
pub fn s<'a>(v: &'a Value, key: &str) -> &'a str {
    v[key].as_str().unwrap_or_else(|| panic!("vector field {key} missing in {v}"))
}

pub fn hex(v: &Value, key: &str) -> Vec<u8> {
    ::hex::decode(s(v, key)).unwrap_or_else(|e| panic!("vector field {key}: {e}"))
}

pub fn b64(v: &Value, key: &str) -> Vec<u8> {
    cindrly_crypto::unb64(s(v, key)).unwrap_or_else(|e| panic!("vector field {key}: {e}"))
}

/// Fixed-size array from a hex field.
pub fn hex_array<const N: usize>(v: &Value, key: &str) -> [u8; N] {
    hex(v, key).try_into().unwrap_or_else(|b: Vec<u8>| panic!("vector field {key}: {} bytes, wanted {N}", b.len()))
}
