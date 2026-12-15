# cindrly_ffi and Swift Package Manager (M0 finding 4)

**Status after M1: not moved. `cindrly_ffi` still builds through CocoaPods on iOS and macOS; every other plugin uses
Swift Package Manager (SwiftPM).** Flutter 3.50 supports this mixed set-up, and M0's CI runs show it works on both
platforms. This note says why the move was not made in M1, and how to make it.

## Why it is not a small change

`app/rust_builder` is flutter_rust_bridge's cargokit glue. On iOS and macOS, `cindrly_ffi.podspec` does two things
that SwiftPM has no direct equivalent for:

1. **It runs cargo during the Xcode build.** A CocoaPods `script_phase` (`cargokit/build_pod.sh`, before compile)
   builds `libcindrly_ffi.a` for the exact SDK and architectures Xcode is building. A Swift package has no script
   phases. Its only build-time hook is a build-tool plugin, which runs in a sandbox: no network, and writes only to
   its own work folder. cargo needs `~/.cargo` and the rustup toolchains outside that folder, and has to fetch crates
   on a cold cache. A plugin's outputs are also treated as sources and resources to compile, not as static libraries
   to link.
2. **It force-loads the static library** (`OTHER_LDFLAGS = -force_load .../libcindrly_ffi.a`). Dart finds the Rust
   functions with `dlsym` at run time, and nothing in the app references them at link time, so without `-force_load`
   the linker drops them all. In a Swift package this needs `linkerSettings: .unsafeFlags([...])`. SwiftPM refuses
   unsafe flags in some dependency set-ups, so it has to be checked against the package Flutter generates
   (`FlutterGeneratedPluginSwiftPackage`).

So the move means building the library **before** Xcode resolves the packages, not during the build. That changes
how the app is built on two platforms. Only a Mac can check it, and this environment has none. The iOS and macOS CI
jobs only run on a push, and milestone M1 work is not pushed. An unverified change to the app's build is a worse
state than the working mixed set-up.

## How to do it (recommended: XCFramework as a binary target)

1. `apps/tool/build-xcframework.sh`: `cargo build --release -p cindrly_ffi` for `aarch64-apple-ios`,
   `aarch64-apple-ios-sim`, `x86_64-apple-ios`, `aarch64-apple-darwin` and `x86_64-apple-darwin`. Join the simulator
   and macOS pairs with `lipo`, then run `xcodebuild -create-xcframework -library ... -headers core/crates/cindrly-ffi/include`.
   Use the pinned toolchain from `core/rust-toolchain.toml`, which also settles M0 finding 3 for Apple platforms.
2. `rust_builder/ios/cindrly_ffi/Package.swift` and `rust_builder/macos/cindrly_ffi/Package.swift`: a
   `.binaryTarget(name: "CindrlyFfi", path: "../../build/CindrlyFfi.xcframework")` plus a small C target, so the
   symbols are kept. Use an exported `cindrly_ffi_keep()` that the target calls, which avoids `-force_load` and
   unsafe flags. Keep the podspec for `flutter config --no-enable-swift-package-manager`.
3. CI (`cindrly-native.yml`, jobs ios and macos): run the script before `flutter build`. Then check that the
   "Swift Package Manager" part of each summary lists no CocoaPods plugin, and that the integration test still prints
   `M0 rust: ...`.
4. Local use: `flutter run -d macos` needs the script to have run once. A missing XCFramework must fail with a
   message that names the script.

Another route is Dart build hooks (`hook/build.dart` with code assets), the way `package:sqlite3` ships SQLCipher.
It removes the platform glue entirely, but flutter_rust_bridge 2.13 and cargokit do not use it yet. It is worth
looking at again when flutter_rust_bridge supports it.

Owner of the change: the app/build track (M4 at the latest, before the store builds in M7). It touches only
`app/rust_builder`, `apps/tool` and the iOS/macOS CI jobs, not the Rust core.
