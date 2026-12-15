//! push::PushPayload::parse (the app's push reader, PushPayload.java) and parse_apns on any bytes: never panics, and a
//! push that parses always shows as JSON that fits the iOS extension's buffer (PUSH_OUT_MAX) and opens only inside
//! the app.
#![no_main]
use cindrly_crypto::push::{self, PushPayload};
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    let _ = push::parse_apns(data);
    let Some(p) = PushPayload::parse(data) else { return };
    for now in [0, p.at, p.at.saturating_add(60_000), i64::MAX] {
        let shown = p.display(now);
        assert!(shown.url.starts_with('/'));
        let json = shown.to_json();
        assert!(json.len() <= cindrly_ffi::nse::PUSH_OUT_MAX, "{}", json.len());
    }
});
