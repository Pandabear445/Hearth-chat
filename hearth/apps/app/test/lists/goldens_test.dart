// LISTS's goldens (M4 spec §7.1): every list screen in the real shells, on desktop, tablet and phone, dark and light,
// plus 1.5× text, from the fixture in support.dart at a fixed clock.
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/app/shell/shells.dart' show TabletShell;
import 'package:cindrly/core/api/transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/golden.dart';
import '../support/harness.dart';
import 'support.dart';

Future<void> _at(WidgetTester tester, GoldenCase c, NavLocation at, {OverlayLocation? overlay}) async {
  final (_, s) = await pumpLists(tester, at: at, brightness: c.brightness, route: _invite);
  if (overlay != null) {
    s.nav.openOverlay(overlay);
    await settleLists(tester);
  }
}

Future<void> _tapKey(WidgetTester tester, String k) async {
  final f = find.byKey(Key(k)).first;
  await tester.ensureVisible(f);
  await tester.tap(f);
  await settleLists(tester);
}

/// The invite preview the join golden shows.
HttpReply? _invite(Req r) => pathOf(r) == '/invites/AbC123xy'
    ? json(200, {'serverId': 's_new', 'name': 'Pottery Night', 'memberCount': 12, 'alreadyMember': false})
    : null;

void main() {
  // L1 rail, L3 channel list, L8 members (phone: the Home tab with the server's channels; a channel itself is a
  // conversation page, MESSAGES's).
  goldenMatrix(
    'L3_channels',
    (t, c) => _at(
      t,
      c,
      c.ff == TestFF.phone ? const ServerHomeLocation('s_ember') : const ChannelLocation('s_ember', 'c_general'),
    ),
  );

  // L8 on its own: the member list opened from a channel's header where it is not shown beside the conversation
  // (a tablet, an iPad upright). Desktop shows it in L3_channels; a phone opens it as its own page.
  goldenMatrix(
    'L8_members',
    (t, c) async {
      await _at(t, c, const ChannelLocation('s_ember', 'c_general'));
      ShellScope.of(t.element(find.byType(TabletShell))).toggleMembers();
      await settleLists(t);
    },
    formFactors: const [TestFF.tablet, TestFF.tabletPortrait],
    textScaleVariant: false,
  );

  // The shells at the in-between sizes (a phone sideways is still a phone: the server's channels on the Home tab).
  goldenMatrix(
    'L3_channels',
    (t, c) => _at(
      t,
      c,
      c.ff == TestFF.phoneSideways
          ? const ServerHomeLocation('s_ember')
          : const ChannelLocation('s_ember', 'c_general'),
    ),
    formFactors: TestFF.between,
    textScaleVariant: false,
  );

  // L2 Home with L4's DM list beside it (phone: the Home tab, rail and lists).
  goldenMatrix('L2_home', (t, c) => _at(t, c, const HomeLocation()));

  // L2 for a new account: Get started.
  goldenMatrix('L2_home_empty', (t, c) async {
    await pumpLists(
      t,
      brightness: c.brightness,
      reads: false,
      boot: {
        'me': {'id': me, 'username': 'robin'},
        'servers': [],
        'dms': [],
        'relationships': [],
      },
    );
  }, textScaleVariant: false);

  // L4 on phones: the Messages tab.
  goldenMatrix('L4_messages', (t, c) async {
    await pumpLists(t, brightness: c.brightness);
    await t.tap(find.text('Messages').last);
    await settleLists(t);
  }, formFactors: const [TestFF.phone]);

  // L7 friends: online, then pending.
  goldenMatrix('L7_friends', (t, c) => _at(t, c, const FriendsLocation()));
  goldenMatrix('L7_friends_pending', (t, c) async {
    // Phones open Friends from the Home tab's Friends row.
    await _at(t, c, const FriendsLocation());
    await _tapKey(t, 'friends-tab-pending');
  }, textScaleVariant: false);

  // L5 join, L6 create (the Add a server dialog's two ways).
  goldenMatrix('L5_join', (t, c) async {
    await _at(t, c, const HomeLocation(), overlay: const InviteLocation('AbC123xy'));
    await t.pump(const Duration(milliseconds: 400));
    await settleLists(t);
  }, textScaleVariant: false);
  goldenMatrix('L6_add_server', (t, c) async {
    await _at(t, c, const HomeLocation());
    await _tapKey(t, 'rail-add');
  }, textScaleVariant: false);

  // L9 the profile card.
  goldenMatrix('L9_profile', (t, c) => _at(t, c, const HomeLocation(), overlay: const ProfileLocation('u_ash')));

  // L10 my profile, L11 notifications (Settings).
  goldenMatrix(
    'L10_my_profile',
    (t, c) => _at(t, c, const HomeLocation(), overlay: const SettingsLocation(SettingsSection.myProfile)),
    textScaleVariant: false,
  );
  goldenMatrix(
    'L11_notifications',
    (t, c) => _at(t, c, const HomeLocation(), overlay: const SettingsLocation(SettingsSection.notifications)),
    textScaleVariant: false,
  );

  // L3 L14: the server menu.
  goldenMatrix(
    'L3_server_menu',
    (t, c) async {
      await _at(t, c, const ChannelLocation('s_ember', 'c_general'));
      await _tapKey(t, 'server-header');
    },
    formFactors: const [TestFF.desktop, TestFF.tablet],
    textScaleVariant: false,
  );

  // Notifications (the inbox).
  goldenMatrix('inbox', (t, c) => _at(t, c, const InboxLocation()), textScaleVariant: false);
}
