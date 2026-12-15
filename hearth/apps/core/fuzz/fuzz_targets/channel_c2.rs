//! Channel messages (c2) and channel photo tags (tc1) on any text: decrypt_group, decrypt_group_tag, group_epoch,
//! tag_epoch. Never panics; nothing opens without the group key (AES-GCM).
#![no_main]
use cindrly_crypto::channel::{self, GroupTagPlace};
use libfuzzer_sys::fuzz_target;

include!("common_keys.rs");

fuzz_target!(|data: &[u8]| {
    let t = text(data);
    let raw = [9u8; 32];
    let author = public_b64(3);
    let _ = channel::group_epoch(&t);
    let _ = channel::tag_epoch(&t);
    assert!(channel::decrypt_group(&raw, "c_1", "u_3", &[&author, "junk"], &t).is_err());
    let place = GroupTagPlace { channel_id: "c_1", message_id: "m_1", file_index: 2, tag_id: "t_1", author_id: "u_3" };
    assert!(channel::decrypt_group_tag(&raw, &place, &[&author], &t).is_err());
});
