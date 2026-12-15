# Native apps, milestone M0: go/no-go

Status: 2026-12-14. Milestone M0 of [NATIVE-APPS-PLAN.md](NATIVE-APPS-PLAN.md): the skeleton in `hearth/apps`, one CI
workflow (`.github/workflows/cindrly-native.yml`) for all five platforms, and the checks the plan lists before the
real work starts. How to build and run everything: [../apps/README.md](../apps/README.md).

**Verdict: GO.** CI run 49422661676 (commit a82370f, 2026-12-15) passed on all five platforms: the app started on a
Linux desktop, a Windows Server 2025 runner, a macOS 26 runner, an Android 15 emulator and an iOS 26.5 simulator, and on
each one the Rust core matched e2ee.js, SQLCipher worked and WebRTC connected. Getting there needed two fixes: Android
needs the ACCESS_NETWORK_STATE permission (libwebrtc's network monitor crashed the app without it), and the iOS job
runs after the macOS one (this account gets few Mac runners at once). The follow-ups are listed under "Findings".

## Results

"Here" means the cloud agents' Linux container (Ubuntu 24.04, x86_64, no GPU, no sound card, Xvfb). The other columns
are from CI run 49422661676 (GitHub's runners).

| # | Check (plan §6, M0) | Linux (here) | Android | iOS | macOS | Windows |
|---|---|---|---|---|---|---|
| 1 | `hearth/.dockerignore` excludes `apps` | Done | | | | |
| 2 | Rust core tests, e2ee.js vectors, round trip | **Pass**: 8 Rust tests; vectors match e2ee.js; round trip 10/10 rounds (15 Rust + 3 e2ee.js checks per round) | | | | |
| 3 | Unsigned build | **Pass** (release bundle, 55 MB unpacked) | **Pass** (debug APK) | **Pass** (simulator) | **Pass** | **Pass** |
| 4 | The app calls Rust (flutter_rust_bridge) | **Pass**: Argon2id authKey equals e2ee.js; 198 ms release, 184 ms debug | **Pass**: 145 ms (Android 15 emulator) | **Pass**: 416 ms (iOS 26.5 simulator) | **Pass**: 383 ms (macOS 26) | **Pass**: 130 ms (Windows Server 2025) |
| 5 | SQLCipher opens, encrypts, refuses without the key | **Pass**: SQLCipher 4.21.0 community | **Pass** | **Pass** | **Pass** | **Pass** |
| 6 | flutter_webrtc builds and works | **Pass**: two peer connections + data channel inside the app | **Pass** (after adding ACCESS_NETWORK_STATE) | **Pass** | **Pass** | **Pass** |
| 7 | Screen-capture path compiled and called | **Pass**: `desktopCapturer.getSources` lists 1 screen (X11) | n/a (P3) | n/a (P3) | Compiled only (calling it would ask for permission) | **Pass**: lists 1 screen (nothing captured) |
| 8 | Call and screen share against Chromium | **Moved to M6** (see below) | | | | |
| 9 | iOS notification extension with the Rust core | | | **Built** with the core linked (arm64 size in the run's summary). Here: the core adds about 330 KB of code. Memory at run time needs an iPhone (M5) | | |
| 10 | Swift Package Manager for every plugin | | | All third-party plugins yes; **our own cindrly_ffi no** (CocoaPods). The mixed build works (CI); moving cindrly_ffi to SwiftPM is an M1 item | Same as iOS | |
| 11 | Exact versions pinned | Done (table below) | | | | |

The hello screen on Linux (release build under Xvfb) shows all three checks passing:

![Hello screen on Linux](native-m0-linux.png)

### What each row means

- **2.** `cindrly-crypto` derives authKey and wrapKey (Argon2id, and PBKDF2 for old accounts) and opens the identity
  envelope. Its tests use `apps/vectors/out/kdf.json`, made by running the web client's real `public/js/e2ee.js` under
  Node: 4 Argon2id cases (including fullwidth letters, accents and emoji, so NFKC is exercised), 2 PBKDF2 cases, and
  an envelope. `npm run check` recomputes them with today's e2ee.js. The round trip (`apps/vectors/roundtrip.sh`, the
  spike's harness, now in the repository) has e2ee.js make fresh keys, d2/d3 DMs, w1/w2 group keys and a c2 message;
  Rust opens them all and makes its own d3, w2 and c2, which e2ee.js then opens.
- **4.** The app's integration test calls `deriveAccountKeys` for a fixed test password and salt and requires the
  exact authKey that e2ee.js gives. The same test runs on every CI platform.
- **5.** `package:sqlite3` 3.9.3 with `hooks: user_defines: sqlite3: source: sqlcipher` in pubspec.yaml. The test
  checks `PRAGMA cipher_version` (so a silent fall-back to plain SQLite fails), writes with a key, checks the file
  cannot be read without it, and reads it back with it. `sqlcipher_flutter_libs`, named in the plan, is end-of-life
  (its last version is `0.7.0+eol`); the sqlite3 package's build hook replaces it. drift sits on top of this in M3.
- **6/7.** flutter_webrtc 1.8.0 (libwebrtc m150.7871.10 on every platform). The test makes two peer connections in
  the app, connects them with no server, and sends a message over a data channel. Screen sources are only listed.
- **8.** A real call and screen share between the app and Chromium needs the signalling code, which is milestone M3
  and M6 work. It stays an M6 exit criterion ("the CI interop test with Chromium passes"). M0 shows the parts it rests
  on: libwebrtc loads and connects on each platform, and the Windows/macOS capture path compiles.
- **9.** `apps/tool/nse-probe` builds the extension's executable twice for an arm64 iPhone, with and without the Rust
  core, and prints the sizes into the CI summary. It calls `cindrly_open_sealed`, the kind of call the extension will
  make. It is a probe, not yet an Xcode target in the app: M5 builds the real extension from
  `hearth/mobile/ios-native/NotificationService`. The extension may use about 24 MB; Argon2id needs 64 MiB, so **the
  extension must never derive keys from a password**. It only uses keys the app stored in the shared Keychain.
- **10.** Flutter 3.50 uses Swift Package Manager by default and falls back to CocoaPods per plugin. Checked here in
  each package: flutter_webrtc 1.8.0 (iOS and macOS `Package.swift`), flutter_callkit_incoming 3.1.6 (iOS
  `Package.swift`), integration_test (Flutter SDK, `Package.swift`), sqlite3 (a build hook, no native plugin). Our own
  `app/rust_builder` (flutter_rust_bridge's cargokit glue) only has a podspec.

### Pinned versions

| What | Version | Where it is pinned |
|---|---|---|
| Flutter / Dart | 3.50.3 / 3.14.3 | `apps/tool/install-flutter.sh` (download checked against sha256) |
| Rust (core, tests, NSE probe) | 1.97.0 | `apps/core/rust-toolchain.toml` |
| Rust (inside app builds) | the runner's `stable` | cargokit always runs `rustup run stable` (finding 3) |
| flutter_rust_bridge | 2.13.0 | `core/Cargo.toml` (`=2.13.0`), `app/pubspec.yaml`, CI codegen check |
| flutter_webrtc | 1.8.0 (libwebrtc m150.7871.10; iOS/macOS WebRTC.xcframework 150.7871.10 with checksum) | `pubspec.yaml` + `pubspec.lock` |
| sqlite3 (SQLCipher) | 3.9.3 (SQLCipher 4.21.0 community) | `pubspec.yaml` + `pubspec.lock`; library sha256 inside the package |
| flutter_callkit_incoming | 3.1.6 | `pubspec.yaml` + `pubspec.lock` (added now so its builds are tested; used from M6) |
| material_ui, cupertino_icons | 1.14.0, 1.0.9 | `pubspec.yaml` + `pubspec.lock` |
| RustCrypto crates | argon2 0.5.3, hkdf 0.12.4, pbkdf2 0.12.2, aes-gcm 0.10.3, p256 0.13.2, ml-kem 0.2.3 | `core/Cargo.lock` |
| hash-wasm (vectors only) | 4.12.0, the same as the server's | `vectors/package-lock.json` |
| GitHub Actions | the same commits as hearth-apps.yml | `cindrly-native.yml` |

libcrux-ml-kem (the plan's main ML-KEM) is not in yet: M0 has no ML-KEM in `cindrly-crypto`, only in the round-trip
harness (RustCrypto `ml-kem`, as in the spike). M1 adds both and checks they agree.

## Findings

1. **libwebrtc stops the whole app when there is no sound system.** On Linux with neither PulseAudio nor a usable
   ALSA device, starting WebRTC hits a fatal check (`adm_helpers.cc: Failed to initialize the ADM`) and the process
   aborts. A PulseAudio server with a silent output is enough (CI starts one). Real Linux desktops have one; the risk
   is a headless or unusual setup, and maybe Windows or macOS machines with audio turned off. **M6:** start WebRTC with
   a dummy audio device when the real one fails, rather than crash. This needs a small flutter_webrtc change or option
   (the plan's fork-and-patch fallback). CI will show whether the Windows and macOS runners, which have no sound card,
   hit the same thing.
2. **flutter_webrtc downloads libwebrtc for Linux and Windows without checking it.** Its CMake fetches
   `libwebrtc-<os>-x64-release.zip` from the webrtc-sdk GitHub releases and uses it with no checksum (the iOS/macOS
   XCFramework and the sqlite3 hook do check theirs). **M1:** download it in CI ourselves, check a pinned sha256, and
   point the plugin at it with `FLUTTER_WEBRTC_LIBWEBRTC_DIR`, which it supports.
3. **cargokit ignores `rust-toolchain.toml`.** The app builds the core with `rustup run stable`, so the compiler is
   whatever `stable` is on the machine, while the core's own tests use the pinned 1.97.0. **M1:** either a two-line
   cargokit patch (honour an environment variable) or install `stable` at a pinned version in CI.
4. **Our Rust glue is the one plugin without Swift Package Manager.** flutter_rust_bridge's `rust_builder` builds the
   core from a CocoaPods script phase, so iOS and macOS builds still need CocoaPods for that one plugin. Flutter
   supports this mixed set-up. CocoaPods has announced that its central repository becomes read-only, which does not
   affect a local podspec like this one, but the direction is away from CocoaPods. **M1:** add a `Package.swift` to
   `rust_builder` that wraps an XCFramework the build makes with cargo, or move to Dart build hooks (the way
   `package:sqlite3` already ships its library). Not a blocker.

Smaller notes:

- `package:sqlite3`'s SQLCipher build links OpenSSL on Linux, Windows and Android (the library is 5.3 MB on Linux). SQLCipher
  has its own BSD-style licence; record both in the app's licence screen (M7).
- The Android debug APK is signed with Flutter's throwaway debug key, like every debug build. It is not the release
  key and holds no secret; real signing is M7.
- The Android build and emulator run only on CI: `dl.google.com` stays blocked in the cloud container (decision 7).
- Linux sizes (release): libwebrtc 24 MB, Flutter engine 17 MB, SQLCipher with OpenSSL 5.3 MB, the app's Dart code 4.9 MB, the
  Rust core 1.0 MB.

## Store decisions applied in M0 (plan §11)

- macOS: the App Sandbox is on in every build. Entitlements: outgoing and incoming network (WebRTC), microphone,
  camera, user-selected files. Microphone and camera usage strings are set on iOS and macOS.
- IDs: iOS and Android `app.hearth.mobile`, macOS and Linux `app.hearth.desktop`; the name people see is Cindrly.
  Android `minSdk` 26, iOS 17.0, macOS 14.0.
- Windows MSIX and the Mac App Store build flavour (`CINDRLY_CHANNEL`) come with the updater in M7; nothing in M0 needs
  them yet.

## What to check in the first CI run

The workflow runs on the push of this branch. Each job writes its results into its summary (the run page). Fill in the
"Pending CI" cells above from them.

1. **core**: green (fmt, clippy, tests, `npm run check`, 10 round-trip rounds).
2. **linux**: green, including "Generated bridge code is up to date" (CI regenerates with flutter_rust_bridge_codegen
   2.13.0; a diff means the generated files differ between machines). Summary shows the `M0 ...` lines; the
   `cindrly-native-linux` artifact has the bundle and a screenshot.
3. **android**: APK built; the summary lists `lib/arm64-v8a/libcindrly_ffi.so`, the SQLCipher library and
   `libjingle_peerconnection_so.so` for each ABI (the step fails if the Rust library is missing).
4. **android-emulator**: the `M0 ...` lines show the Rust call, SQLCipher and WebRTC passing on Android. If the
   emulator does not boot, rerun once before treating it as a real failure.
5. **ios**: the simulator build passes with CocoaPods used for `cindrly_ffi` only (the "Swift Package Manager" part
   of the summary); the `M0 ...` lines from the simulator; the extension size table (with and without the core).
6. **macos**: build passes; summary shows only `cindrly_ffi` through CocoaPods, the app size and the sandbox
   entitlements; the `M0 ...` lines (WebRTC inside the sandbox is the interesting one; finding 1 if it crashes).
7. **windows**: build passes (this also proves the cargokit path in `rust_builder/windows/CMakeLists.txt`); the
   `M0 ...` lines, including `M0 screen sources` (a number, or the error from a runner with no screen to capture).

If a platform fails on a check rather than on set-up, that is the go/no-go signal for that part of the plan; the
fallbacks are in plan §12.
