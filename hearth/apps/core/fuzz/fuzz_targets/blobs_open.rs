//! The vault (x1), group and DM backgrounds (lkc1, lkd1) on any text, and the background and message readers
//! (clean_look, binding_of, photo_of) on any JSON. Never panics; nothing opens without the keys.
#![no_main]
use cindrly_crypto::{binding, blobs};
use libfuzzer_sys::fuzz_target;

include!("common_keys.rs");

fuzz_target!(|data: &[u8]| {
    let t = text(data);
    let me = secret(1);
    let key = blobs::vault_key(&me);
    assert!(blobs::open_vault(&key, "saved", "m_1", &t).is_err());
    let g = blobs::GroupLook { raw: &[9u8; 32], server_id: "s_1", version: 1, author_id: "u_3" };
    assert!(blobs::open_group_look(&g, &[&public_b64(3)], &t).is_err());
    let them = public_b64(2);
    let d = blobs::DmLook { me: &me, their_pub: &them, dm_id: "dm_1", version: 1, author_id: "u_2" };
    assert!(blobs::open_dm_look(&d, &t).is_err());
    let _ = blobs::look_epoch(&t);
    if let Ok(v) = cindrly_crypto::jscompat::parse_text(data) {
        let _ = blobs::clean_look(&v);
        let _ = binding::binding_of(&v);
        let _ = binding::photo_of(&v);
    }
});
