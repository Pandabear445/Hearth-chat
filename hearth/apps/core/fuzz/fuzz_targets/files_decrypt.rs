//! Attachments: decrypt_file on any key text and blob, and clean_files / is_upload_url on any JSON. Never panics;
//! nothing decrypts without the key.
#![no_main]
use cindrly_crypto::files;
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    let split = data.first().map_or(0, |b| *b as usize).min(data.len());
    let (k, blob) = data.split_at(split);
    let k = String::from_utf8_lossy(k);
    let _ = files::file_key(&k);
    let _ = files::decrypt_file(&k, blob);
    assert!(files::decrypt_file("QkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkI=", data).is_err());
    let _ = files::is_upload_url(&String::from_utf8_lossy(data));
    if let Ok(v) = cindrly_crypto::jscompat::parse_text(data) {
        for f in files::clean_files(&v) {
            assert!(f.is_object());
        }
    }
});
