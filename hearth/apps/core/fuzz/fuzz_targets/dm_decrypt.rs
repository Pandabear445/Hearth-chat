//! Every DM format on any text, under fixed keys: decrypt_dm (d2, v1), decrypt_d3, decrypt_dm_tag (td1),
//! decrypt_dm_look (lkd1) and the legacy v1 file. Never panics; nothing opens without the keys (AES-GCM).
#![no_main]
use cindrly_crypto::dm::{self, D3Read, DmTagPlace};
use libfuzzer_sys::fuzz_target;
use std::sync::OnceLock;

include!("common_keys.rs");

static PQ: OnceLock<dm::PqKeyPair> = OnceLock::new();

fuzz_target!(|data: &[u8]| {
    let t = text(data);
    let (me, them) = (secret(1), public_b64(2));
    assert!(dm::decrypt_dm(&me, &them, "dm_1", "u_2", &t).is_err());
    let pq = PQ.get_or_init(|| dm::pq_key_pair(&[5u8; 64]));
    let my_pub = public_b64(1);
    let r = D3Read {
        text: &t,
        dm_id: "dm_1",
        author_id: "u_2",
        my_id: "u_1",
        my_secret: &me,
        my_pub_b64: &my_pub,
        my_pq: pq,
        author_pubs: &[&them, "junk"],
    };
    assert!(dm::decrypt_d3(&r).is_err());
    let place = DmTagPlace { dm_id: "dm_1", message_id: "m_1", file_index: 0, tag_id: "t_1", author_id: "u_2" };
    assert!(dm::decrypt_dm_tag(&me, &them, &place, &t).is_err());
    assert!(dm::decrypt_dm_look(&me, &them, "dm_1", 1, "u_2", &t).is_err());
    assert!(dm::decrypt_legacy_dm_file(&me, &them, data).is_err());
    let _ = dm::is_pq_public_key(&t);
});
