# Cindrly native apps: final plan

Status: final architecture plan, 2026-12-14. Author: lead architect (agent).
Inputs, all in `/tmp/claude-0/s/188327389188/scratchpad/native/`: map-crypto.md, map-features.md, proposal-flutter.md, proposal-rust-native.md, proposal-kmp.md, judgement.md, spike/ (results.log).
Nothing under `hearth/` was changed while making this plan.

---

## 0. Decision

Build **one Flutter app** (Dart, compiled ahead of time to machine code, drawing its own UI with no WebView) for **iPhone, Android, macOS and Windows**. Linux is a free fifth target that agents use for testing. Put **all cryptography and all key-trust decisions in one Rust core** (`cindrly-core`), called from Dart through flutter_rust_bridge. Calls use **flutter_webrtc**, which is Google's libwebrtc, the same engine Chrome uses.

The app bundles all of its own code, so the server no longer serves the JavaScript the client runs. It speaks the existing server API and E2EE formats byte for byte, so web users and app users talk to each other. **The server needs no changes for the MVP.** Two server additions, FCM and VoIP push, are needed before the public Play and iOS 1.0 launches (§9).

**Evidence that the core approach works:** the spike (spike/results.log) built a from-scratch Rust implementation that interoperates with the unmodified `public/js/e2ee.js` in both directions. It covered Argon2id/HKDF account keys, the HQ envelope, ML-KEM-768 from seed, d2, d3, w1, w2, keyCheck and c2. It ran 30 rounds with fresh keys and had 0 failures. Flutter 3.50.3 builds web and native Linux in this container.

Scores from judgement.md (out of 70):

| Option | Total |
|---|---|
| Flutter + Rust core | 54 |
| Rust core + SwiftUI + Compose | 44 |
| Kotlin Multiplatform | 43 |

## 1. Why this architecture

1. **One UI codebase that agents can run and screenshot in the Linux container.** The Linux build runs under Xvfb, and golden tests cover it. The owner has no Mac, and agents do most of the work, so this matters most. iPhone and Mac share the same widget tree, so most of their UI bugs reproduce on Linux.
2. **Crypto lives in one small Rust core, tested against the real JavaScript.** This avoids four separate ports drifting apart. It also avoids two weak options: CryptoKit's ML-KEM, which needs iOS 26 or later, and pure-Dart crypto, which is slow and young.
3. **One calling API on all 4 platforms.** It runs on libwebrtc, which includes echo cancellation, gain control and noise suppression and is proven against browsers.
4. **Cheapest MVP, and the cheapest to keep in step with the web client.** The web client gains features often, and keeping up with it is the biggest long-term cost.
5. **Store fit.** Apple rule 4.2 (minimum functionality) is passed by a native UI, local encrypted storage, push, CallKit and extensions. Rule 2.5.2 (downloaded code) is passed because the app runs no code downloaded from a server.

**Known weakness:** on macOS and Windows, Flutter draws its own controls instead of using the system's. To make up for it, the app uses real system features:
- the native menu bar (PlatformMenuBar)
- a tray icon
- system notifications
- native window frames
- platform keyboard shortcuts
- Cupertino or Material styling chosen per platform

### Ideas adopted from the losing proposals

| Idea | From | Where it lands |
|---|---|---|
| Move the whole secure.js key manager into Rust, including group-key rotation after a kick | rust-native | `cindrly-keys` (M2) |
| Port the markdown and link/attachment URL filters to Rust as security controls | rust-native | `cindrly-render` (M1/M4) |
| Keep the core network-free, with Dart doing all transport | flutter | core design rule |
| Vector generator also stubs `crypto.subtle.generateKey`, because ephemeral keys bypass the RNG | rust-native | `vectors/gen.mjs` (M1) |
| Negative vectors that must fail on both sides: tamper, lower epoch, PQ downgrade, out-of-range ML-KEM key, DER signature, non-canonical SPKI | rust-native | M1 |
| Rust command-line bot plus a Dart headless client against the Dockerized server, so protocol tests do not depend on the UI | rust-native + flutter | `core/crates/cindrly-bot`, `tools/headless` (M3) |
| Reject webrtc-rs | rust-native | §7 |
| M0 spike gate with a written go/no-go | rust-native | M0 |
| Trust-on-first-use plus a safety-number screen in the MVP for the empty trust pins | KMP | M4 |
| Every vector file records the SHA-256 of the e2ee.js that produced it | KMP | M1 |
| Store checklist: Apple UGC rule 1.2, a reviewer demo server, Play data-safety form, delete-account.html | KMP | M7 |
| A written fallback for every top risk | KMP | §12 |
| Keep platform runner code thin, so about 90% is tested on Linux | KMP | design rule |
| Add `apps` to `hearth/.dockerignore` | judge | M0 |

## 2. Repository layout

Everything lives under `hearth/apps/`, for two reasons:
- `_config.yml` keeps `hearth/` off GitHub Pages. A top-level `apps/` folder would be published to the website.
- Tests can reach `../../public/js/*.js` and `../../server` directly.

`hearth/` is also the Docker build context (hearth-image.yml), so **M0 adds `apps` to `hearth/.dockerignore`**.

