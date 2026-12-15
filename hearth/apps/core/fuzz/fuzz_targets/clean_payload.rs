//! clean_payload (package MESSAGES; SHELL phase A stub): never panics on any payload text.
#![no_main]
use cindrly_ffi::api::render::{clean_payload, PayloadCtx};
use libfuzzer_sys::fuzz_target;

fuzz_target!(|text: &str| {
    let ctx = PayloadCtx {
        message_id: "m1".into(),
        created_at_ms: 1_700_000_000_000.0,
        reply_to: None,
        thread_id: None,
        offered_timers: vec![3600, 86400],
        trusted: true,
    };
    let _ = clean_payload(text.to_owned(), ctx);
});
