//! filter_check (package TRUST): never panics, and stays within its budget, on any list JSON or text; the list
//! editor's parse, its "Try it" and the entry check never panic either.
#![no_main]
use cindrly_ffi::api::filter;
use libfuzzer_sys::fuzz_target;

fuzz_target!(|input: (&str, &str)| {
    let _ = filter::filter_check(input.0.to_owned(), input.1.to_owned());
    let _ = filter::filter_try(input.0.split('\n').map(str::to_owned).collect(), input.1.to_owned());
    let _ = filter::filter_parse_list(input.0.to_owned());
    let _ = filter::filter_validate_entry(input.1.to_owned());
});
