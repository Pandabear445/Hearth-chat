# Proposal: real native Cindrly apps with a shared Rust core and native UIs

Status: proposal, December 2026. Nothing under `hearth/` is touched by this plan: the native apps live next to it and treat `hearth/server` as the API they talk to and `hearth/public/js` as the reference E2EE implementation.
Inputs: `map-crypto.md` (byte-exact crypto spec) and `map-features.md` (feature, REST and socket map), both in this folder.

The model is Signal's and Element X's. One Rust library holds everything that has to be right: crypto, protocol, sync, the key manager and the local store. Each platform gets a thin, fully native UI on top of it, connected through UniFFI-generated bindings. The UI is drawn by SwiftUI or Compose, not by a WebView, and the code ships inside the app, not fetched from the server.

---

## 0. Summary

| Decision | Choice | Why |
|---|---|---|
| Shared core | Rust workspace with UniFFI bindings (uniffi-rs 0.31/0.32) | Testable on Linux, where the agents work. One implementation of the E2EE protocol instead of four. The same model Element X uses with matrix-rust-sdk. |
| iPhone + Mac UI | SwiftUI: one multiplatform Xcode target, iOS 17+ and macOS 14+ | Native, and it clears App Store 4.2 because nothing is a web wrapper |
| Android UI | Jetpack Compose, written as Compose Multiplatform `commonMain` code | Lets Windows reuse most of the UI |
| Windows UI | **Compose Multiplatform Desktop (recommended)** rather than WinUI 3 | See §0.1. It also gives a Linux desktop build for free. |
| Calls | libwebrtc on every platform: stasel/WebRTC (iOS/macOS), webrtc-sdk Android AAR, webrtc-java (Windows). The signalling state machine lives in Rust. | Browsers run libwebrtc too, so the two sides match |
| Push | iOS/macOS: APNs (exists). Android: FCM, new on the server and carrying the same RFC 8291 encrypted blob, plus the existing UnifiedPush. Desktop: a socket kept open by the tray process. | §6 |
| Keys at rest | A SQLCipher database whose 32-byte key is held by Keychain / Android Keystore-wrapped / DPAPI | §5 |
| Interop proof | A Node harness runs the real `hearth/public/js/e2ee.js` to produce and check vectors in both directions on every CI run. A live end-to-end test runs a Node web client and the Rust client against a Dockerized server. | §4 |
| Effort | MVP on 4 platforms: about 95–130 agent-days. Feature parity (no admin): a further 140–220 agent-days. Calendar time is set by the owner's review and device testing and by store review. | §11 |

### 0.1 Windows: Compose Multiplatform Desktop vs WinUI 3

