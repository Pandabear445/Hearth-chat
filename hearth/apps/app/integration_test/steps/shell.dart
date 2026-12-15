// SHELL's flow steps (M4 spec §7.3): server picker → sign up (robot check on) → no gate left open → sign out →
// sign in again.
import 'package:cindrly/app/shell/shells.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/flow.dart';

Future<void> shellSignUp(FlowContext c) async {
  final t = c.tester;
  await typeInto(t, 'server-field', c.server);
  await tapKey(t, 'server-continue');
  await waitFor(t, find.text('Welcome back'));
  c.report('server picker', c.server);

  await tapKey(t, 'to-register');
  await typeInto(t, 'username', c.username);
  await typeInto(t, 'password', c.password);
  await typeInto(t, 'confirm', c.password);
  await tapKey(t, 'tos');
  await tapKey(t, 'register');
  await waitFor(t, find.byType(AppShell), timeout: const Duration(minutes: 3));
  expect(find.byKey(const Key('form-error')), findsNothing);
  c.report('sign up', c.username);

  // TRUST's A15 welcome card is a full-screen gate right after sign-up: close it before the packages' steps type or
  // tap anything (trustSteps closes it too if it shows up later).
  final welcome = find.byKey(const Key('welcome-done'));
  for (var i = 0; i < 100 && welcome.evaluate().isEmpty; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  if (welcome.evaluate().isNotEmpty) {
    await tapKey(t, 'welcome-done');
    c.report('welcome', 'dismissed');
  }
}

Future<void> shellSignOutAndIn(FlowContext c) async {
  final t = c.tester;
  final s = c.services.sessions.active!;
  expect(s.username, c.username);

  // Sign out from A10 (the user panel on desktop).
  await tapKey(t, 'user-panel');
  await waitFor(t, find.byTooltip('Sign out of ${c.username}'));
  await t.tap(find.byTooltip('Sign out of ${c.username}').first);
  await t.pump(const Duration(milliseconds: 300));
  await waitFor(t, find.text('Sign out'));
  await t.tap(find.text('Sign out').last);
  await waitFor(t, find.text('Choose a server'), timeout: const Duration(minutes: 1));
  expect(c.services.registry.accounts, isEmpty);
  c.report('sign out');

  // Sign in again from the recent server.
  await waitFor(t, find.byKey(const Key('server-field')));
  await tapKey(t, 'server-continue');
  await waitFor(t, find.text('Welcome back'));
  await typeInto(t, 'username', c.username);
  await typeInto(t, 'password', c.password);
  await tapKey(t, 'login');
  await waitFor(t, find.byType(AppShell), timeout: const Duration(minutes: 3));
  c.report('sign in', c.username);
}