```
hearth/
  .dockerignore                 + "apps"   (M0)
  apps/
    README.md                   build instructions; what needs CI or a device
    core/                       Rust workspace. No I/O and no async runtime.
      Cargo.toml  Cargo.lock  rust-toolchain.toml (pinned)  deny.toml (cargo-deny)
      crates/
        cindrly-crypto/         primitives and every wire format
          src/kdf.rs            Argon2id+HKDF (auth/wrap v2), PBKDF2 legacy, NFKC
          src/keys.rs           canonical 91-byte SPKI, PKCS#8, HQ\x01 envelope, ML-KEM seed d||z
          src/hybrid.rs         ML-KEM-768 + ECDH combiner (framed transcript salt)
          src/dm.rs             d3, d2 (write+read), v1 (read only)
          src/group.rs          keyCheck, w1, w2 (signed), c2 (signed)
          src/media.rs          tc1/td1, lkc1/lkd1, attachments iv||ct
          src/vault.rs          x1, selfKey / encSignPrivateKey
          src/recovery.rs       base32 recovery code, recoveryWrapKey
          src/safety.rs         safety numbers (SHA-512, 12x5), fingerprints
          src/sign.rs           ECDSA P-256, raw r||s, verify accepts high-S, rejects DER
          src/binding.rs        u/r/th/ts/v/sch fields, padding (256-byte steps; 1 KiB at 4096+)
          src/voice.rs          signed SDP handshakes
          src/push.rs           RFC 8291 aes128gcm decrypt
          src/captcha.rs        proof-of-work solver (multithreaded)
        cindrly-keys/           secure.js trust policy as a pure state machine:
                                (state, event) -> (state', actions). Covers pins, epochs (never lower),
                                held members, own-key proofs, DM-peer record, PQ-upgrade and no-downgrade
                                rules, wrapper signature + key_check checks, and rotate/share decisions
                                after a leave or kick
        cindrly-render/         markdown -> safe AST (no HTML), link scheme/host filter,
                                attachment URL filter, link-preview validation
        cindrly-ffi/            flutter_rust_bridge API (40-60 functions, bytes and plain structs)
                                + small C ABI (cbindgen) for the iOS Notification Service Extension
        cindrly-vec/            CLI: writes Rust-made ciphertexts for the reverse harness
        cindrly-bot/            CLI test bot: REST + Socket.IO client for the E2E protocol tests
      fuzz/                     cargo-fuzz target for every parser
    vectors/                    Node 22. Runs the REAL hearth/public/js files.
      shim.mjs                  window.crypto = webcrypto, seeded ChaCha20 getRandomValues,
                                stubbed subtle.generateKey (fixed key queue), hash-wasm argon2,
                                vendored ml-kem.js
      gen.mjs                   -> vectors/out/*.json (committed). Each file records sha256(e2ee.js,
                                secure.js, binding.js)
      verify.mjs                decrypts/verifies cindrly-vec output with the real e2ee.js
      e2ee-hash.txt             drift alarm pin
    app/                        Flutter project (same bundle/application IDs as today's apps)
      pubspec.yaml  pubspec.lock (exact pins)
      lib/
        main.dart
        core/api/               REST: Bearer token, step-up, device note, captcha, error mapping
        core/realtime/          Socket.IO v4 client (our own; decided in M3, docs/native-design/socketio-decision.md)
        core/sync/              /bootstrap -> DB, reducers for ~75 server events
        core/store/             drift + SQLCipher; secure key store adapters (Keychain/Keystore/DPAPI/libsecret)
        core/crypto/            thin Dart wrappers over the generated bridge
        core/push/              APNs / UnifiedPush (later FCM) registration
        core/calls/             flutter_webrtc, signed SDP, 4 fixed transceivers in web order, TURN
        core/net/               TLS trust-on-first-use SPKI pinning for self-signed servers
        features/{auth,servers,channels,dms,messages,composer,attachments,calls,
                  friends,profile,settings,safety,moderation}/
        ui/                     theme tokens copied from the web CSS variables; adaptive widgets
      rust_builder/             cargokit glue (generated)
      ios/       Runner + NotificationService (reused HearthKit Swift) + ShareExtension (reused)
      android/   reused Java: push receiver, notification channels, CallService, invite/share links
      macos/ windows/ linux/
      test/  integration_test/  goldens/
    tools/headless/             Dart CLI over lib/core (no Flutter UI) for E2E
.github/workflows/cindrly-native.yml   new (repository root, next to hearth-apps.yml)
```

**Code reused from today's shells:**
- iOS HearthKit: WebPushDecrypt, PushPayload/Policy, CertPin, InviteLinks, ShareLinks, plus the NotificationService and ShareExtension targets.
- Android Java: the push receiver, notification channels, CallService, and invite/share links.
- Desktop: the Ed25519 update-signature logic from `desktop/update-verify.js`.

**The Rust/Dart split:**
- **Rust:** everything whose bytes or decisions must match the web client, and every security filter.
- **Dart:** networking, state, storage, UI, calls and platform plugins.

The bridge surface is kept small on purpose. If flutter_rust_bridge is ever abandoned, moving to cbindgen plus `dart:ffi` takes a few days, not a rewrite.

**Crate choices:**
- RustCrypto: `argon2`, `hkdf`, `sha2`, `hmac`, `pbkdf2`, `aes-gcm`, and `p256` with the `ecdh`, `ecdsa` and `pkcs8` features.
- Also `unicode-normalization`, `data-encoding` and `zeroize`.
- ML-KEM: **libcrux-ml-kem** (formally verified) is the primary implementation. RustCrypto `ml-kem` is run in tests as a cross-check.
- The FIPS 203 modulus check is done explicitly, as e2ee.js:310-316 does.
- The spike used p256 0.13 and ml-kem 0.2.3. M0 pins the final versions.

## 3. MVP scope per platform, and what is deferred

### Common to all four (the MVP)

**Accounts**
- Server picker, with TOFU certificate pinning for self-signed servers.
- Register and sign in:
  - Argon2id key derivation, and the PBKDF2 upgrade for old accounts.
  - Proof-of-work captcha, including the `captcha_harder` retry.
  - 2FA prompt and step-up for sensitive actions.
  - Device note.
- Multiple accounts.
- Sign out, and the session-revoked rules.
- Account deletion, using the existing delete-account flow.

**Lists, sync and messaging**
- `/bootstrap` sync into an encrypted local database.
- Lists of servers, channels, DMs and group chats.
- Join by invite, friends, blocking.
- Message history, send, edit and delete:
  - c2 channel messages, d3 DMs (d2 as fallback), group chats.
  - Replies, reactions, typing indicator.
  - Safe markdown and links.
  - Attachments: simple and resumable upload, image resize, EXIF stripping.
