//! The server's "I'm not a robot" proof of work (server/index.js verifyCaptcha), solved as the web client's
//! public/js/captcha-worker.js solves it.
//!
//! `GET /api/captcha?purpose=login|register` hands out `{ salt, difficulty, expires, sig }`. The answer is the smallest
//! whole number `nonce` such that SHA-256 of the text `"<salt>:<nonce>"` starts with at least `difficulty` zero bits;
//! the app sends `{ salt, difficulty, expires, sig, nonce }` back. The server counts zero bits over the whole digest
//! (zeroBits); the web solver looks at the first 32 bits only, which is the same for any difficulty up to 32 (the
//! server allows 18 to 24).
//!
//! The solver here uses every core: the numbers are searched in blocks, each thread taking every n-th number of the
//! block, and the smallest answer in the first block that has one wins. So the answer is always the smallest, the same
//! nonce the web worker finds (the vectors in apps/vectors/out/captcha.json check that against the server's own
//! zeroBits and the worker's solve).

use sha2::{Digest, Sha256};
use std::sync::atomic::{AtomicU64, Ordering};

/// The server's limits (server/index.js CAPTCHA_BASE, CAPTCHA_MAX). A request for more is refused here: it would take
/// minutes, and the server never asks for it.
pub const MIN_DIFFICULTY: u32 = 18;
pub const MAX_DIFFICULTY: u32 = 24;

/// The web worker gives up at 2^31 (captcha-worker.js); so does this. At difficulty 24 the chance of no answer below
/// that is about e^-128.
pub const NONCE_LIMIT: u64 = 1 << 31;

/// server/index.js zeroBits(): the number of leading zero bits of a byte string.
pub fn zero_bits(bytes: &[u8]) -> u32 {
    let mut n = 0;
    for &b in bytes {
        if b == 0 {
            n += 8;
            continue;
        }
        n += b.leading_zeros();
        break;
    }
    n
}

/// SHA-256 of `"<salt>:<nonce>"`, the digest the server checks.
pub fn digest(salt: &str, nonce: u64) -> [u8; 32] {
    let mut h = Sha256::new();
    h.update(salt.as_bytes());
    h.update(b":");
    h.update(nonce.to_string().as_bytes());
    h.finalize().into()
}

/// Whether `nonce` answers the puzzle, exactly as the server decides it (the signature, expiry and reuse checks are
/// the server's own business).
pub fn verify(salt: &str, difficulty: u32, nonce: u64) -> bool {
    zero_bits(&digest(salt, nonce)) >= difficulty
}

/// Why a puzzle was not solved.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SolveError {
    /// The salt is not the 32 lowercase hex characters the server makes (the server would refuse the answer).
    BadSalt,
    /// A difficulty outside what the server ever asks for.
    BadDifficulty,
    /// No answer below [`NONCE_LIMIT`].
    NotFound,
}

impl std::fmt::Display for SolveError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            SolveError::BadSalt => "bad captcha salt",
            SolveError::BadDifficulty => "captcha difficulty out of range",
            SolveError::NotFound => "no captcha answer found",
        })
    }
}

impl std::error::Error for SolveError {}

fn salt_ok(salt: &str) -> bool {
    salt.len() == 32 && salt.bytes().all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
}

/// How many numbers one thread tries per block.
const PER_THREAD: u64 = 1 << 14;

/// Solves a puzzle from the server: the smallest nonce, on `threads` threads (0: one per core).
pub fn solve(salt: &str, difficulty: u32, threads: usize) -> Result<u64, SolveError> {
    if !salt_ok(salt) {
        return Err(SolveError::BadSalt);
    }
    if !(MIN_DIFFICULTY..=MAX_DIFFICULTY).contains(&difficulty) {
        return Err(SolveError::BadDifficulty);
    }
    solve_any(salt, difficulty, threads)
}

/// The same without the server's range checks (for the tests and vectors, which use easier puzzles).
pub fn solve_any(salt: &str, difficulty: u32, threads: usize) -> Result<u64, SolveError> {
    let threads = match threads {
        0 => std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1),
        n => n,
    }
    .clamp(1, 64) as u64;
    let block = PER_THREAD * threads;
    // The smallest answer found so far (u64::MAX: none). A thread goes on to its next block while that block starts
    // below the best answer, so every number below the final answer is tried by the thread it belongs to, however far
    // ahead another thread got.
    let best = AtomicU64::new(u64::MAX);
    std::thread::scope(|s| {
        for t in 0..threads {
            let best = &best;
            s.spawn(move || {
                let mut start = 0u64;
                while start < NONCE_LIMIT && start < best.load(Ordering::Relaxed) {
                    let mut n = start + t;
                    let end = (start + block).min(NONCE_LIMIT);
                    while n < end && n < best.load(Ordering::Relaxed) {
                        if verify(salt, difficulty, n) {
                            best.fetch_min(n, Ordering::Relaxed);
                            break;
                        }
                        n += threads;
                    }
                    start += block;
                }
            });
        }
    });
    match best.into_inner() {
        u64::MAX => Err(SolveError::NotFound),
        n => Ok(n),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn zero_bits_counts_across_bytes() {
        assert_eq!(zero_bits(&[0, 0, 0x80]), 16);
        assert_eq!(zero_bits(&[0, 0x01]), 15);
        assert_eq!(zero_bits(&[0xff]), 0);
        assert_eq!(zero_bits(&[0; 4]), 32);
        assert_eq!(zero_bits(&[]), 0);
    }

    #[test]
    fn solver_finds_the_smallest_on_any_number_of_threads() {
        let salt = "0123456789abcdef0123456789abcdef";
        let one = solve_any(salt, 12, 1).unwrap();
        for t in [2, 3, 7] {
            assert_eq!(solve_any(salt, 12, t).unwrap(), one);
        }
        assert!(verify(salt, 12, one));
        assert!((0..one).all(|n| !verify(salt, 12, n)));
    }

    #[test]
    fn refuses_what_the_server_never_asks() {
        assert_eq!(solve("ABCDEF0123456789abcdef0123456789", 18, 1), Err(SolveError::BadSalt));
        assert_eq!(solve("abc", 18, 1), Err(SolveError::BadSalt));
        assert_eq!(solve("0123456789abcdef0123456789abcdef", 17, 1), Err(SolveError::BadDifficulty));
        assert_eq!(solve("0123456789abcdef0123456789abcdef", 25, 1), Err(SolveError::BadDifficulty));
    }

    /// Vectors from the server's own zeroBits and the web worker's solve (apps/vectors/gen-captcha.mjs).
    #[test]
    fn matches_the_server_and_the_web_worker() {
        let doc = crate::tests::vectors("captcha.json");
        let v = &doc["vectors"];
        let bits = v["zeroBits"].as_array().unwrap();
        assert!(bits.len() >= 200);
        for c in bits {
            let salt = c["salt"].as_str().unwrap();
            let nonce = c["nonce"].as_u64().unwrap();
            assert_eq!(zero_bits(&digest(salt, nonce)) as u64, c["bits"].as_u64().unwrap(), "{salt}:{nonce}");
        }
        let solved = v["solved"].as_array().unwrap();
        assert!(solved.len() >= 20);
        for c in solved {
            let salt = c["salt"].as_str().unwrap();
            let d = c["difficulty"].as_u64().unwrap() as u32;
            assert_eq!(solve_any(salt, d, 4).unwrap(), c["nonce"].as_u64().unwrap(), "{salt} at {d}");
        }
    }
}
