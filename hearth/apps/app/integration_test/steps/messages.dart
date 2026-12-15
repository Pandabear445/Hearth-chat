// MESSAGES's flow steps (M4 spec §7.3; owned by MESSAGES). Run after SHELL's sign-up, in the order LISTS, MESSAGES,
// TRUST, with the web side in tools/interop/app-flow/messages.mjs. In #general of the web user's server Flow: the app
// sends through its composer, the web user answers, the app reacts to the answer, edits its message and deletes it;
// the web side checks each change arrived.
//
// Every line goes out as `FLOW messages <stage>: ...`; the web side waits on them. When there is no web side, or the
// conversation can't be opened or written in (the server key never arrives), the step says `FLOW messages: skipped
// (<why>)` and the web side stops waiting.
import 'dart:math';

import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/store/database.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/flow.dart';

Future<void> messagesSteps(FlowContext c) async {
  final t = c.tester;
  if (c.invite.isEmpty) {
    c.report('messages', 'skipped (no web side)');
    return;
  }
  final s = c.services.sessions.active!;

  // The conversation. LISTS's steps join Flow through the app's own screens; until they do, join with the invite
  // through the API (the server's own join route) and fetch the bootstrap again, as a reconnect does.
  var general = await _general(t, s, const Duration(seconds: 5));
  if (general == null) {
    final code = Uri.parse(c.invite).pathSegments.last;
    await t.runAsync(() => s.api.post('/invites/$code/join'));
    await t.runAsync(() => s.sync.resync(() => s.api.get('/bootstrap')));
    general = await _general(t, s, const Duration(seconds: 30));
    c.report('messages join', 'through the API (no LISTS step opened Flow)');
  }
  if (general == null) {
    c.report('messages', 'skipped (no #general in Flow)');
    return;
  }
  s.nav.go(ChannelLocation(general.serverId, general.id));
  await waitFor(t, find.byKey(Key('conversation-${general.id}')));

  // Sending waits on the server key (a composer gate) until a member's app shares it.
  final ready = await _until(
    t,
    () => find.byKey(const Key('composer-gate')).evaluate().isEmpty,
    const Duration(minutes: 2),
  );
  if (!ready) {
    final why = find.byKey(const Key('composer-gate')).evaluate().map((e) => (e.widget as Text).data).join();
    c.report('messages', 'skipped (the composer stayed closed: $why)');
    return;
  }

  final token = List.generate(6, (_) => Random.secure().nextInt(36).toRadixString(36)).join();
  final mine = 'hello from the app $token';
  await typeInto(t, 'composer-field', mine);
  await t.sendKeyEvent(LogicalKeyboardKey.enter);
  await waitFor(t, _text(mine));
  final sent = await _until(t, () => _row(mine) != null && !_row(mine)!.startsWith('msg-pending-'), _long);
  expect(sent, isTrue, reason: 'the server took the message');
  c.report('messages send', token);

  // The web user answers (tools/interop/app-flow/messages.mjs).
  final answer = 'web says hi $token';
  await waitFor(t, _text(answer), timeout: _long);
  c.report('messages receive', 'ok');

  // React to the answer from its long-press sheet (quick reactions).
  await _longPress(t, answer);
  await t.tap(find.text('👍').last);
  await t.pump(const Duration(milliseconds: 300));
  final answerRow = _row(answer)!.substring('msg-'.length);
  await waitFor(t, find.byKey(Key('reaction-$answerRow-👍')), timeout: _long);
  c.report('messages react', 'ok');

  // Edit the app's own message: Up in an empty composer edits the last one.
  await t.tap(find.byKey(const Key('composer-field')));
  await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
  await waitFor(t, find.byKey(const Key('edit-bar')));
  final edited = 'edited by the app $token';
  await typeInto(t, 'composer-field', edited);
  await t.sendKeyEvent(LogicalKeyboardKey.enter);
  await waitFor(t, _text(edited), timeout: _long);
  c.report('messages edit', 'ok');

  // Delete it (confirmed).
  await _longPress(t, edited);
  final del = find.widgetWithText(ListTile, 'Delete');
  await t.ensureVisible(del.last);
  await t.pump(const Duration(milliseconds: 200));
  await t.tap(del.last);
  await t.pump(const Duration(milliseconds: 300));
  await waitFor(t, find.widgetWithText(FilledButton, 'Delete'));
  await t.tap(find.widgetWithText(FilledButton, 'Delete').last);
  final gone = await _until(t, () => _text(edited).evaluate().isEmpty, _long);
  expect(gone, isTrue, reason: 'the deleted message left the list');
  c.report('messages delete', 'ok');
}

const _long = Duration(seconds: 60);

Finder _text(String s) => find.textContaining(s, findRichText: true);

/// The key (`msg-<id>`) of the row that shows [text].
String? _row(String text) {
  final rows = find.ancestor(
    of: _text(text),
    matching: find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('msg-'),
    ),
  );
  final e = rows.evaluate().firstOrNull;
  return e == null ? null : (e.widget.key! as ValueKey<String>).value;
}

Future<void> _longPress(WidgetTester t, String text) async {
  final f = _text(text).first;
  await t.ensureVisible(f);
  await t.pump();
  await t.longPress(f);
  await t.pump(const Duration(milliseconds: 400));
}

Future<bool> _until(WidgetTester t, bool Function() ok, Duration timeout) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) return false;
    await t.pump(const Duration(milliseconds: 100));
  }
  return true;
}

/// #general of the web user's server Flow, once this device has it.
Future<Channel?> _general(WidgetTester t, AppSession s, Duration within) async {
  final end = DateTime.now().add(within);
  while (true) {
    final found = await t.runAsync(() async {
      final servers = await (s.db.select(s.db.servers)..where((x) => x.name.equals('Flow'))).get();
      if (servers.isEmpty) return null;
      final ch = await (s.db.select(
        s.db.channels,
      )..where((x) => x.serverId.equals(servers.first.id) & x.name.equals('general'))).get();
      return ch.firstOrNull;
    });
    if (found != null || DateTime.now().isAfter(end)) return found;
    await t.pump(const Duration(milliseconds: 250));
  }
}