- Unread state and notification levels, synced with the server.
- Disappearing-message deadlines honoured. Scheduled and other messages written by web users display correctly.

**Encryption and trust**
- The full key manager:
  - group-key rotation and sharing after a leave or kick, done by the app itself;
  - epochs, pins, held members.
- Trust-on-first-use, plus a safety-number screen with "verify" and "key changed" warnings.

**Calls and app-store requirements**
- Voice and video calls in channels and DMs, interoperating with browsers.
- Presence and status, basic profile.
- Report and block, a content filter and accepted terms (required by Apple and Google).
- "This message needs a newer app" placeholder for unknown formats. The app never guesses at them.

### Per platform

| Platform | Push / background | Calls | Extras |
|---|---|---|---|
| iPhone (iOS 17+) | APNs, decrypted on the device by the reused NotificationService extension through the shared Keychain group. Foreground socket only. | CallKit UI while the app is in the foreground or background. Killed-app ringing comes with PushKit, which is server work before iOS 1.0. | Share extension (reused). Screen share deferred. |
| Android (8.0+) | UnifiedPush/ntfy (the server supports it today). FCM is server work before the public Play launch. | Foreground service CallService plus a full-screen incoming-call intent. | Share target. Screen share (MediaProjection) late MVP or P3. |
| macOS (14+) | Socket kept open while running, local notifications, menu bar icon. | Yes, including **screen share** (ScreenCaptureKit through flutter_webrtc). | Native menu bar, Sparkle auto-update, notarized DMG. |
| Windows (10 1809+) | Tray process keeps the socket open, toast notifications, optional start at login. | Yes, including **screen share** (Windows Graphics Capture). | WinSparkle auto-update, signed installer. |

### Deferred (parity waves after the MVP)

| Wave | Contents |
|---|---|
| P1 | Threads panel, pins, polls (read-only in v1, then vote/create), scheduled messages, search, saved messages |
| P2 | Roles and moderation tools, events, feeds, most settings, word filter, chat backgrounds |
| P3 | FCM (with server work) and PushKit if not already done before launch, mobile screen share (ReplayKit and MediaProjection), trust-pin sync between a user's own devices through the x1 vault (a protocol change, so web adopts it too), `/bootstrap` delta sync |
| P4 | GIFs, photo panel and tags, soundboard, watch-together, reels, Recall, TikTok/Instagram embeds. The last four run in a **sandboxed WebView for third-party content only**; the app UI never uses one. Also the bots and webhooks UI. |

**Web-only, permanently:**
- The instance admin panel (about 90 `/admin` routes).
- Stripe supporter badges and paid memberships. They clash with App Store and Play payment rules, so the store builds hide them.

## 4. How interop and security are verified

The rule throughout: **no weakening of E2EE**. The app implements every check that the web client's key manager does, and no fallback ever sends plaintext or downgrades.

1. **Forward vectors (JS to Rust)**
   - `vectors/gen.mjs` runs the real e2ee.js, secure.js and binding.js under Node with:
     - a seeded random generator;
     - stubbed `generateKey`;
     - fixed PKCS#8 keys.
   - It covers all 11 format groups in map-crypto §13, plus padding edge cases (n = 255, 256, 4095, 4096 and others).
   - Deterministic outputs must match **byte for byte**: the KDFs, keyCheck, the combiner, ML-KEM keygen and encapsulation with fixed `m`, padding, safety numbers, and AES-GCM with a fixed IV.
   - Randomized outputs must decrypt and verify.
2. **Negative vectors.** These must be rejected identically by JS and Rust:
   - tampered tag or ciphertext;
   - lower epoch;
   - PQ downgrade (d2 where d3 is required, w1 where w2 is required);
   - ML-KEM public key out of range;
   - DER signature;
   - non-canonical SPKI;
   - a d3 moved to another DM id;
   - a w2 under the wrong epoch.

   High-S signatures must be **accepted**.
3. **Reverse harness (Rust to JS).** `cindrly-vec` produces 200 random cases per writable format, and `verify.mjs` opens them with the real e2ee.js. Random signatures and ephemeral keys make this the only real proof.
4. **Two ML-KEM implementations.** libcrux and RustCrypto must agree with each other and with noble 0.7.1.
5. **Drift alarm.** Any PR that touches `public/js/e2ee.js`, `secure.js` or `binding.js` reruns the generator. A changed hash or changed output fails CI with "protocol changed: update cindrly-core in the same PR".
6. **Key-manager tests.** Ports of `test/crypto-hardening.test.js`, `pq-crypto.test.js`, `keys-*.test.js` and `message-binding.test.js` run against `cindrly-keys`.
7. **End-to-end tests against the real server** (local `node server`, or the Docker image).
   - Participants:
     - the web client in Playwright/Chromium;
     - `tools/headless` (the Dart core with Rust over FFI);
     - `cindrly-bot`.
   - Scenarios:
     - register and log in, including Argon2, the PBKDF2 upgrade, captcha and 2FA;
     - a DM that becomes d3;
     - c2 in a channel;
     - **a kick with the key rotation done by the native side**, which the web side then reads;
     - attachments in both directions;
     - edit, delete, disappearing and scheduled messages;
     - signed-SDP call setup with media flowing between Chromium (fake devices) and the Linux app.
8. **Fuzzing.** Every parser has a cargo-fuzz target: 10-minute smoke runs per PR, longer nightly runs.
9. **Supply chain.**
   - `cargo-deny` and `cargo audit` checks.
   - `pubspec.lock` and `Cargo.lock` committed with exact versions.
   - GitHub Actions pinned to commit SHAs.
   - Signing only in the protected `production` environment, the same rules as hearth-apps.yml.
