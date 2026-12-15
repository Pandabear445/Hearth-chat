//! filter_check (package TRUST; SHELL phase A stub): never panics on any list JSON or text.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|input: (&str, &str)| {
    let _ = cindrly_ffi::api::filter::filter_check(input.0.to_owned(), input.1.to_owned());
});