| | Compose Multiplatform Desktop | WinUI 3 (C#) |
|---|---|---|
| Binding to the Rust core | UniFFI's official Kotlin bindings, the same ones Android uses (JNA on the JVM) | NordSecurity `uniffi-bindgen-cs`, which is third party. The newest release found (v0.9.x) targets uniffi 0.28 while uniffi itself is at 0.32, so the C# side would hold back the whole core's UniFFI version. |
| UI reuse | About 60–75% of the Android Compose screens can be shared through `commonMain` | 0%: a third UI codebase, in a third language |
| Build and test in the Linux container | Yes. It builds and runs on Linux under Xvfb and screenshot tests work. Only the MSI packaging needs Windows. | No. WinUI 3 / Windows App SDK builds only on Windows, so every change would go through a CI round trip. |
| Looks native on Windows | Mostly. Material-style by default; Fluent-like theming is extra work. Not a WebView. | Fully native Fluent |
| WebRTC | webrtc-java 1.0.0 (Maven Central, Nov 2026, Windows x64/arm64 and macOS jars; does camera and desktop capture) | Nothing maintained. It would mean wrapping libwebrtc in C++/WinRT or C# by hand. |
| Maturity (late 2026) | Desktop target stable since 1.5. Current releases are 1.12.x (Aug–Oct 2026). Minimum Windows 10. | Windows App SDK 1.8 is mature |
| Footprint | Bundles a JVM through jpackage: roughly 80–120 MB installed, about 200 MB RAM | Small |

**Recommendation:** use Compose Multiplatform Desktop. For a solo owner working through Linux-bound agents, the WinUI 3 costs (a third language, an unofficial binding generator that lags uniffi, no Linux builds, no WebRTC wrapper) are too high. The JVM footprint is the price. Revisit WinUI only if Windows users complain about how the app looks or how heavy it is.

Electron is also dropped on macOS: the Mac app is the SwiftUI target, sharing code with iPhone.

---

## 1. Repository layout

The apps go in a new top-level folder, a sibling of `hearth/`, so the server and web client are left alone. CI goes in the existing root `.github/workflows/`, where `hearth-apps.yml` already lives.

```
Pandabear445.github.io/
├── hearth/                         # unchanged: server, web client (the reference implementation), existing shells
├── apps/
│   ├── README.md                   # how the pieces fit; the agent playbook (§9)
│   ├── PROTOCOL-PIN.md             # which hearth commit / e2ee.js SHA-256 the core was verified against
│   ├── core/                       # Cargo workspace (Rust 2024 edition, MSRV pinned)
│   │   ├── Cargo.toml
│   │   ├── crates/
│   │   │   ├── cindrly-crypto/     # every format in map-crypto.md §1–§12; no I/O; #![forbid(unsafe_code)]
│   │   │   ├── cindrly-proto/      # REST DTOs (serde), error codes, captcha PoW, Engine.IO v4/Socket.IO v5 client
│   │   │   ├── cindrly-store/      # SQLCipher (rusqlite + bundled-sqlcipher), migrations, message/keys cache
│   │   │   ├── cindrly-client/     # session, bootstrap/sync, key manager (port of secure.js), outbox, call signalling
│   │   │   ├── cindrly-render/     # safe markdown → AST, link-preview / attachment-URL policy (port of the web filters)
│   │   │   └── cindrly-ffi/        # UniFFI surface only: Client, events stream, callback interfaces
│   │   ├── vectors/                # generated JSON vectors (checked in; regenerated by interop/)
│   │   └── tests/                  # vector tests, property tests, live-server tests (feature-gated)
│   ├── interop/                    # Node 22, no dependencies beyond what hearth/test already uses
│   │   ├── load-e2ee.mjs           # loads hearth/public/js/{e2ee,secure,binding}.js into a vm context (as hearth/test does)
│   │   ├── gen-vectors.mjs         # JS → vectors/*.json (seeded RNG, fixed keys)
│   │   ├── check-native.mjs        # reads native-produced ciphertexts and decrypts/verifies with the real JS
│   │   └── e2e/                    # headless "web user" bot + Rust CLI bot against a dockerized hearth server
│   ├── apple/                      # one multiplatform SwiftUI app
│   │   ├── project.yml             # XcodeGen spec (text; editable from Linux; no .xcodeproj checked in)
│   │   ├── CindrlyCore/            # SwiftPM package: binaryTarget CindrlyCoreFFI.xcframework + generated Swift
│   │   ├── Shared/                 # SwiftUI screens, view models, design system
│   │   ├── iOS/  macOS/            # platform glue (CallKit, PushKit, menu bar, ScreenCaptureKit)
│   │   ├── NotificationService/    # reuses hearth/mobile/ios-native/HearthKit (WebPushDecrypt, PushPolicy) by copy-then-own
│   │   ├── ShareExtension/
│   │   └── BroadcastExtension/     # iOS screen share (LATER)
│   └── kmp/                        # Gradle (Kotlin 2.x, Compose Multiplatform 1.12.x)
│       ├── core-bindings/          # UniFFI-generated Kotlin + JNA; packages .so (Android) and .dll/.dylib/.so (desktop)
│       ├── shared-ui/              # commonMain Compose screens + view models (≈ 70% of UI code)
│       ├── androidApp/             # Activity, FCM/UnifiedPush, ConnectionService, MediaProjection, Keystore
│       └── desktopApp/             # Windows (and Linux) entry: tray, DPAPI, toasts, webrtc-java, jpackage MSI
└── .github/workflows/
    ├── native-core.yml             # Linux: cargo test, vectors, interop, e2e — every push
    ├── native-android.yml          # Linux: cargo-ndk + Gradle; signed AAB on tags
    ├── native-apple.yml            # macos-26: xcframework, XcodeGen, build/test, TestFlight on tags
    └── native-windows.yml          # windows-latest: core .dll, jpackage MSI, SignPath (reuse existing setup)
```

Notes:
- `hearth/mobile/ios-native/HearthKit` and `hearth/mobile/native/*.java` are copied into `apps/` once, with provenance comments, and owned there from then on. They are not linked across, because that would tie the new apps to Capacitor's release cycle. Copied: WebPushDecrypt, PushPayload/PushPolicy, CertPin, InviteLinks/ShareLinks, HearthNotifications channels, and the CallService patterns. Their existing tests come along, including `test/fixtures/apns-enc-vector.json`.
- App identifiers: the existing ones stay, so the store listings and push topics carry over: `app.hearth.desktop`, plus the current iOS and Android bundle IDs. The native apps ship as **new versions of the same store listings**, replacing the WebView shells. They do not appear as second apps.

---

## 2. The Rust core

### 2.1 Crates and libraries (checked December 2026)

| Need | Crate | Maturity notes |
|---|---|---|
| Argon2id | `argon2` (RustCrypto) | Mature. 64 MiB is fine on phones. Run it on a blocking thread. |
| P-256 ECDH/ECDSA, SPKI/PKCS#8 | `p256` with `ecdh`, `ecdsa`, `pkcs8` | Mature. Emits raw r‖s natively (`Signature::to_bytes`), so there is no DER conversion. Verification must accept high-S; the `p256` verifier does by default, and a vector will prove it. |
| AES-256-GCM, HKDF, HMAC, SHA-2, PBKDF2 | `aes-gcm`, `hkdf`, `hmac`, `sha2`, `pbkdf2` | Mature |
| ML-KEM-768 | `ml-kem` 0.3.x (RustCrypto, FIPS 203 final, has `from_seed(d‖z)`) | **Its README says it has never been independently audited.** The alternative is `libcrux-ml-kem` (Cryspen; core arithmetic formally verified with hax/F*), but it is still 0.0.x. Plan: use `ml-kem` behind a `Kem` trait, cross-check it in CI against noble (the JS vectors) and against libcrux as a second implementation, and keep the switch to libcrux a one-file change. Do the FIPS 203 §7.2 public-key modulus check by hand, as e2ee.js:310-316 does, and do not rely on the crate for it. |
| NFKC | `unicode-normalization` | Mature. Pin the Unicode version and include vectors with compatibility characters. |
| base32/base64 | `data-encoding` / `base64` | Mature |
| HTTP | `reqwest` with `rustls` and a custom `ServerCertVerifier` for TOFU pinning of self-signed servers (CertPin semantics) | Mature |
| WebSocket | `tokio-tungstenite` + rustls | Mature |
| Socket.IO | **Our own Engine.IO v4 + Socket.IO v5 client**, WebSocket transport only, about 600–900 lines | `rust_socketio` 0.6.0 had its last release in March 2025 and no 2026 activity was found. The protocol slice needed is small: open/ping/pong, CONNECT with `auth:{token}`, EVENT, ACK, `connect_error`, and the 256 KB cap. Owning it also lets the core apply the client rules in map-features §Realtime: refetch `/bootstrap` after every reconnect, the only two signed-out signals, reconnecting after `io server disconnect`, and the flood budget. |
| Local DB | `rusqlite` with `bundled-sqlcipher-vendored-openssl` | Mature. Signal and Element use SQLCipher. |
| Async/FFI | `tokio` + UniFFI `async_runtime = "tokio"`; UniFFI 0.31/0.32 | UniFFI is used in production by Mozilla and matrix-rust-sdk (Element X). 0.32 changed Kotlin byte buffers, so pin one version workspace-wide. |
| Zeroize | `zeroize`, `secrecy` | Key material in memory |

### 2.2 What sits in the core and what sits in the UI

The core owns:
- Account: the KDF, register and login (captcha PoW, 2FA step-up, PBKDF2→Argon2 upgrade, the `device` note) and token rotation.
- Bootstrap and sync.
- The full key manager, a port of secure.js's checks:
  - own-key proofs, TOFU pins, held members
  - never accepting a lower epoch, the DM-peer record
  - wrapper signature and key_check checks
  - **group-key rotation and sharing after leave or kick** (without it channels return 409)
- Message encode and decode for every format, plus binding fields and padding.
- Attachments: encrypt, simple and resumable upload, download and decrypt.
- Disappearing-message deadlines.
- Outbox and retry.
- Unread state.
- The call signalling state machine: signed SDP, 4 fixed transceivers and soundboard lane negotiation, glare, ringing.
- Push payload decryption for the Android and desktop paths.
- Markdown to a safe AST, and the link and attachment URL policy.

The UI side owns rendering, navigation, platform permissions, notifications display, the WebRTC media engine (PeerConnection objects), capture and audio sessions, and the platform secure storage implementation, reached through a callback interface.

FFI shape: one `Client` object with async methods (`login`, `send_message`, `load_history`, …), and **a single event stream** (`Client.subscribe(listener)`) carrying typed `ClientEvent`s (`MessageUpserted`, `ChannelUpdated`, `CallSignal`, `SessionRevoked`, …). View models on every platform map those events into their own observable state: `@Observable` in Swift, `StateFlow` in Kotlin. Keeping the FFI to coarse state and few calls keeps it stable while the UIs change.

### 2.3 Size

About 14–20k lines of Rust plus 4–6k lines of tests and vectors:
- crypto: about 3k
- proto + Socket.IO: about 3k
- client/key manager/sync: about 5–7k
- store: about 1.5k
- render/policy: about 1k
- ffi: about 1k

This agrees with the shared-core figure in map-features.md.

---

## 3. Native UIs

### 3.1 SwiftUI (iPhone, iPad, Mac): one multiplatform target

- iOS 17 / macOS 14 minimum, for `@Observable` and modern `NavigationSplitView`. ML-KEM comes from the Rust core, so CryptoKit's iOS 26-only ML-KEM is not needed.
- Uses `NavigationSplitView` with a three-column layout on iPad and Mac and stack navigation on iPhone. The Mac gets a menu bar extra, keyboard shortcuts and multiple windows (LATER).
- The message list uses `List` with stable IDs, or `UICollectionView` through a representable if `List` stutters on long histories. Budget a spike for this; Element X iOS hit the same problem.
- Projected size: 15–22k Swift lines at parity, about 7–9k for the MVP.

### 3.2 Compose (Android + Windows/Linux)

- `shared-ui` holds every screen (servers, channels, DMs, the message list via `LazyColumn`, composer, settings) and its view models, depending only on `core-bindings`.
- `androidApp` and `desktopApp` provide `expect/actual` implementations: secure storage, notifications, file pickers, the camera/mic/screen permission flow, the WebRTC engine adapter and the push registration.
- Material 3 throughout, with a Fluent-flavoured theme on Windows (typography, density, title bar via `undecorated` windows).
- Projected size: 15–22k Kotlin lines at parity across both, about 8–10k for the MVP.

### 3.3 Rendering user content safely

The web app's markdown, link-preview and attachment-URL filtering are security controls. They are ported into `cindrly-render`, which outputs an AST of allowed node types that the UIs render with their own text APIs: `AttributedString` and `AnnotatedString`. No HTML is ever rendered. Embeds that need a browser (Recall, watch-together, TikTok/Instagram) stay LATER and will use a locked-down WebView only for that iframe, which does not affect the "real app" property.

---

## 4. How E2EE interop is guaranteed

The standard is **bytes the real `e2ee.js` produces or accepts**. Re-reading the spec is not enough. There are four layers, and all of them run on Linux in `native-core.yml` on every push that touches `apps/core` or `hearth/public/js/{e2ee,secure,binding}.js`. The second trigger is the drift alarm: a web-side crypto change fails native CI right away.

1. **JS→native known-answer vectors** (`interop/gen-vectors.mjs`, about 400 lines)
   - Load the real `hearth/public/js/e2ee.js` into a `vm` context with Node's WebCrypto, the same way `hearth/test/crypto.test.js` already does. This reads `hearth/` and does not modify it.
   - Make the run deterministic:
     - Replace `crypto.getRandomValues` with a seeded ChaCha20 DRBG, which also seeds noble's ML-KEM.
     - Wrap `crypto.subtle.generateKey` for ECDH/ECDSA so it returns keys from a fixed list, imported from known PKCS#8. Ephemeral keys don't go through `getRandomValues`, so this wrapper is required.
   - Output: every format in map-crypto.md §13. That covers:
     - Argon2/HKDF/PBKDF2 keys
     - the encPrivateKey envelope (legacy and HQ)
     - ML-KEM from seed
     - hybridKey
     - d2, d3, v1
     - w1, w2, keyCheck, c2
     - tc1/td1, lkc1/lkd1, x1
     - attachments
     - the recovery key
     - safety numbers
     - binding fields and padding boundaries (n = 0, 255, 256, 4095, 4096, …)
     - signed SDP handshakes
     - push (aes128gcm)
   - Rust tests decrypt, verify and re-derive each one, and check bit-exact equality wherever the output is deterministic (KDFs, key encodings, keyCheck, safety numbers, padding, and seeded AES-GCM with fixed IVs).
2. **Native→JS reverse harness** (`interop/check-native.mjs`)
   - Signatures and ephemerals are random, so for those the only real proof is that JS accepts what native makes.
   - A Rust test binary writes ciphertexts and signatures for every format with fresh randomness. `check-native.mjs` decrypts and verifies them with the real JS and fails on any mismatch.
   - Includes high-S signatures, keys exported as SPKI/PKCS#8 and re-imported by WebCrypto, and ML-KEM public keys produced by the Rust crate.
3. **Negative and policy vectors**
   - tampered tags, wrong `keyCheck`, lower epoch, signature by an unpinned key
   - a PQ downgrade attempt on a DM that has gone PQ
   - an out-of-range ML-KEM public key
   - Each must fail identically on both sides, as the same error class.
4. **Live end-to-end** (`interop/e2e/`)
   - `docker compose` starts `hearth` from its own Dockerfile.
   - A headless Node "web user" (the real client modules with a fake DOM-free harness, or Playwright Chromium against the real web UI, which `hearth/test/e2e` already uses) and the Rust CLI client (`cindrly-client` with a `bin` feature) then:
     - register
     - friend each other
     - exchange d3 DMs
     - create a server
     - rotate the key after a kick
     - send c2 messages
     - upload attachments
     - check that each side reads the other's messages
   - The voice handshake is checked at the signalling level: signed SDP is accepted both ways.

The Swift and Kotlin layers never touch crypto, so the FFI is the only extra surface. They get smoke tests that run a few vectors through the generated bindings on each CI platform, which catches bugs in ABI, endianness or byte-buffer marshalling.

**Pin migration:** TOFU pins and "this DM went post-quantum" flags live in browser storage today. A native install starts empty, which is the same as a new browser. That is documented in the onboarding screen and SECURITY notes. LATER: add a "link this device" flow that carries pins over a QR code, encrypted with a one-time key. It needs no server changes, because pins are client-local.

---

## 5. Local storage of keys and data

- **Keys that come from the password** (authKey, wrapKey) are never stored. They are derived at login, used, and zeroized.
- **The unwrapped identity keys** (P-256 ECDH, ECDSA, ML-KEM seed), **group-key epochs, pins, the DM-peer record and the session token** live in the SQLCipher database, together with the message cache. The database key is a random 32-byte value held by the platform:

| Platform | Database key held by | Notes |
|---|---|---|
| iOS | Keychain generic password, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, in a **shared access group** | The NotificationService extension must be able to read it to decrypt pushes while the phone is locked. "AfterFirstUnlock" is the usual trade-off, and Signal does the same. No iCloud sync (`ThisDeviceOnly`). |
| macOS | Data-protection keychain (`kSecUseDataProtectionKeychain`), same access group | Needs a signed app with a keychain-access-group entitlement; CI signs it (§8) |
| Android | A random key, AES-GCM-wrapped by a non-exportable **Android Keystore** key (StrongBox where present, `setUnlockedDeviceRequired(false)` so the push service can run), and stored in app-private files | The core receives the unwrapped key through the `SecretStore` callback |
| Windows | **DPAPI** `CryptProtectData` (CurrentUser scope, plus app-specific entropy) through the `windows` crate inside the core, blob stored in `%LOCALAPPDATA%\Cindrly` | DPAPI protects against other users and offline disk theft, not against malware running as the same user. That is the same as every Windows messenger, and it is documented. |
| Linux desktop (bonus) | Secret Service (libsecret) via `keyring` crate; fallback to a password prompt | |

Further rules:
- Optional app passcode and biometric lock (LATER) adds a user-presence-gated Keychain/Keystore item.
- "Sign out" and remote `session:revoked` delete the database and its key.
- A per-account database supports multiple accounts, replacing the web's `hearth.accounts`.
- Attachments are cached encrypted on disk and decrypted in memory for display.

---

## 6. Push notifications

Today the server sends Web Push (VAPID) and APNs. The APNs payload is RFC 8291-encrypted to a per-device key, and the Android shell uses UnifiedPush/ntfy in Web Push format (map-features §Browser features).

| Platform | Transport | Work |
|---|---|---|
| iPhone | APNs (exists): `mutable-content` → NotificationService decrypts with WebPushDecrypt | Reuse as is. The NSE has about 24 MB of memory, so it uses the Swift WebPushDecrypt, or a slim Rust `cindrly-push` static library **without** Argon2 or the database, opening only the Keychain item that holds the push private key. Already locked to one server per build, because the publisher's APNs key lives on that server; unchanged. |
| iPhone calls | **New: PushKit VoIP push + CallKit** | Server work: an APNs `voip` push type for incoming calls, as a separate small sender in the existing APNs module. iOS requires a CallKit report for every VoIP push, so the server must send VoIP pushes only for real rings. Without it, calls ring only while the app is open. |
| Mac | APNs to the same server, plus a socket kept open while the app runs | The macOS bundle needs its own APNs topic or entitlement. Notification service extensions exist on macOS 11+; confirm on CI early. |
| Android (Play) | **New: FCM HTTP v1** sender on the server, sending a data-only high-priority message whose body is the **same RFC 8291 ciphertext**, so Google sees only opaque bytes | Needed because UnifiedPush requires a separate distributor app (ntfy) that most Play users won't have. About 150–250 server lines plus a Firebase project. That breaks the "do not modify hearth" boundary of this research step, so it is a separate, explicitly approved server task. |
| Android (de-Googled) | UnifiedPush (exists, reuse HearthPushService logic) | The app picks UnifiedPush if a distributor is present, otherwise FCM |
| Windows/Linux | No OS push service is worth using | The app starts minimized to the tray at login, keeps the Socket.IO connection, and shows native toasts, using Windows App Notifications through a small JNA or `windows`-crate shim with an AUMID-registered shortcut. When fully quit there are no notifications, as with Discord. |

The encrypted push key is registered through the same server routes the shells use today: Web Push subscription shape for Android and desktop, and the APNs device-token route for Apple.

---

## 7. Calls (WebRTC) and background behaviour

### 7.1 Media

Browsers run libwebrtc, so the native apps use libwebrtc too and avoid codec or DTLS surprises:
- **iOS/macOS:** `stasel/WebRTC` SwiftPM binary (M150–M158 builds released through 2026, iOS 12+ and macOS 10.11+), or a self-built xcframework later.
- **Android:** `io.github.webrtc-sdk:android` (M144, June 2026) or Stream's `stream-webrtc-android` 1.3.x. Prefer webrtc-sdk because it tracks Chromium milestones more closely.
- **Windows:** `dev.onvoid.webrtc:webrtc-java` 1.0.0, which has camera, mic, `DesktopCapturer` and Windows arm64. It is the least battle-tested of the three: **spike it first** (M5a).
- **Rejected:** `webrtc-rs` (pure Rust, 0.20.x). Its interop with browsers is the risk, and it has no platform capture or audio processing (AEC/AGC/NS). The LiveKit `libwebrtc` Rust crate (0.3.4x) is the fallback for Windows if webrtc-java fails.

The Rust core drives signalling and the per-platform adapters run media:
- Signalling in the core: signed SDP offer/answer, ICE candidates over `voice:signal`, TURN credentials from the server, the 4 fixed transceivers in the order the web client creates them, and the optional soundboard lane.
- The adapters (`CallEngine` callback interface, about 1–1.5k lines per platform family) create PeerConnections and attach tracks.
- **Test against Chrome and Firefox, not just native-to-native.** `hearth/test/e2e-voice` shows the server side can be driven headless.

### 7.2 Screen sharing

| Platform | API | Phase |
|---|---|---|
| Windows | webrtc-java `DesktopCapturer` (Windows Graphics Capture underneath) | MVP |
| macOS | ScreenCaptureKit → `RTCVideoSource` frames | MVP |
| Android | MediaProjection plus a foreground service of type `mediaProjection` | LATER (MVP+1) |
| iOS | ReplayKit Broadcast Upload Extension (50 MB limit, frames over an app-group socket) | LATER |

### 7.3 Background behaviour

- **iOS:** the socket is dropped about 30 s after backgrounding. Messages arrive through APNs. Calls continue in the background through CallKit and the `audio`/`voip` background modes. On foreground the app reconnects and refetches `/bootstrap`, which is expensive (map-features §Realtime). Mitigation: diff it against the local database so only changed state hits the UI. A server-side `?since=` delta endpoint is a recommended LATER server change.
- **Android:** no long-lived socket in the background, because of Doze. Push wakes the app, and the core may fetch the message and dismiss duplicates. Ongoing calls use a foreground service (`phoneCall|microphone|camera`) through `ConnectionService`/`CallStyle` notifications. Exact alarms are not needed: scheduled and disappearing deadlines are evaluated when a chat is opened and on sync.
- **Desktop:** the process lives in the tray, autostarts optionally, and keeps the socket open. Sleep and resume trigger a reconnect.

---

## 8. Build, signing and release without a Mac

All of it reuses the existing repository secrets and the "production" environment model from `hearth-apps.yml`:
- Actions pinned to SHAs
- Signing only on `app-v*` tags and the default branch
- SignPath for Windows
- App Store Connect API key for TestFlight
- The Play service account for internal testing

| Workflow | Runner | Does |
|---|---|---|
| `native-core.yml` | ubuntu | `cargo fmt/clippy/test`, `gen-vectors` + `check-native`, Docker e2e, `cargo deny`, fuzz smoke (cargo-fuzz on decoders, short run) |
| `native-android.yml` | ubuntu | `cargo ndk` (arm64-v8a, armeabi-v7a, x86_64), uniffi-bindgen Kotlin, Gradle build plus unit/Robolectric/Roborazzi screenshot tests. Tags: signed AAB and APK, then Play internal track. |
| `native-apple.yml` | `macos-26` (GA since Feb 2026, arm64, Xcode 26.x; App Store requires a released Xcode 26 SDK, selected as the existing workflow does) | `cargo build` for `aarch64-apple-ios`, `aarch64-apple-ios-sim`, `aarch64/x86_64-apple-darwin`, then `xcodebuild -create-xcframework`, uniffi-bindgen Swift, `xcodegen`, `xcodebuild test` on the simulator, macOS build. Tags: archive plus TestFlight (iOS and macOS). The Mac also gets a Developer ID build, notarized with `notarytool` and stapled, for direct download. |
| `native-windows.yml` | `windows-latest` | `cargo build --target x86_64-pc-windows-msvc` (and aarch64), Gradle `packageMsi` (jpackage with WiX), SignPath for the app and installer as today. Desktop auto-update: reuse the Ed25519 signed-update scheme from `hearth/desktop/update-verify.js` (port to Kotlin, about 150 lines). |

Costs and limits:
- The repo is public (a GitHub Pages repository), so standard GitHub-hosted runners, macOS included, are free. If it ever goes private, macOS minutes are billed at a premium, so keep `native-apple.yml` path-filtered.
- New secrets:
  - `APPLE_MAC_DEV_ID_CERT_P12_BASE64` and password, for Developer ID
  - a notarization API key (the existing ASC key works)
  - a Mac App Store provisioning profile if the Mac App Store is used
  - the Firebase service-account JSON goes on the **server**, not in CI
- Apple Developer Program (already used for TestFlight) and Play Console (already used) need nothing new. The Microsoft Store is optional; signed MSI from the website is enough.

---

## 9. What an agent can do in the Linux container and what needs CI

| Work | In the container | Only on CI or a device |
|---|---|---|
| Rust core, all crypto, vectors, Node interop, Docker e2e | **Fully.** This is about 45% of the total work, and the part where mistakes matter most. | — |
| Android: Rust cross-compile (cargo-ndk), Gradle build, unit/Robolectric tests, Compose screenshot tests (Roborazzi) | Yes. Install the Android SDK, NDK and JDK 21 in the environment setup script. | Emulator UI tests, if the container has no KVM (likely): use the CI `reactivecircus/android-emulator-runner` on ubuntu with KVM, or Firebase Test Lab. Real-device push and calls: the owner's phone. |
| Compose Desktop (`shared-ui`, `desktopApp`) | **Yes.** Runs on Linux under Xvfb; agents can screenshot their own UI. | Windows-only shims (DPAPI, toasts, MSI, webrtc-java on Windows): CI |
| Swift | Partly: a Linux Swift toolchain can type-check Foundation-only code, such as ported HearthKit logic, and its tests (`swift test`). XcodeGen specs are plain text. | SwiftUI, CallKit, PushKit, Keychain, ScreenCaptureKit, stasel/WebRTC: **macOS CI only.** The loop is: push, CI builds, CI runs simulator tests and posts screenshots (`xcrun simctl io booted screenshot` uploaded as an artifact), then the agent reads the artifact. A round trip is about 10–20 minutes, so the Apple UI costs about 1.5× the agent-days of the Compose UI. |
| Real calls across NATs, push delivery, CallKit ringing, background kills, store review | — | Owner devices: one iPhone, one Android, one Windows PC; a Mac is optional because CI covers builds. **Budget about 1–2 owner-hours per milestone for device checks.** |

Agent playbook rules, to write into `apps/README.md`:
1. Any protocol change starts with a vector.
2. UIs never parse ciphertext.
3. Every new server feature first lands as a core API with a live e2e test, then in one UI, then in the others.
4. Regenerating vectors needs a commit that also bumps `PROTOCOL-PIN.md`.

---

## 10. App store fit

- **Apple 4.2 (minimum functionality / web wrapper).** This is the core reason for the project. Developer-forum reports through 2026 show Apple still rejecting WebView-wrapped apps "not sufficiently different from a mobile browsing experience". A SwiftUI app with bundled code, CallKit, push, share extension and offline history is plainly a native app. Mention "native SwiftUI client; no remote code" in the review notes.
- **Apple 2.5.2 (downloading executable code).** The shells load the server's JS, which is grey under this rule. The native app executes no downloaded code. This also fixes the security weakness that whoever controls the server controls the client code: **for app users**, a compromised server can no longer ship a key-stealing client. Web users keep that risk, which is inherent to web E2EE and should be documented.
- **User-generated content (Apple 1.2, Google UGC policy).** Report, block, a content filter and a published contact are required. All are MVP items in map-features, and must be present in v1.
- **Payments.** Stripe supporter badges and paid memberships stay WEB-ONLY. The apps show no purchase UI and no links to buy (avoiding Apple 3.1.1 and Google Payments policy). Purchases made on the web are simply reflected as badges.
- **Encryption export.** Set `ITSAppUsesNonExemptEncryption` correctly; standard E2EE messaging qualifies for the mass-market exemption with an annual self-classification report. Google Play: the data safety form should declare E2EE.
- **Self-hosted servers.** The App Store build stays locked to the publisher's server (as today, because of APNs). Website, Android and desktop builds can connect to any server, with TOFU certificate pinning for self-signed ones.
- **Account deletion in-app (Apple 5.1.1(v)).** Required. The server route already exists, because `delete-account.html` is on the site.

---

## 11. Effort estimate (agent-days)

An agent-day is one agent working a full session with tools, CI and the owner reviewing asynchronously. Ranges assume the agents follow the playbook and the owner unblocks credentials and device tests within a day or two.

### MVP

The MVP is the map-features MVP list on all four platforms:
- sign up and sign in
- servers, channels, DMs and groups
- send, edit, delete, reply and react
- attachments, typing, unread state, disappearing messages
- the full key manager and group-key rotation
- 1:1 and channel voice/video calls, desktop screen share
- push
- profile, report/block, account deletion

| # | Work | Agent-days |
|---|---|---|
| M0 | Spikes: UniFFI hello-world on all 4 platforms through CI, webrtc-java on Windows, SQLCipher on Android and iOS, NSE memory with the Rust library | 4–6 |
| M1 | `cindrly-crypto` and the full vector harness in both directions | 8–11 |
| M2 | `cindrly-proto` (REST, captcha, Socket.IO client), `cindrly-store` | 7–9 |
| M3 | `cindrly-client`: auth, bootstrap/sync, key manager port, outbox, attachments, render policy, CLI bot, Docker e2e | 14–18 |
| M4 | Compose `shared-ui` and the Android app (MVP screens, Keystore, UnifiedPush and FCM client) | 14–18 |
| M5 | Desktop (Windows) from `shared-ui`: tray, DPAPI, toasts, MSI, signed updates | 6–9 |
| M6 | SwiftUI app (iPhone, then Mac adaptations), Keychain, NSE, share extension, CI screenshot loop | 18–24 |
| M7 | Calls: core signalling, plus Android, Apple and Windows media adapters, CallKit/ConnectionService, desktop screen share, browser interop tests | 16–22 |
| M8 | Server tasks (separate approval): FCM sender, APNs VoIP push | 3–5 |
| M9 | Hardening and release: fuzzing, accessibility pass, store listings and review notes, privacy forms, beta fixes | 6–9 |
| | **MVP total** | **about 96–131** |

With 2–3 agents in parallel (the core, Compose and Swift tracks split after M3) and the owner as reviewer, that is about 2.5–4 calendar months to a public beta. Store review and device-testing waits are not included.

### Feature parity (everything except instance admin and payments)

| Area | Agent-days |
|---|---|
| Threads, pins, polls (full), scheduled messages, search, saved messages | 25–35 |
| GIFs (mediaToken proxy), photo panel and tags, chat backgrounds, word filter | 15–25 |
| Roles, moderation tools, server settings, invites management, events, feeds | 30–45 |
| Soundboard, watch-together, reels/brainrot, Recall (sandboxed embeds) | 25–40 |
| Android and iOS screen share, multi-window Mac, link-device pin migration | 15–25 |
| Bots/webhooks UI, the rest of settings, accessibility and localization | 20–30 |
| Ongoing drift tax: each new web feature costs about 1.5–2× its web effort, because it is done in core, Compose and Swift | continuous |
| **Parity total** | **about 140–220 more** |

Honest framing: parity across Rust, Kotlin and Swift is a large standing commitment for a solo owner. The model only pays off if the apps are allowed to **lag the web on LATER features**. The core and the vectors keep the apps secure and interoperable; they do not keep them feature-complete.

---

## 12. Risks

| Risk | Likelihood / impact | Mitigation |
|---|---|---|
| Native and web E2EE disagree on an edge case, so messages can't be decrypted or keys get rejected | Medium / severe | Vectors both ways, a live e2e test, CI triggers on web crypto changes, `PROTOCOL-PIN.md`. Ship behind a beta flag first, alongside web users. |
| Group-key rotation bugs in the native key manager cause channel 409s or a key fork | Medium / severe | Port secure.js literally, then refactor. Add e2e scenarios for kick, leave, a member coming back, and a race between two rotators (one web, one native). |
| The `ml-kem` crate is unaudited | Low / high | Use the noble-derived vectors, run libcrux as a second implementation in CI, and keep the KEM behind a trait |
| webrtc-java (Windows) instability, or interop gaps with Chrome/Firefox | Medium / medium | M0 spike. Fallback: the LiveKit `libwebrtc` Rust crate, driven from the core on desktop. |
| Feature drift: the server adds features faster than three codebases | High / medium | Explicit LATER policy. An "open in browser" fallback for unsupported message or feature types, which renders as a placeholder with a link, never a WebView. The server should send an `unsupported_kind` fallback text. |
| A single owner is the review bottleneck for three languages | High / medium | Keep UI view models thin and the core heavily tested. Require CI-green plus screenshot artifacts for UI PRs. |
| Apple CI loop is slow (10–20 minutes per iteration) | Certain / medium | Do layout work in Compose first to find the design, then port it. Run snapshot tests on CI. Use cached builds (`sccache` for Rust, DerivedData cache). |
| Server changes needed (FCM, VoIP push, later a delta sync) | Certain / medium | Scoped as separate tasks with the owner's approval; small, additive and backwards compatible |
| Trust pins reset on first native login, so users see "new key" prompts or blind trust | Certain / low–medium | Onboarding copy, then the link-device migration (LATER) |
| UniFFI version churn (for example the 0.32 Kotlin ByteBuffer change) | Medium / low | Pin one version workspace-wide and upgrade deliberately with the binding smoke tests |
| JVM footprint on Windows draws complaints | Medium / low | Acceptable for v1. Later, consider a WinUI 3 shell once `uniffi-bindgen-cs` catches up, or a Compose/Skia native-image build. |
| iOS NSE memory limit with Rust plus SQLCipher | Low / medium | The NSE uses only the Swift WebPushDecrypt and the Keychain; measured in the M0 spike |

---

## 13. Milestone plan

Each milestone ends with a tag, CI artifacts, and a short owner checklist on devices.

1. **M0 – Foundations (week 1–2).**
   - Create `apps/` and the four workflows.
   - A UniFFI "sha256 + version" call works and is screenshotted from an Android emulator (CI), a Windows runner, an iOS simulator and macOS.
   - Spikes from the M0 row in §11.
   - Done when all four platforms show a native screen calling Rust.
2. **M1 – Crypto parity (weeks 2–4).** Every map-crypto format passes both directions of the vector harness, and the negative vectors pass. Done when native and JS accept each other's output for every format.
3. **M2/M3 – Headless client (weeks 3–7).**
   - The Rust CLI bot logs in to a Dockerized hearth server and chats with a web user: DM d3, channel c2, attachments, a kick followed by rotation.
   - Done when the e2e suite is green in CI. This is the go/no-go point: if it slips badly, stop before any UI investment.
4. **M4 – Android alpha (weeks 6–10).**
   - Text chat MVP, push through FCM and UnifiedPush.
   - Internal track on Play. The owner uses it daily.
5. **M5 – Windows alpha (weeks 8–11).** The same `shared-ui` on desktop, tray and toasts, signed MSI with signed auto-update, published on the website's `/download` page next to the Electron build.
6. **M6 – iPhone and Mac alpha (weeks 9–15).** SwiftUI MVP, APNs/NSE, the share extension, then TestFlight (iOS and macOS).
7. **M7 – Calls (weeks 12–18).**
   - 1:1 and channel voice/video on all four platforms, tested against Chrome and Firefox.
   - Desktop screen share.
   - CallKit/PushKit and ConnectionService, after the M8 server tasks land.
8. **M9 – Public 1.0 (weeks 17–20).** Store submissions replace the Capacitor and Electron builds in the existing listings. The old shells are retired from `hearth-apps.yml` one platform at a time, after 1.0 on that platform is approved.
9. **Post-1.0 – parity trains.** Releases every 2–4 weeks, each taking one or two LATER areas from §11, highest user value first: threads, pins, polls, search, then GIFs, roles and moderation, then Android/iOS screen share.

---

## 14. Open questions for the owner

1. Approve the server-side additions: an FCM sender, APNs VoIP pushes, and later a delta sync endpoint. Without FCM, Play users need ntfy installed to get notifications.
2. Compose Desktop for Windows, accepting a JVM-sized install, or wait and pay for WinUI 3?
3. Is the Mac distributed through the Mac App Store, Developer ID download, or both? Both is cheap once signing exists.
4. Is it acceptable that TOFU pins start empty on first native login until the link-device migration ships?
5. Minimum OS: iOS 17 and macOS 14 (recommended), Android 8.0 (API 26), Windows 10.

## Sources (library status checked December 2026)
- [UniFFI changelog (v0.32.0, June 2026; C# is third party)](https://github.com/mozilla/uniffi-rs/blob/main/CHANGELOG.md)
- [uniffi-bindgen-cs (NordSecurity)](https://github.com/NordSecurity/uniffi-bindgen-cs)
- [Compose Multiplatform 1.12.0 (Aug 2026)](https://blog.jetbrains.com/kotlin/2026/08/compose-multiplatform-1-12-0/), [compatibility and versions](https://kotlinlang.org/docs/multiplatform/compose-compatibility-and-versioning.html)
- [RustCrypto ml-kem 0.3.2 (README: not independently audited)](https://docs.rs/crate/ml-kem/0.3.2), [libcrux-ml-kem](https://docs.rs/libcrux-ml-kem)
- [rust_socketio 0.6.0 (last release March 2025)](https://docs.rs/rust_socketio)
- [stasel/WebRTC (M158, Nov 2026 builds)](https://www.github.com/stasel/WebRTC)
- [webrtc-java 1.0.0 on Maven Central (Nov 2026)](https://repo1.maven.org/maven2/dev/onvoid/webrtc/webrtc-java/1.0.0/), [repo](https://github.com/devopvoid/webrtc-java)
- [webrtc-sdk Android AAR versions](https://mvnrepository.com/artifact/io.github.webrtc-sdk/android/versions), [Stream webrtc-android](https://github.com/GetStream/webrtc-android)
- [webrtc-rs](https://github.com/webrtc-rs/webrtc)
- [Element X built on matrix-rust-sdk via UniFFI](https://element.io/blog/deep-dive-into-element-x)
- [macOS 26 GitHub-hosted runners GA (Feb 2026)](https://github.blog/changelog/2026-02-26-macos-26-is-now-generally-available-for-github-hosted-runners/)
- [Apple forums: 4.2 rejections of WebView apps](https://developer.apple.com/forums/thread/835422), [guide on 4.2 and wrappers](https://www.mobiloud.com/blog/app-store-review-guidelines-webview-wrapper)
