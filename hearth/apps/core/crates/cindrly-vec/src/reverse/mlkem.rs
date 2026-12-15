//! ML-KEM-768 made by Rust (libcrux): a fresh random seed, the key pair from it, and an encapsulation with fresh
//! randomness. reverse-mlkem.mjs checks that the web client derives the same public key and fingerprint from the
//! seed, accepts the key, and decapsulates Rust's ciphertext to Rust's shared secret.

use cindrly_crypto::mlkem::{PqKeyPair, SEED_BYTES};
use rand_core::{OsRng, RngCore};
use serde_json::{json, Value};

pub fn make(n: usize) -> Vec<Value> {
    (0..n)
        .map(|_| {
            let mut seed = [0u8; SEED_BYTES];
            OsRng.fill_bytes(&mut seed);
            let kp = PqKeyPair::from_seed(&seed);
            let pk = kp.public_key();
            let (ct, ss) = pk.encapsulate();
            json!({
                "seed": hex::encode(seed),
                "publicKey": pk.to_b64(),
                "fingerprint": pk.fingerprint(),
                "ciphertext": cindrly_crypto::b64(&ct[..]),
                "sharedSecret": hex::encode(&ss[..]),
            })
        })
        .collect()
}
