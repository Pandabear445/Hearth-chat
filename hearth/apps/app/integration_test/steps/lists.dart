// LISTS's flow steps (M4 spec §7.3; owned by LISTS). Run after SHELL's sign-up, in the order LISTS, MESSAGES, TRUST, with
// the web side in tools/interop/app-flow/lists.mjs: join the web user's server "Flow" by its invite link (L5), see it
// on the rail with its channels (L1, L3), send the web user a friend request (L7), and come back to the server's
// first channel for MESSAGES.
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/flow.dart';

Future<void> listsSteps(FlowContext c) async {
  final t = c.tester;
  if (c.invite.isEmpty) {
    c.report('join', 'skipped (no web side)');
    return;
  }
  final s = c.services.sessions.active!;

  // L5: Add a server → Join, paste the link, wait for the preview, join.
  await tapKey(t, 'rail-add');
  await tapKey(t, 'add-join');
  await typeInto(t, 'join-code', c.invite);
  await waitFor(t, find.byKey(const Key('join-preview')), timeout: const Duration(seconds: 30));
  await waitFor(t, find.textContaining('Flow'), timeout: const Duration(seconds: 30));
  await tapKey(t, 'join-submit');
  await waitFor(t, find.byKey(const Key('channel-list')), timeout: const Duration(seconds: 60));
  final at = s.nav.location.value;
  expect(at, isA<ChannelLocation>());
  final serverId = (at as ChannelLocation).serverId;
  await waitFor(t, find.byKey(Key('rail-server-$serverId')));
  await waitFor(t, find.descendant(of: find.byKey(const Key('channel-list')), matching: find.text('general')));
  c.report('join', serverId);

  // L7: Home → Friends → Add friend, by the web user's name.
  await tapKey(t, 'rail-home');
  await tapKey(t, 'nav-friends');
  await tapKey(t, 'friends-tab-add');
  await typeInto(t, 'add-friend-name', 'webuser');
  await tapKey(t, 'add-friend-send');
  await waitFor(t, find.byKey(const Key('add-friend-ok')), timeout: const Duration(seconds: 30));
  c.report('friend request', 'webuser');

  // Back to the server (it opens on the channel last read there).
  await tapKey(t, 'rail-server-$serverId');
  await waitFor(t, find.byKey(const Key('channel-list')));
  c.report('lists', 'ok');
}
