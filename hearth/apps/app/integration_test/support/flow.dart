// What the flow test's steps share (M4 spec §7.3): the tester, the real local server's address, the invite link the
// web user made, this run's account, and helpers that wait on the real UI (sign-up runs Argon2id and the robot check,
// so waits are generous but bounded).

import 'package:cindrly/app/app_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FlowContext {
  FlowContext({
    required this.tester,
    required this.services,
    required this.server,
    required this.invite,
    required this.username,
    required this.password,
  });
  final WidgetTester tester;
  final AppServices services;

  /// `http://127.0.0.1:<port>` (CINDRLY_TEST_SERVER).
  final String server;

  /// The web user's invite link (CINDRLY_TEST_INVITE), empty when the run has no web side.
  final String invite;
  final String username;
  final String password;

  /// A line the node side reads from the test’s output (`FLOW <step>: <detail>`).
  /// `print`, not stdout: flutter test forwards the app's print output from the device, not its stdout.
  // ignore: avoid_print
  void report(String step, [String detail = 'ok']) => print('FLOW $step: $detail');
}

/// Pumps until [f] finds something, or fails after [timeout].
Future<void> waitFor(WidgetTester tester, Finder f, {Duration timeout = const Duration(seconds: 90)}) async {
  final end = DateTime.now().add(timeout);
  while (f.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) {
      final shown = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().join(' | ');
      throw TestFailure('Timed out waiting for $f\nOn screen: $shown');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await waitFor(tester, f);
  await tester.ensureVisible(f.first);
  await tester.pump();
  // A route or page still animating out can cover it for a moment: tap only once a pointer would reach it.
  await waitFor(tester, f.hitTestable());
  await tester.tap(f.hitTestable().first);
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> typeInto(WidgetTester tester, String key, String text) async {
  final f = find.byKey(Key(key));
  await waitFor(tester, f);
  await tester.ensureVisible(f.first);
  await tester.enterText(f.first, text);
  await tester.pump();
}
