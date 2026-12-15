# Test vectors: the web client's own code is the reference

Everything in this folder runs the **real** `hearth/public/js/e2ee.js` (and `public/vendor/ml-kem.js`,
`public/js/binding.js`, `public/js/secure.js`) under Node 22. Nothing from those files is copied or changed. The
Rust core (`../core`) must produce and accept exactly what they do (plan section 4, `docs/NATIVE-APPS-PLAN.md`).

```sh
npm ci                 # once
npm run gen            # runs every gen-*.mjs, rewrites out/*.json (commit them)
npm run check          # CI: reruns every generator and fails if any byte differs, or a source hash changed
npm run drift          # only the source-hash part of check (fast; no Argon2)
./reverse.sh 200       # Rust makes 200 cases per format, the real e2ee.js must open/verify every one
./roundtrip.sh 10      # the M0 spike's round trip (fresh random keys, JS -> Rust -> JS)
./keys-diff.sh 500     # M2: the Rust key manager decides as the real secure.js (targeted + 500 random sequences)
```

## The convention every package follows

One **area** per format group (`mlkem`, `envelope`, `dm`, `group`, `media`, `vault`, `safety`, `binding`, ...).
For an area called `<area>`:

| What | Where | Who runs it |
|---|---|---|
| Generator (forward vectors, JS -> Rust) | `vectors/gen-<area>.mjs` | `npm run gen` / `npm run check` (found by name) |
| Vector file (committed) | `vectors/out/<area>.json` | written only by the generator |
| Rust tests that read it | `core/crates/cindrly-crypto/tests/<area>.rs` | `cargo test` |
| Reverse maker (Rust -> JS) | `core/crates/cindrly-vec/src/reverse/<area>.rs`, one line in `reverse/mod.rs` | `cindrly-vec reverse <area> <n> <out.json>` |
| Reverse checker | `vectors/reverse-<area>.mjs <in.json>` | `./reverse.sh [n]` (found by name) |
| Fuzz target | `core/fuzz/fuzz_targets/<area>_*.rs`, one `[[bin]]` in `core/fuzz/Cargo.toml` | `core/fuzz/smoke.sh [seconds]` |

Shared files get **one appended line** per area, never a rewrite, so packages merge cleanly.

### Writing a generator

```js
// vectors/gen-<area>.mjs
import { E, seeded, emit } from './lib/vec.mjs';

const rng = seeded('<area> v1');          // everything random from here on is fixed by this label
const cases = [];
for (let i = 0; i < 8; i++) {
  rng.mark();                             // start recording what e2ee.js draws for this case
  const text = await E.encryptSomething(/* ... */);
  cases.push({ name: `case ${i}`, text, draws: rng.take() });
}
await emit('<area>', { cases, negative: [/* ... */] }, import.meta.url);
```

