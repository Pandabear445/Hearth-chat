//! jscompat::parse_text, the JSON.parse every decrypted payload goes through: never panics, agrees with serde_json on
//! everything serde_json reads (numbers up to serde_json's own rounding, which can be several units off for long
//! digit strings; this parser rounds correctly, as JSON.parse does), and what it reads prints (stringify) as JSON it reads back the same.
#![no_main]
use cindrly_crypto::jscompat;
use libfuzzer_sys::fuzz_target;
use serde_json::Value;

fn close(a: &Value, b: &Value) -> bool {
    match (a, b) {
        (Value::Number(x), Value::Number(y)) => {
            x == y || {
                let (x, y) = (x.as_f64().unwrap(), y.as_f64().unwrap());
                x == y || ((x - y) / x).abs() < 1e-12
            }
        }
        (Value::Array(x), Value::Array(y)) => x.len() == y.len() && x.iter().zip(y).all(|(a, b)| close(a, b)),
        (Value::Object(x), Value::Object(y)) => {
            x.len() == y.len() && x.iter().zip(y).all(|((ka, a), (kb, b))| ka == kb && close(a, b))
        }
        _ => a == b,
    }
}

fuzz_target!(|data: &[u8]| {
    let Ok(v) = jscompat::parse_text(data) else { return };
    if let Ok(text) = std::str::from_utf8(data) {
        if let Ok(x) = serde_json::from_str::<Value>(text.strip_prefix('\u{feff}').unwrap_or(text)) {
            assert!(close(&v, &x), "{text}");
        }
    }
    let again = jscompat::parse_text(jscompat::stringify(&v).as_bytes()).expect("stringify writes JSON it reads");
    assert_eq!(jscompat::stringify(&again), jscompat::stringify(&v));
});
