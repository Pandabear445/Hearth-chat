//! Shared by the integration tests: the vector fixtures (src/fixtures.rs) and a key manager for a fixture person.
#![allow(dead_code, unused_imports)]

#[path = "../../src/fixtures.rs"]
pub mod fixtures;

use cindrly_keys::own::DeviceAccounts;
use cindrly_keys::records::Json;
use cindrly_keys::KeyManager;
pub use fixtures::{person, vectors, Person};
use serde_json::Value;

/// A signed-in manager for this person (keys proven), with `me` as their record.
pub fn manager_for(p: &Person, me: &Json, pq_seed: bool) -> KeyManager {
    let mut km = KeyManager::new(&p.id, p.secret.clone(), None);
    let mut accounts = DeviceAccounts::default();
    km.adopt_new_signing_key(me, &p.sign_public_key, p.sign_key.clone(), &mut accounts).expect("own keys prove");
    km.set_me(me.clone());
    if pq_seed {
        km.hold_pq_seed(Some(p.pq_seed));
    }
    km
}

pub fn obj(v: &Value) -> Json {
    v.as_object().cloned().unwrap_or_default()
}

pub mod world;