- `seeded(label)` switches the shim to deterministic mode **before** e2ee.js draws anything:
  - `crypto.getRandomValues` (what e2ee.js `rand()` and noble's ML-KEM use) is a ChaCha20 stream keyed with
    SHA-256 of the label;
  - `crypto.subtle.generateKey` for P-256 (ECDH and ECDSA) and AES makes its keys from that stream, so ephemeral keys
    are fixed too;
  - `crypto.subtle.sign` with ECDSA P-256 is deterministic (RFC 6979, the same as Rust's `p256` signer), so
    signatures are fixed as well. Verifying is the real WebCrypto.
  Every output is therefore byte-for-byte reproducible, and `npm run check` can compare whole files.
- `rng.mark()` / `rng.take()` return what was drawn since the mark, in order: `{ bytes: "<hex>" }` for random bytes
  and `{ p256: { d, spki } }` for a generated key. Put them in the vector so the Rust test can feed the **same**
  randomness (IVs, salts, ephemeral keys, ML-KEM `m`) into its encrypt function and compare bytes.
- Keys made with `rng.p256(...)`, or imported as PKCS#8, are fixed keys you can record in the vector.
- `emit(area, data, import.meta.url)` writes `out/<area>.json`:
  ```json
  { "area": "<area>", "generator": "gen-<area>.mjs", "seed": "<area> v1",
    "sources": { "public/js/e2ee.js": "<sha256>", "public/vendor/ml-kem.js": "<sha256>", ... },
    "vectors": { ...data } }
  ```
  With `--check` it writes nothing: it compares with the committed file and exits 1 with
  `Protocol changed: ...` on any difference.
- Negative vectors go in the same file. Each one says what both sides must do, for example
  `{ "name": "tampered tag", "text": "...", "js": "rejected" }`. The generator **runs the real JS on each negative
  vector and records its verdict** (it never writes a verdict by hand); the Rust test must reach the same one.

### Writing the Rust test

```rust
// core/crates/cindrly-crypto/tests/<area>.rs
mod common;                                  // core/crates/cindrly-crypto/tests/common/mod.rs
#[test]
fn matches_e2ee_js() {
    let v = common::vectors("<area>");      // panics with a clear message if the file is missing
    for c in v["cases"].as_array().unwrap() { /* ... */ }
}
```

`common::vectors(area)` returns the `vectors` object; `common::hex`/`common::b64` decode. Functions that take
caller-chosen randomness (an IV, an ephemeral key, ML-KEM `m`) exist only for these tests: they are behind the
`test-vectors` feature of `cindrly-crypto` (the crate turns it on for its own tests and for `cindrly-vec`), never in
the app's build.

### Writing a reverse check (Rust -> JS)

`cindrly-vec reverse <area> <n> <file>` writes `{ "area": ..., "cases": [ ... ] }` with `n` cases made by Rust with
real randomness (fresh keys, IVs, signatures). `reverse-<area>.mjs <file>` opens/verifies every case with the real
e2ee.js, prints `SUMMARY <area>: <ok>/<n>` and exits 1 on any failure. CI runs 200 cases per area.

## The drift alarm

Every vector file records the SHA-256 of each web-client file that made it. `npm run check` fails with
**"Protocol changed"** when:
- a generator's output is no longer byte-for-byte the committed file (the format changed: update `apps/core` in the
  same PR, then `npm run gen`), or
- a recorded source hash differs from the file today, even if the outputs still match (run `npm run gen` and commit
  the vector files, so the reviewer sees the web client changed).

CI runs it on every change to `hearth/apps/**`, `public/js/e2ee.js`, `secure.js`, `binding.js` or
`public/vendor/ml-kem.js` (`.github/workflows/cindrly-native.yml`, job `core`).

## Files

- `shim.mjs`: loads the real e2ee.js under Node (window.crypto, hash-wasm Argon2) and the seeded mode.
- `lib/vec.mjs`: `seeded`, `emit`, hashes, helpers for generators.
- `lib/rfc6979.mjs`: deterministic ECDSA P-256 used by the seeded `subtle.sign`.
- `run-gens.mjs`: runs every generator (`npm run gen` / `npm run check`); `drift.mjs`: hash check only.
- `gen.mjs`: the M0 generator for `out/kdf.json` (account keys); `gen-<area>.mjs`: one per area.
- `gen-mlkem.mjs` (`out/mlkem.json`, `tests/mlkem.rs`, `reverse-mlkem.mjs`): ML-KEM-768 keygen, encapsulation with
  fixed m, implicit rejection, published-key checks; libcrux and RustCrypto must both match noble.
- `gen-shim.mjs` (`out/shim.json`, `tests/shim.rs`): the seeded signer is RFC 6979, byte for byte what Rust's `p256`
  `SigningKey` makes, so signed formats can be compared whole.
- `selftest.mjs` (`npm run selftest`): the seeded mode is reproducible and its signatures verify.
- `reverse.sh`, `reverse-<area>.mjs`: the reverse harness.
- `roundtrip*.{sh,mjs}`: the M0 spike round trip.
- `keys-diff.mjs`, `keys-diff.sh` (milestone M2; `npm run gen:keys-diff`, `check:keys-diff`, `diff:keys`): the real
  secure.js (with e2ee.js) driven through event sequences against a fake server and fake timers, recording what it
  decides at each event (requests, warnings, key states, ready() results, DM, channel and call verdicts). The
  targeted sequences are committed as `out/keys-diff.json`; `keys-diff.sh N` also makes N seeded random sequences.
  `core/crates/cindrly-keys/tests/diff.rs` replays both against the Rust key manager, event by event.
- `reverse-keys.mjs` (`./reverse.sh N keys`, `npm run reverse:keys`): the M2 exit criterion. Rust rotates a server's
  key after a kick (new epoch, w2 wraps for the remaining members, signed); the real secure.js, as each remaining
  member (the rotator's own copy included), must take the new epoch as the key to write with and open and verify a
  message written with it; it must refuse the same copy offered as another member's or with a wrong key check, and
  the kicked member must have got nothing.
