// Loading the Rust core (cindrly-ffi). In the app the library is bundled by rust_builder and found by default; the
// headless client and tests on Linux point at a built libcindrly_ffi.so instead.
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show ExternalLibrary;

import '../../src/rust/api/proto.dart' as proto;
import '../../src/rust/frb_generated.dart';

bool _ready = false;

Future<void> initRustCore({String? libraryPath}) async {
  if (_ready) return;
  if (libraryPath != null) {
    await RustLib.init(externalLibrary: ExternalLibrary.open(libraryPath));
  } else {
    await RustLib.init();
  }
  _ready = true;
}

/// The robot-check solver for ApiClient, in the Rust core (multithreaded, off the UI isolate).
Future<int> rustCaptchaSolver(String salt, int difficulty) async =>
    (await proto.solveCaptcha(salt: salt, difficulty: difficulty)).toInt();
