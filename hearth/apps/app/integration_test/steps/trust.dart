// TRUST's flow steps (M4 spec §7.3; owned by TRUST). Run after SHELL's sign-up, in the order LISTS, MESSAGES, TRUST,
// with the web side in tools/interop/app-flow/trust.mjs, which checks the server's copy of what these steps did:
//   A15 the welcome card (dismissed here if no step before did), the KeyRunner holding the account's keys,
//   S8 the word filter saved sealed through Privacy & safety and opened again from the server's copy,
//   S1 the safety number with the web user (in the invite's server), "Numbers match",
//   S7 block and S6 report through the moderation service.
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/filter/filter_service.dart';
import 'package:cindrly/core/keys/key_runner.dart';
import 'package:cindrly/core/moderation/moderation_service.dart';
import 'package:cindrly/core/trust/trust_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/flow.dart';

Future<void> trustSteps(FlowContext c) async {
  final t = c.tester;
  final s = c.services.sessions.active!;

  // A15: the one-time card (a step before may have closed it already).
  final welcome = find.byKey(const Key('welcome-done'));
  for (var i = 0; i < 100 && welcome.evaluate().isEmpty; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  if (welcome.evaluate().isNotEmpty) {
    await tapKey(t, 'welcome-done');
    c.report('trust welcome', 'dismissed');
  }

  // The KeyRunner holds the account's server keys (cindrly-keys' KeyStore, plan §6's open item).
  final runner = s.service<KeyRunner>();
  for (var i = 0; i < 300 && !identical(s.account.keys, runner); i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  expect(identical(s.account.keys, runner), isTrue, reason: 'the KeyRunner took over the account’s keys');
  c.report('trust keys', 'KeyRunner');

  // S8: Privacy & safety → Word filter, saved sealed, then opened again from the server's copy.
  if (!identical(c.services.sessions.active, s)) {
    c.report('trust session lost', '${c.services.sessions.signedOut.value?.reason} ${s.account.log.join(' | ')}');
    fail('the session closed during TRUST’s steps');
  }
  const privacy = SettingsLocation(SettingsSection.privacy);
  s.nav.openOverlay(privacy);
  await typeInto(t, 'wf-list', 'flowword');
  final save = find.text('Save word filter');
  await waitFor(t, save);
  await t.ensureVisible(save);
  await t.pump();
  await t.tap(save);
  final filter = s.service<FilterService>();
  for (var i = 0; i < 300 && filter.at == 0; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.runAsync(filter.load);
  expect(filter.mine.words, ['flowword']);
  expect(filter.unreadable, isFalse);
  s.nav.closeOverlay(privacy);
  await t.pump(const Duration(milliseconds: 300));
  c.report('trust word filter', 'saved and reopened');

  // The web user: in the invite's server (joined here when no step before did).
  String? other;
  Future<void> findOther() async {
    final rows = await s.db.select(s.db.members).get();
    other = rows.map((r) => r.userId).where((id) => id != s.userId).firstOrNull;
  }

  await t.runAsync(findOther);
  if (other == null && c.invite.isNotEmpty) {
    final code = RegExp(r'([A-Za-z0-9_-]+)/?$').firstMatch(c.invite)!.group(1)!;
    await t.runAsync(() => s.account.join(code));
    await t.runAsync(findOther);
  }
  if (other == null) {
    c.report('trust safety number', 'skipped (no web user)');
    return;
  }
  final webUser = other!;

  // S1: the safety number with them, and "Numbers match".
  await s.service<TrustActions>().openSafetyNumber(webUser);
  await waitFor(t, find.byKey(const Key('safety-digits')));
  final digits = find.descendant(of: find.byKey(const Key('safety-digits')), matching: find.byType(Text));
  final groups = [
    for (final e in digits.evaluate())
      if (RegExp(r'^\d{5}$').hasMatch((e.widget as Text).data ?? '')) (e.widget as Text).data!,
  ];
  expect(groups, hasLength(12));
  c.report('trust safety number', groups.join(' '));
  await tapKey(t, 'safety-confirm');
  final trust = s.service<TrustService>();
  for (var i = 0; i < 100 && trust.trustOf(webUser) != UserTrust.ok; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  expect(trust.trustOf(webUser), UserTrust.ok);
  c.report('trust verified', webUser);

  // S7 and S6 through the moderation service (the screens are covered by the widget tests).
  final mod = s.service<ModerationService>();
  await t.runAsync(() => mod.block(webUser));
  c.report('trust block', webUser);
  await t.runAsync(() async {
    final subject = await mod.subject(ReportLocation(userId: webUser), instance: s.config.value.name);
    await mod.sendReport(subject: subject, category: 'spam', details: 'flow test', evidence: const [], toServer: false);
  });
  c.report('trust report', webUser);
  await t.pump(const Duration(seconds: 7)); // toasts
}