10. **Key storage.**
    - Every secret is sealed under a random device key held by the OS:
      - iOS/macOS Keychain, `AfterFirstUnlockThisDeviceOnly`, with an access group shared with the NotificationService extension;
      - Android Keystore (StrongBox when available), excluded from backups;
      - Windows DPAPI through our own small wrapper;
      - Linux libsecret.
    - The secrets sealed this way:
      - the session token;
      - the identity private key and ML-KEM seed;
      - the signing key;
      - the push keys;
      - the database key.
    - Messages, group keys and trust pins go in SQLCipher.
    - The password and wrapKey are never stored.
11. **Security review gate.** Before M7, a separate agent reviews the Rust core and key manager against the web client's code, line by line. Its written findings must be closed or accepted by the owner. An external human audit is recommended before a wide public launch (cost in §10).

**Known gap, stated plainly.** A new app install starts with empty trust pins, the same as a new browser. The MVP handles this with trust-on-first-use plus safety numbers and key-change warnings. Syncing pins between a user's devices comes in P3.

## 5. Coexistence with the web app and the current shells

- **The web app is unchanged and remains the main client.** The server needs no changes for the MVP, and web users see app users as ordinary users.
- **During M0–M6 the old shells stay** (Electron in `hearth/desktop`, Capacitor in `hearth/mobile`) and hearth-apps.yml keeps building them. The new app ships under a separate beta name and track:
  - TestFlight internal group;
  - Play internal testing;
  - a separate "Cindrly Beta" DMG/installer.
- **The switch happens at M7.** The native app takes over the **same bundle and application IDs and the same signing keys**: iOS `app.hearth.mobile`, the existing Android applicationId and keystore, and the existing Mac and Windows identities.
  - Existing installs update in place through the stores.
  - On desktop, the last Electron update installs the native app.
  - The old shells keep their WebView data, which the new app cannot read. Users sign in once with their password, and their keys are unwrapped from the server envelope as on any new device. The app explains this with a one-time "welcome to the new app" screen, which also covers the fresh trust pins.
- **After M7**, hearth-apps.yml jobs for the shells are retired, and `hearth/desktop` and `hearth/mobile` are archived (moved, not deleted) once the owner agrees. The web download page lists the native installers.
- **Protocol rule from M1 on:** any change to the E2EE or socket protocol lands in the web client and in `apps/core` in the same PR. The drift alarm enforces this.

## 6. Milestones (agent-days, owner actions, exit criteria)

An agent-day is one agent working one day, including tests and CI fixes, plus a second-agent review pass.

**Totals:**
- MVP budget: **90–120 agent-days**. This is deliberately above the Flutter proposal's 70–98. M4 (chat UI) and M6 (calls) are the most likely to overrun.
- Parity: another **120–160**.

**Ordering:**
- M0 → M1 → (M2 ∥ M3) → M4 → M5 → M6 → M7.
- With 1–2 agents in parallel, the MVP takes about **4–6 calendar months**. The owner's review and testing time is the bottleneck.

| # | Milestone | Agent-days | Exit criteria | Owner must |
|---|---|---|---|---|
| M0 | Skeleton + **go/no-go spike** | 6–8 | `hearth/.dockerignore` excludes `apps`. One workflow produces unsigned builds for Android, iOS simulator, macOS, Windows and Linux, and a Rust call works on each. flutter_webrtc on Windows does a call and screen share against Chromium. SQLCipher opens on all 4. The iOS notification extension stays under its memory limit with the Rust core linked. Exact versions of Flutter, flutter_callkit_incoming and the other plugins are pinned, and every plugin supports SwiftPM. Written go/no-go. | Allow `dl.google.com` (and the redirect from maven.google.com) in the cloud environment for Android builds, or accept Android builds on CI only. Approve the new workflow file. Answer the decisions in §11. |
| M1 | Crypto core + vectors | 12–15 | Every vector group passes byte for byte. The reverse harness passes 200 cases per format. Negative vectors are rejected on both sides. libcrux and RustCrypto ML-KEM agree. Fuzzers run 10 minutes without a crash. Drift alarm wired. | Nothing beyond reviewing the PR. |
| M2 | Key manager (`cindrly-keys`) | 8–11 | Ported secure.js test suites pass. In E2E, a rotation the native app makes after a kick is accepted by the web client. | Review the security notes. |
| M3 | Protocol + sync | 11–14 | `tools/headless` and `cindrly-bot` handle sign-up, login (Argon2, PBKDF2 upgrade, captcha, 2FA) and step-up. They exchange d3 and c2 with the real web client in CI. Socket.IO reconnect and session rules are tested. Decision recorded: our own Socket.IO client or socket_io_client. | Nothing. |
| M4 | Chat UI MVP | 22–30 | Every MVP screen has golden tests on Linux, plus safety numbers and the TOFU warning. The owner uses the Linux or Windows build daily against the real server. An internal Android build is on the owner's phone. | **Daily use and feedback** (about 30 min a day). Install the internal Android build. Enroll in Apple Developer if not already enrolled. |
| M5 | Push + background | 7–10 | A locked iPhone shows a decrypted DM preview. Android with ntfy does the same. The desktop tray shows notifications with the window closed. Resume refetches `/bootstrap` correctly. | Test on a real iPhone (TestFlight internal) and an Android phone. Confirm the server's APNs key and `PUSH_HOSTS`. |
| M6 | Calls | 12–16 | 1:1 and channel calls between the web client and the app on all 4 platforms. Desktop screen share is visible in the browser. Android rings in the background. iOS uses CallKit in the foreground and background. The CI interop test with Chromium passes. | **Real-device call testing**: Bluetooth, speaker, network switching, a second person. About 3–5 sessions. |
| M7 | Hardening + store release | 8–12 | Security review gate closed. Accessibility pass. Signed builds on all 4: TestFlight external beta, Play closed testing, notarized DMG, signed Windows installer, and Mac App Store and Microsoft Store submissions (§11). Old shells upgrade in place. Store listings, privacy labels, data-safety form and export-compliance answers done. Demo server for reviewers. | Apple, Google and Microsoft accounts plus certificates (§8). Fill in and sign the store forms. Answer App Review. Provide demo credentials. Approve the production-environment signing runs. |
| Pre-launch server work | FCM sender + `type:'fcm'` subscription; APNs VoIP topic for PushKit | 4–6 | Play users without a UnifiedPush distributor get notifications. A killed iPhone app rings. | Create the Firebase project and service account. Enable VoIP push for the bundle ID. |
| **MVP total** | | **~90–120** | Public 1.0 on all 4 | Roughly 20–30 owner-days spread over the MVP |
| P1–P4 | Parity waves (§3) | +120–160 | Feature parity, except admin and payments | Ongoing testing and store updates |

