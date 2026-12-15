//! group::unwrap_group_key (w1, w2) on any text, as a recipient with an ML-KEM key and as one without: never panics,
//! and nothing opens without the wrapper's signature.
#![no_main]
use cindrly_crypto::group::{self, PqKeyPair, Recipient};
use libfuzzer_sys::fuzz_target;
use std::sync::OnceLock;

include!("common_keys.rs");

static PQ: OnceLock<PqKeyPair> = OnceLock::new();

fuzz_target!(|data: &[u8]| {
    let t = text(data);
    let me = secret(1);
    let my_pub = public_b64(1);
    let pq = PQ.get_or_init(|| PqKeyPair::from_seed(&[5u8; 64]));
    let wrapper = public_b64(3);
    for pq in [Some(pq), None] {
        let r = Recipient { id: "u_1", secret: &me, public_key_b64: &my_pub, pq };
        for epoch in [0, 3, group::MAX_SAFE_INTEGER] {
            assert!(group::unwrap_group_key(&t, "s_1", epoch, &r, "u_3", &[&wrapper, "junk"]).is_err());
        }
    }
    let _ = group::canonical_key(&t);
    let _ = group::PqPublicKey::from_b64(&t);
});
