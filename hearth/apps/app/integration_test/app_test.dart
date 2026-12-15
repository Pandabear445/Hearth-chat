// ignore_for_file: avoid_print (the results go to the CI log on purpose)

// Runs on every CI platform (and locally: flutter test integration_test -d linux, under xvfb-run when headless).
// Proves the app can call the Rust core there, and runs the other M0 go/no-go checks (docs/NATIVE-M0-GONOGO.md).
import 'dart:io';

import 'package:cindrly/checks.dart';
import 'package:cindrly/features/settings/diagnostics_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cindrly/src/rust/api/smoke.dart';
import 'package:cindrly/src/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => RustLib.init());

  // Results go to the test log as "M0 <name>: <result>" lines, which CI copies into the job summary.
  void report(String name, Object result) => print('M0 $name: $result');

  test('Rust core answers', () {
    expect(coreVersion(), startsWith('cindrly-core '));
    report('platform', platformLabel());
    report('rust core', coreVersion());
  });

  test('Argon2id in Rust matches the web client', () async {
    final keys = await checkRustKdf();
    expect(keys.authKeyHex, smokeAuthKey);
    report('argon2id ms', keys.millis);
  });

  test('SQLCipher opens an encrypted database', () async {
    report('sqlcipher', await checkSqlcipher());
  });

  // Each step goes to the log ("webrtc step: ..."), so a hang or a crash in libwebrtc shows where it happened. The
  // check has its own 30-second timeouts; the test's timeout is a backstop so the tests after it still run.
  test('WebRTC peer connection and data channel', () async {
    report('webrtc', await checkWebrtcLoopback(log: (s) => print('webrtc step: $s')));
  }, timeout: const Timeout(Duration(minutes: 2)));

  // Only lists sources; nothing is captured. macOS would ask for permission, and phones have no desktopCapturer.
  test('screen-share sources can be listed', () async {
    try {
      report('screen sources', await countShareableScreens());
    } catch (e) {
      // A CI machine may have no screen to capture; the call path still ran and is reported.
      report('screen sources', 'error: $e');
    }
  }, skip: !(Platform.isWindows || Platform.isLinux));

  testWidgets('the diagnostics page shows the Rust result', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    final found = find.textContaining('matches the web client');
    for (var i = 0; i < 600 && found.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(found, findsOneWidget);
    expect(find.text(coreVersion()), findsOneWidget);
  });
}