**M1 status (2026-12-15):** in review on `claude/exciting-mendel-5c0wen`. Review fixes landed:
- One JSON.parse-compatible payload parser for every format (`jscompat::parse_text`): lone surrogates, out-of-range numbers, deep nesting and a leading BOM open as on the web. Base64 is read as `atob` reads it, and unsigned formats ignore extra parts as e2ee.js does.
- Channel photo tags (tc1) and the voice SDP signing text are implemented, with vectors and a reverse harness.
- libcrux is the only ML-KEM the app runs. RustCrypto ml-kem is a test cross-check only.
- 14 fuzz targets cover every hostile-input parser and the iOS extension's C ABI, which now has a guaranteed output size (`CINDRLY_PUSH_OUT_MAX`).
- The drift alarm also hashes the server's `pushBody`/`apnsBody`, its Web Push libraries and HearthKit's push reader.
- Open: the fuzzers run for 1 minute per target in CI (14 minutes in total), not 10 minutes each.

**M2 status (2026-12-15):** built on `claude/native-m2`, not yet reviewed. `hearth/apps/core/crates/cindrly-keys` is secure.js's trust policy as a state machine without I/O: the app gives it events (records, key states, answers to its requests, timers) and carries out the actions it returns. Its state is serde JSON with a schema version, and it holds no secrets.
- `POLICY.md` in the crate lists every decision branch of secure.js with its line numbers, the Rust that implements it and the tests that cover it. It ends with what isn't covered and why.
- Differential tests against the real secure.js in Node (`apps/vectors/keys-diff.mjs`, replayed by `tests/diff.rs`): 25 targeted sequences (344 events) and 500 seeded random ones (12 336 events) decide the same, event by event. They now include pushes about your own account, restarts, invalid key epochs and legacy posts. CI runs `./keys-diff.sh 500` in the core job.
- 42 tests ported from call-handshake, crypto-hardening, keys-reset-hardening, join-history, pq-keys and keys-lead. The server-side halves of those tests stay in the JS suite.
- Exit criterion, without a browser: `reverse-keys.mjs` (the keys area of `reverse.sh`). Rust rotates after a kick (new epoch, w2 wraps for the remaining members, signed). The real secure.js, running as each remaining member, takes the key and verifies a message written with it. It also refuses the misuses tested there.
- FFI: `cindrly-ffi/src/api/keys.rs` is an opaque `KeyStore` that takes and returns JSON and bytes. Its Dart bindings were generated at the M2+M3 integration, so CI's drift check covers it.
- Review fixes (on `claude/exciting-mendel-5c0wen`):
  - A push about your own account never sets your keys (`own_update`, POLICY A-5).
  - A key epoch that is not a positive safe integer is never treated as "no key yet" (F-1, F-18).
  - A rotation never replaces an epoch already held (I-9).
  - Group keys are session-only and never stored. A stored state without its schema, or without any trust record, is refused.
  - A bot's post from an author not loaded looks the author up first (K-7).
  - ready()'s loop and the job loop are in the crate (`run.rs`: `ReadyRun`, `JobRun`) and exposed through the FFI (`ready_next`, `ready_rotated`, `ready_wait_for_state`, `own_update`), so the app no longer reimplements them.
- Still open for the E2E exit criterion: the real browser client, with IndexedDB and several tabs, and the real server, with its socket pushes, key-lead choice, rate limits and `keys/self` checks. The Flutter app has to wire `KeyStore` into its event loop: timers, refetches and ready()'s retries. Photo tags and chat backgrounds (POLICY K-5/K-6) are not built yet.

**M3 status (2026-12-15):** built on `claude/native-m3`; the exit criteria pass locally against the real server and the
real web client.
- `core/crates/cindrly-bot` (Rust) and `tools/headless` (Dart over the app's `lib/core`, same generated bridge, no
  Flutter UI) speak one JSON-lines command set. They cover sign-up with the robot check, Argon2id sign-in, the
  PBKDF2 → Argon2id upgrade, enabling 2FA, sign-in with need_2fa and then a TOTP code, step-up with and without a
  code, and the account's own signing and post-quantum keys.
- `tools/interop/interop.mjs` (CI job `interop`) starts the server on a temporary database and a port in 47000–48999.
  It runs the web client in Chromium. Both clients join the web user's server, take its w2 key, and exchange c2 and
  d3 in both directions. Each side decrypts and verifies: the web shows no warning flag, and the native side checks
  the signature and binding. Then the session rules run against the real server: a server drop after `flood` comes
  back by itself, and a revoked session signs the device out.
- The robot-check solver is `cindrly-crypto/src/captcha.rs`. Its vectors (`vectors/out/captcha.json`) are checked
  with the server's own `verifyCaptcha`, run unchanged from `server/index.js`.
