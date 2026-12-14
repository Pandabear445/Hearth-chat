# Judgement: flutter vs rust-native vs kmp  (scores 1-10, higher = better; "crypto risk" scored as LOW risk = high score)

| Criterion | Flutter + Rust core (FRB) | Rust core + SwiftUI + Compose MP | KMP / Compose MP everywhere + Rust crypto |
|---|---|---|---|
| Time to usable MVP on all 4 | 8 (70-98 ad, likely 90-120 real) | 4 (96-131 ad, 3 UI stacks, Apple UI only via CI) | 5 (103-137 ad, 5-7 months) |
| Long-term maintainability | 7 (1 UI, 1 core, 2 langs) | 4 (Rust+Swift+Kotlin, 1.5-2x per web feature) | 6 (1 UI, but Rust+Kotlin+Swift ext; Gobley pre-1.0) |
| Native feel | 6 (good on mobile, custom-drawn on desktop) | 9 Apple / 6 Windows (JVM) | 5 (CMP-iOS weakest; JVM desktop 90-130 MB) |
| Crypto correctness risk | 8 (crypto+trust rules in one small Rust core) | 8 (crypto+key manager+client in Rust; most shared) | 7 (crypto in Rust but secure.js trust port in Kotlin: split across 2 langs) |
| Calls quality | 7 (flutter_webrtc = libwebrtc on all 4, one API) | 8 (direct libwebrtc each platform) | 5 (own CallEngine x3 backends, iOS via cinterop, webrtc-java unproven screen share) |
| Testability in Linux container + CI | 9 (Linux desktop target = real app UI testable here) | 6 (SwiftUI/CallKit only on macOS CI, 10-20 min loop) | 7 (~90% on JVM; iOS UI only on CI) |
| Store fit | 9 | 9 | 8 (CMP-iOS accessibility/text input review risk) |
| **Total /70** | **54** | **44 (Apple 47)** | **43** |

## Winner: Flutter + Rust crypto core (flutter_rust_bridge)
Reasons:
1. Only option with ONE UI codebase that is also runnable and screenshot-testable in the Linux container (Flutter Linux target under Xvfb), which matters most for an AI-built, no-Mac, solo project. iOS/macOS bugs are mostly reproduced on Linux because the widget tree is identical.
2. Same crypto strategy as the others (Rust, libcrux ML-KEM primary + RustCrypto ml-kem as CI cross-check), so no crypto-risk penalty for choosing it.
3. flutter_webrtc gives one call API over libwebrtc on all 4 platforms; KMP must write and maintain 3 backends.
4. Cheapest MVP and lowest per-feature cost later (the native apps WILL drift from web; drift cost dominates long-term).
5. Repo placement checked: _config.yml excludes only hearth/ (plus README/LICENSE), so a top-level apps/ (rust-native, kmp) would be published to GitHub Pages; hearth/apps/ is correct. BUT hearth/ is the Docker build context (hearth-image.yml context: hearth) and hearth/.dockerignore excludes desktop/mobile/test but not apps -> add `apps` to hearth/.dockerignore in M0 or the server image bloats with Rust/Flutter sources/builds.
Main weakness: desktop "native feel". Mitigate with real native integration (system menu bar via PlatformMenuBar, tray, native notifications, window chrome, platform shortcuts, adaptive Cupertino/Material per platform; optionally macos_ui/fluent_ui styling) rather than pretending pixels are AppKit/WinUI.

## Grafts
From rust-native:
- Move MORE into the Rust core than Flutter proposes: the full secure.js key manager incl. group-key rotation after kick, plus a `render` module porting the markdown + link/attachment URL filters as security controls (cindrly-render). Keep the core network-free as Flutter says; Dart does transport.
- Vector generation must stub crypto.subtle.generateKey (ephemeral keys bypass getRandomValues), not only seed RNG.
- Negative vectors: tampering, lower epochs, PQ-downgrade attempts, out-of-range ML-KEM keys, rejected on both sides.
- Rust CLI bot + Dockerized hearth server in the live E2E (in addition to Flutter's headless Dart client) so protocol tests don't depend on UI.
- Reject webrtc-rs (no AEC/AGC/NS, browser-interop risk) - keep libwebrtc.
- M0 spike gate with go/no-go (FRB on all 4 via CI, flutter_webrtc on Windows incl. screen share, SQLCipher, NSE memory limit with Rust core linked).
- Open-questions list for the owner (server work FCM/VoIP/delta, App Store vs Developer ID for Mac, empty trust pins, min OS: iOS 17 / macOS 14 / Android 8 / Win10).
- Evaluate Dart socket_io_client against an own Engine.IO v4/Socket.IO v5 client; own client if any gap (binary acks, reconnect semantics).
From kmp:
- Trust-on-first-use + safety-number screen in MVP for empty pins (Flutter only "documents" it).
- Vector files record SHA-256 of producing e2ee.js (drift alarm per-file).
- Store checklist details: Apple 1.2 UGC filter + accepted terms, reviewer demo server, Play Data safety form, existing delete-account.html as deletion URL.
- Each top risk gets a written fallback (e.g. FRB problem -> plain C ABI via cbindgen + dart:ffi; flutter_callkit_incoming abandoned -> thin own Swift CallKit plugin).
- Keep platform-channel code (ios/, macos/, windows/ runners) minimal so ~90% is tested on Linux.
- Container prerequisites: no /dev/kvm (emulators CI-only); allow dl.google.com/maven.google.com for Android builds.

## Adjustments to the Flutter plan
- Treat 70-98 agent-days as optimistic; budget ~90-120 (others' estimates for the same protocol scope are 96-137; M4 chat UI and M6 calls are most likely to overrun).
- Make FCM a pre-public-Play-launch requirement (all three agree), PushKit for killed-app ringing on iOS before iOS 1.0.
- Verify unconfirmed versions (Flutter stable, flutter_callkit_incoming) in M0; require SwiftPM support for every plugin (CocoaPods trunk read-only).
