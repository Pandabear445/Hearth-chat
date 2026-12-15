// ignore_for_file: avoid_print (the FLOW lines go to the node driver on purpose)

// The flow test (M4 spec §7.3): the real app UI against a real local server. Run by tools/interop/app-flow.mjs:
//   xvfb-run -a flutter test integration_test/flow_test.dart -d linux \
//     --dart-define=CINDRLY_TEST_SERVER=<base> --dart-define=CINDRLY_TEST_INVITE=<link>
// The account's password comes from CINDRLY_FLOW_PASSWORD (so the driver can check no log line contains it). Only
// the device keychain is replaced (an in-memory store: CI has no Secret Service); the Rust core, TLS/HTTP, the
// database and every screen are the app's own.
import 'dart:io';
import 'dart:math';

import 'package:cindrly/app/accounts/account_registry.dart';
import 'package:cindrly/app/accounts/session_manager.dart';
import 'package:cindrly/app/app_services.dart';
import 'package:cindrly/app/bootstrap.dart';
import 'package:cindrly/app/cindrly_app.dart';
import 'package:cindrly/app/platform/window.dart';
import 'package:cindrly/app/prefs.dart';
import 'package:cindrly/core/crypto/rust_core.dart';
import 'package:cindrly/core/net/pinning.dart';
import 'package:cindrly/core/store/secure_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'steps/lists.dart';
import 'steps/messages.dart';
import 'steps/shell.dart';
import 'steps/trust.dart';
import 'support/flow.dart';

const server = String.fromEnvironment('CINDRLY_TEST_SERVER');
const invite = String.fromEnvironment('CINDRLY_TEST_INVITE');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sign up, packages’ steps, sign out, sign in', (tester) async {
    if (server.isEmpty) {
      print('FLOW skipped: no CINDRLY_TEST_SERVER (run tools/interop/app-flow.mjs)');
      return;
    }
    await initRustCore();
    final dir = await Directory.systemTemp.createTemp('cindrly-flow');
    final secure = InMemorySecureStore();
    final pins = PinnedClients(pins: SecurePinStore(secure), hash: rustSpkiHash);
    final registry = AccountRegistry(File('${dir.path}/accounts.json'));
    final sessions = SessionManager(
      SessionEnvironment(
        secure: secure,
        pins: pins,
        solveCaptcha: rustCaptchaSolver,
        supportDir: dir,
        registerPackages: registerPackages,
      ),
      registry,
    );
    final services = AppServices(
      registry: registry,
      secure: secure,
      pins: pins,
      prefs: AppPrefs(File('${dir.path}/prefs.json')),
      window: FakeWindow(),
      sessions: sessions,
    );
    final r = Random.secure();
    final c = FlowContext(
      tester: tester,
      services: services,
      server: server,
      invite: invite,
      username: 'app${List.generate(8, (_) => r.nextInt(10)).join()}',
      password: Platform.environment['CINDRLY_FLOW_PASSWORD'] ?? 'pw-${r.nextInt(1 << 32)}-${r.nextInt(1 << 32)}',
    );

    await tester.pumpWidget(CindrlyApp(services: services, ownTitleBar: true, openExternal: (_) async {}));
    await tester.pump();

    await shellSignUp(c);
    await listsSteps(c);
    await messagesSteps(c);
    await trustSteps(c);
    await shellSignOutAndIn(c);

    c.report('done');
    await services.dispose();
    await dir.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 15)));
}