- App `lib/core`:
  - `api`: Bearer token, error mapping, robot check with the captcha_harder retry, device note, step-up.
  - `realtime`: our own Socket.IO v4 client with conn.js's rules.
  - `store`: drift over SQLCipher; `SecureStore` with an in-memory implementation.
  - `sync`: /bootstrap and 21 reducers.
  - `account`: the flows.
  - `trust`: `TrustPolicy`; at the M2+M3 integration `Account` uses `KeysTrustPolicy` (cindrly-keys' `KeyStore`), and
    the pure-Dart TOFU policy stays for tests without the Rust library.
- Unit tests cover the reconnect and session rules: token expiry, re-auth with a rotated token, session:revoked,
  flood, rate-limit and maintenance backoff, and ping timeout.
- Socket.IO decision: **our own client** ([socketio-decision.md](native-design/socketio-decision.md)). With
  socket_io_client 3.1.6, a server-side disconnect throws an uncaught error. The package also does not reconnect after
  `io server disconnect`.
- Server events: 86 in total. 21 are handled, 7 are connection-level, and 58 are deferred, each with its milestone
  ([server-events.md](native-design/server-events.md), kept in step by a test).
- Review fixes (on `claude/exciting-mendel-5c0wen`):
  - Sync applies events, bootstraps and reconnect resyncs one at a time, in arrival order. Deleted ids stay deleted for the session, and an older edit never replaces a newer one.
  - `server:update` keeps the key epoch and replaces the member list from `memberIds`. The display name is read from `profile`.
  - Every reconnect fetches `/bootstrap` again, as app.js does.
  - Logout, and a sign-out by the server, wipe the secure store (all but the database key) and the database.
  - Password keys are derived for each step-up or 2FA change from the typed password, never kept.
  - Both clients upgrade a seedless (PQ-less) envelope at sign-in (ensurePqKey's password branch).
  - A 401 on a sign-in route means a wrong password, not a lost session.
  - The socket send buffer is capped, typing is not queued while offline, and a timed-out ack is never sent late. The bot also holds emits until the connection is up.
  - Cleartext servers are refused unless they are loopback.
  - The interop now covers:
    - a seedless PBKDF2 account behind 2FA, upgraded at sign-in and given its post-quantum key;
    - the wipe on sign-out;
    - the reload of missed changes after a reconnect;
    - reason `revoked` from `DELETE /me/sessions/:id`, in place of a database edit.
- Open: the platform secure-store adapters (Keychain, Keystore, DPAPI, libsecret) and TLS pinning come with the UI in
  M4.
- M2+M3 integration: `KeysTrustPolicy` covers pins and key-change warnings (tested in `tools/headless/test/trust_test.dart`).
  Still open: storing `KeyStore.exportState()` across restarts, and handing key states, rotations and call checks to
  the `KeyStore` instead of `Account.takeKeyState`.
- M4 SHELL (docs/native-design/m4-ui-spec.md §8.1) is built:
  - the shells for desktop, tablet and phone, routing (`NavController`), theme tokens dark and light, bundled fonts;
  - the state layer: `SessionManager` with up to five accounts, `AppSession` per account, the contracts and registries
    LISTS, MESSAGES and TRUST fill (`lib/app/contracts/`), their `register*` stubs and placeholder panes;
  - the account screens A1–A10, A12 and A14: server picker, TOFU certificate pinning (SPKI hashed in Rust), sign-up
    and sign-in with the robot check, 2FA, step-up, the account switcher, sign-out and the revoked-session page;
  - the title bar drawn by the app on Windows and Linux (macOS keeps its own), the settings skeleton, schema v2;
  - goldens on Linux and widget tests for each screen, and `tools/interop/app-flow.mjs` (CI job `app-flow`): the real
    app signs up, signs out and signs in again against the real server.
  Not verified here: the Windows and macOS runner code (no machine to build on); CI builds both.
- M4 LISTS, MESSAGES and TRUST are built and merged (status, gaps and requests in
  `docs/native-design/m4-status-{lists,messages,trust}.md`). The integrated flow test (sign up, join by invite,
  friend request, send/receive/react/edit/delete, KeyRunner, sealed word filter, safety number, block, report, sign
  out, sign in) passes against the real server. Fixed while integrating: the auth screen closing during
  `completeSignIn` logged out the new session (the flow test's intermittent "session already closed"); toasts had no
  Overlay for their tooltip; trust and block watches threw after sign-out. CI uploads unsigned test builds: Linux
  tar.gz, Windows zip, macOS .app zip, Android debug APK, iOS simulator app.
- M4 review fixes (a 26-point review of the integrated app):
  - trust: "Numbers match" trusts only the keys that were on screen (Rust `accept_shown`; keys that moved meanwhile are
    refused with a new comparison); a refused stored trust state shows a reset notice instead of passing silently;
  - safety and privacy: link cards show the real host; JPEG metadata is stripped past the first scan and GIF comments
    dropped; files are typed by their bytes, not their extension (HEIC/AVIF/TIFF warn that they keep metadata);
    attachments live in the account's folder and go with it; disappeared files leave every cache; Android has
    FLAG_SECURE and no backups, iOS covers the app switcher; deleting an account also wipes this device;
  - shell: one system Back handler; overlays take focus and hide what is under them from screen readers; every
    labelled button has a tap action; no title bar in fullscreen; phone Back is an edge swipe, swipe left opens
    members;
  - messages: read only while the window is focused and the newest message is on screen; unread counts follow the
    web's rules; a lost connection mid-upload queues again; uploads show progress and can be cancelled; text typed
    while files stage stays; a channel without Send messages says why; the unread bar counts and marks the whole
    conversation read; Jump to present adds no Back step; large text no longer overflows the header or reply line;
  - goldens added for L8, M7, M13, S7, A13, the message list's empty, error and offline states, and the iPad-upright
    (820x1180) and phone-sideways (844x390) sizes.
  Left for later (minor): an anchored window still reads the whole stored conversation and the unanchored one only
  grows; the conversation header menu has no notification levels yet (the list menus do); the §3.2 keyboard
  shortcuts beyond Ctrl/Cmd+, and Escape.

## 7. Calls

- **Library:** flutter_webrtc (libwebrtc), with exact versions pinned. **webrtc-rs is rejected**: it has no echo cancellation, gain control or noise suppression, and risks browser incompatibility.
- **Signalling:** the same `voice:*` and `call:*` socket events as the web client.
  - Rust signs and verifies every SDP offer and answer.
  - The 4 fixed transceivers are created in the web client's order. The soundboard lane comes in P4.
  - TURN credentials come from the server.
- **Ringing:**
  - Android: CallService plus a full-screen intent.
  - iOS: flutter_callkit_incoming. PushKit is needed before 1.0. Fallback: our own small Swift CallKit plugin.
- **Screen share:**
  - Desktop in the MVP.
  - Android (MediaProjection) and iOS (ReplayKit Broadcast Upload Extension, 4–6 agent-days plus device testing) in P3.

## 8. Distribution

| Platform | Channel | Signing / requirements | Notes |
|---|---|---|---|
| iPhone | TestFlight (internal from M5, external at M7), then the App Store | Apple Developer Program. The existing ASC API key in GitHub secrets is used by fastlane on the macos-26 runners. Bundle ID `app.hearth.mobile`, plus app groups and Keychain sharing for the extension. | Built without a Mac. Push works only in builds signed by the publisher. Self-hosters who want push must sign their own build; documented. |
| Android | Play internal → closed → production. Also a signed APK on the server's `/download` and GitHub releases for UnifiedPush users. | Existing upload keystore and Play App Signing. | Play requires a data-safety form, justification for each foreground-service type plus a demo video, and an account-deletion URL (existing delete-account.html). |
| macOS | **Notarized DMG** (Developer ID) with Sparkle auto-update, **and the Mac App Store** (decided, §11). | Developer ID Application certificate (.p12) as a new GitHub secret. Notarization through `notarytool` with the ASC key. Sparkle uses Ed25519 (re-encode the existing update key). The store build needs Apple Distribution and Mac Installer Distribution certificates and a provisioning profile. | Both channels ship the same sandboxed app; only the store build leaves out Sparkle (§11). |
| Windows | **Signed installer** (Inno Setup .exe) with WinSparkle auto-update, **and the Microsoft Store** (MSIX, decided, §11). | Existing Azure Artifact Signing / SignPath steps in hearth-apps.yml. The Store signs the MSIX itself. | SmartScreen trust builds up over time on the signing identity. The Store listing removes that friction. |

**CI:** a new `cindrly-native.yml` with these jobs:
- `core` (ubuntu)
- `dart` (ubuntu)
- `android` (ubuntu, with emulator tests on its KVM)
- `ios`, `macos` (macos-26)
- `windows` (windows-latest)
- `release`

It follows the same rules as hearth-apps.yml:
- actions pinned to commit SHAs;
- read-only tokens;
- signing only in the `production` environment, on `app-v*` tags or the default branch;
- path filters, so the slow iOS jobs (20–30 minutes) run only when needed.

## 9. Server work

None is needed for the MVP betas. Needed before public launch:

| Item | Why | Agent-days |
|---|---|---|
| FCM HTTP v1 sender + `type:'fcm'` subscription, sending the same aes128gcm blob | Most Play users have no UnifiedPush distributor | 2–3 |
| APNs `voip` topic (PushKit) | Lets an iPhone ring when the app is closed; Apple requires CallKit to be used with it | 1–2 |
| Optional: `/bootstrap?since=` delta sync | Reconnecting on phones costs less | 3–5 (P3) |

## 10. Costs

| Item | Cost |
|---|---|
| Apple Developer Program (iOS, macOS, TestFlight, notarization) | $99 a year, needed for iPhone and Mac. Skip it only if the existing account is already paid. |
| Google Play developer account | $25 once (may already be paid for the current app) |
| Microsoft Store | Free for individual developers (decided: the app is listed there, §11). |
| Windows code signing | Already set up. Azure Artifact Signing is about $10 a month; SignPath is free for open-source projects. |
| Firebase (FCM) | Free |
| GitHub Actions (macOS, Windows, Linux runners) | Free for a public repository. A private repository would pay for macOS minutes at a 10x multiplier, potentially tens of dollars a month. |
| Demo server for App Review | An existing VPS, or about $5–10 a month |
| Real test devices | An iPhone and an Android phone the owner already has. A Windows machine or VM helps but is optional (CI builds it). |
| Agent compute | 90–120 agent-days for the MVP, 210–280 to parity. Billed by the owner's Claude plan. |
| Optional external crypto audit before a wide launch | Typically several thousand to tens of thousands of dollars. Recommended but not required for the beta. |

## 11. Decisions

The owner answered the M0 questions on 2026-12-14. These answers are final unless the owner changes them.

| # | Question | Decision |
|---|---|---|
| 1 | Minimum OS versions | **iOS 17, macOS 14, Android 8.0 (API 26), Windows 10 1809 (build 17763) or later.** |
| 2 | Mac distribution | **Both:** a notarized DMG (Developer ID) for direct download, **and** the Mac App Store. |
| 3 | Windows distribution | **Both:** a signed installer for direct download, **and** the Microsoft Store (MSIX). |
| 4 | Server work before launch | **Yes:** FCM and VoIP push (§9) are built before the public Play and iOS releases. Delta sync can wait. |
| 5 | Trust pins on a new install | **Trust-on-first-use plus safety numbers** for the MVP. Pin sync between a user's own devices comes in P3. |
| 6 | Name and IDs | The name people see is **Cindrly**. The existing `app.hearth.*` IDs stay (iOS and Android `app.hearth.mobile`, desktop `app.hearth.desktop`), so current installs update in place. |
| 7 | Network | Android builds run on CI only. `dl.google.com` stays blocked in the cloud container. |
| 8 | By M7 | Whether to pay for an external crypto audit before a wide public launch. Still open. |

### What decisions 2 and 3 mean for the build from M0 on

Store submission is M7, but both stores constrain how the app is built, so these rules hold from the first commit:

**macOS (one build, two channels)**
- The App Sandbox is **on** in every macOS build, including the notarized DMG. Flutter's template already turns it on. One sandboxed app is simpler than a sandboxed and an unsandboxed one that behave differently.
- Entitlements are kept to what the MVP needs: outgoing network, incoming network (WebRTC receives on the UDP ports it opens for a call), microphone, camera, files the user picks, and (from M5, with signing) a Keychain access group. Each new entitlement has to be justified in App Review, so it is added only with the feature that needs it.
- Screen share uses ScreenCaptureKit, which works in the sandbox after the user allows screen recording.
- Start at login uses `SMAppService` and the menu bar icon uses `NSStatusItem`. Both are allowed in the sandbox.
- Sparkle auto-update is built **only** into the DMG channel. The Mac App Store build updates through the store and must not contain an updater. The channel is a build-time flag (`--dart-define=CINDRLY_CHANNEL=direct|store`).
- Signing: Developer ID Application for the DMG; Apple Distribution plus Mac Installer Distribution certificates and a provisioning profile for the store. Both use the bundle ID `app.hearth.desktop`.

**Windows (one app, two packages)**
- Direct download: the signed installer (Inno Setup .exe) with WinSparkle, signed with the existing Azure Artifact Signing / SignPath set-up.
- Microsoft Store: an MSIX package built from the same `flutter build windows` output. The Store signs it, and WinSparkle is left out (`CINDRLY_CHANNEL=store`). Minimum version in the manifest: 10.0.17763.0.
- The app runs with package identity in the MSIX. It only writes to the folders that path_provider returns (never next to the .exe), so writes are not virtualized differently between the two packages.
- Start at login uses an MSIX `StartupTask` in the Store package and the Run registry key in the installer.
- The secret store uses DPAPI, which works the same in both packages.

**Mobile**
- Android `minSdk` 26. iOS deployment target 17.0. macOS deployment target 14.0.

## 12. Top risks and fallbacks

| # | Risk | Mitigation | Fallback |
|---|---|---|---|
| 1 | Protocol drift between web and native | Drift alarm, E2E tests on every PR that touches `public/js` or `server`, same-PR rule, "needs newer app" placeholder | Pin the app's minimum server version; the server can tell old apps to update |
| 2 | A security regression in the second implementation | The whole trust policy lives in Rust with ported tests, negative vectors, two ML-KEM implementations, fuzzing and a review gate | External audit; ship affected features later rather than weaker |
| 3 | The app never rotates group keys, so channels get stuck (409 errors) | Rotation is in M2, and the E2E test has the native side do the rotation | None needed; this is an exit criterion |
| 4 | flutter_rust_bridge problems or abandonment | Small API made of bytes and plain structs | Plain C ABI (cbindgen) + `dart:ffi`, a few agent-days |
| 5 | flutter_webrtc regressions, or Windows screen share | M0 gate, exact pins, CI interop test with Chromium | Fork and patch the plugin; screen share on Windows can slip to P1 |
| 6 | flutter_callkit_incoming stalls | Pinned version | Our own small Swift CallKit/PushKit plugin, 3–4 agent-days |
| 7 | The Dart Socket.IO client has gaps (binary acknowledgements, reconnect) | Tested in M3 | Our own Engine.IO v4 / Socket.IO v5 client, 3–5 agent-days |
| 8 | Slow iOS feedback loop (CI only, no Mac) | Thin platform code, about 90% tested on Linux, path-filtered iOS jobs, scheduled device sessions with the owner | A rented cloud Mac for hard debugging sessions |
| 9 | Android push without FCM feels broken | FCM before the public Play launch | Ship to the Play store only as a closed beta until FCM is in |
| 10 | App Review rejection (rule 4.2, UGC rule 1.2, payments) | Native UI, report/block/filter/terms, payments hidden, demo server | Fix and resubmit; external TestFlight keeps beta users going |
| 11 | Self-signed servers | SPKI pinning on first use for REST, Socket.IO and TURN | Documented manual pin entry |
| 12 | Owner time becomes the bottleneck | Batch owner tasks per milestone; agents prepare the forms | Stagger: Android and desktop betas after M5, iOS after M6 |

---

## Owner summary (plain language)

**What you get:** real Cindrly apps for iPhone, Android, Mac and Windows. They draw their own screens and carry all their own code. They are no longer a website inside a frame. Everything stays end-to-end encrypted in exactly the same way as on the website, so people on the apps and people on the website chat and call each other normally. Your server needs no changes to start. The website keeps working as it does today.

**How we make sure it is safe:** every time code changes, automatic tests check that the app and the website lock and unlock messages identically. A separate review checks the security rules before release. We already ran a test: the new encryption code and the website's encryption code understood each other perfectly, 30 times out of 30.

**When (rough, with 1–2 AI agents working):**
- **Month 1:** the foundations and the encryption engine. Nothing to use yet.
- **Month 2–3:** a usable chat app on your computer, and a test build on your Android phone.
- **Month 3–4:** notifications, and test builds on your iPhone.
- **Month 4–5:** voice and video calls, and screen sharing on computers.
- **Month 5–6:** store-ready apps for all four. They replace the current apps, and people's existing installs update to the new app automatically.
- **Later:** the remaining features (threads, polls, search, moderation tools, soundboard, watch-together and so on) arrive in waves over the following months.

**What you need to do:**
- Use the test builds and tell us what feels wrong, about half an hour a day at times.
- Test calls on real phones a few times.
- Pay for and manage the store accounts: Apple $99 a year, Google $25 once.
- Fill in the store forms and answer the app reviewers. Agents prepare the answers.
- Approve the release builds.

**What you decided (details in §11):**
1. Oldest supported: iPhone iOS 17, Android 8, macOS 14, Windows 10 (1809).
2. Mac and Windows apps are offered both as downloads from your site and in the Mac App Store and Microsoft Store.
3. The two server additions (Google's notification service for Android, and iPhone call ringing while the app is closed) are built before the public launch.
4. A new device trusts the people you talk to the first time and lets you double-check them with safety numbers, until syncing that trust between your own devices arrives later.
5. Still open: whether to pay for an outside security audit before a big public launch (recommended, optional).
