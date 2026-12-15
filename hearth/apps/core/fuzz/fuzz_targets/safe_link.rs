//! safe_link (package MESSAGES; SHELL phase A stub): never panics, and never opens anything but http(s).
#![no_main]
use cindrly_ffi::api::render::{safe_link, LinkAction, LinkCtx};
use libfuzzer_sys::fuzz_target;

fuzz_target!(|url: &str| {
    let v = safe_link(url.to_owned(), LinkCtx { origin: "https://chat.example".into() });
    if matches!(v.action, LinkAction::Open | LinkAction::Confirm) {
        assert!(v.url.starts_with("http://") || v.url.starts_with("https://"));
    }
});
