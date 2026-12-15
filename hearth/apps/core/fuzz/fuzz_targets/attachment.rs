//! safe_attachment_url (attachments.js isUploadUrl): never panics; what it accepts is a path under /uploads/.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|url: &str| {
    if cindrly_ffi::api::render::safe_attachment_url(url.to_owned()) {
        assert!(url.to_ascii_lowercase().starts_with("/uploads/"), "{url:?}");
    }
});
