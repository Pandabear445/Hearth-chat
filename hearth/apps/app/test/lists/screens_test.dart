// LISTS's screens inside the real shells (M4 spec §2.2 L1-L14): what each shows from the database, what tapping does,
// and the requests it makes.
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/harness.dart';
import 'support.dart';

Finder key(String k) => find.byKey(Key(k));

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f.first);
  await tester.tap(f.first);
  await settleLists(tester);
}

Future<void> longPress(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f.first);
  await tester.longPress(f.first);
  await settleLists(tester);
}

Future<void> type(WidgetTester tester, Finder f, String text) async {
  await tester.enterText(f, text);
  await settleLists(tester);
}

/// Requests made, as "METHOD /path".
List<String> sent(Session s) => [for (final r in transportOf(s).reqs) '${r.method} ${pathOf(r)}'];

void main() {
  group('desktop', () {
    testWidgets('L1 L3 L8: rail, channel list and members for a channel', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(tester, at: const ChannelLocation('s_ember', 'c_general'));
      expect(key('rail-home'), findsOneWidget);
      expect(key('rail-server-s_ember'), findsOneWidget);
      expect(key('rail-server-s_kiln'), findsOneWidget);
      expect(key('rail-server-g_trip'), findsNothing, reason: 'groups are with the DMs');
      expect(key('channel-c_general'), findsOneWidget);
      expect(key('channel-c_garden'), findsOneWidget);
      expect(key('category-Projects'), findsOneWidget);
      expect(find.text('ONLINE — 5'), findsOneWidget);
      expect(find.text('OFFLINE — 1'), findsOneWidget);
      expect(key('member-ash'), findsOneWidget);
      expect(find.text('Cyrus'), findsOneWidget, reason: 'nicknames win');
      expect(key('owner-crown'), findsOneWidget);

      await tap(tester, key('channel-c_random'));
      expect(s.nav.location.value, const ChannelLocation('s_ember', 'c_random'));

      await type(tester, key('member-filter'), 'cyr');
      expect(key('member-cy'), findsOneWidget);
      expect(key('member-ash'), findsNothing);
    });

    testWidgets('L1: a server tile opens its first channel, then the last one read; Home goes home', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(tester);
      await tap(tester, key('rail-server-s_ember'));
      expect(s.nav.location.value, const ChannelLocation('s_ember', 'c_general'));
      await tap(tester, key('channel-c_garden'));
      await tap(tester, key('rail-home'));
      expect(s.nav.location.value, const HomeLocation());
      await tap(tester, key('rail-server-s_ember'));
      expect(s.nav.location.value, const ChannelLocation('s_ember', 'c_garden'));
    });

    testWidgets('L3 L11 L12: server menu marks read and sets the level on the server', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(
        tester,
        at: const ChannelLocation('s_ember', 'c_general'),
        route: (r) => switch ('${r.method} ${pathOf(r)}') {
          'POST /servers/s_ember/read' => json(200, {'states': []}),
          'PUT /me/notify/s:s_ember' => json(200, {'target': 's:s_ember', 'level': 'mentions'}),
          _ => null,
        },
      );
      await tap(tester, key('server-header'));
      await tap(tester, key('menu-mark-read'));
      expect(sent(s), contains('POST /servers/s_ember/read'));

      await tap(tester, key('server-header'));
      await tap(tester, key('menu-notify'));
      await tap(tester, key('notify-mentions'));
      expect(sent(s), contains('PUT /me/notify/s:s_ember'));
      expect(transportOf(s).reqs.last.body, {'level': 'mentions'});
    });

    testWidgets('L3: a channel\'s own level from its menu', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(
        tester,
        at: const ChannelLocation('s_ember', 'c_general'),
        route: (r) => r.method == 'PUT' ? json(200, {'target': 'c:c_random', 'level': 'none'}) : null,
      );
      await longPress(tester, key('channel-c_random'));
      expect(key('notify-default'), findsOneWidget, reason: 'channels can follow the server');
      await tap(tester, key('notify-none'));
      expect(sent(s).last, 'PUT /me/notify/c:c_random');
    });

    testWidgets('L4 L14: DMs and groups, latest first; close a DM', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(tester);
      final order = [
        for (final id in ['conv-d_ash', 'conv-g_trip', 'conv-d_bea', 'conv-d_eli'])
          tester.getTopLeft(find.descendant(of: key('dm-list'), matching: key(id))).dy,
      ];
      expect(order, [...order]..sort());
      expect(
        find.descendant(
          of: find.descendant(of: key('dm-list'), matching: key('conv-g_trip')),
          matching: find.textContaining('Dee Moss'),
        ),
        findsOneWidget,
      );
      await tap(tester, find.descendant(of: key('dm-list'), matching: key('conv-d_ash')));
      expect(s.nav.location.value, const DmLocation('d_ash'));
      await tap(tester, find.descendant(of: key('dm-list'), matching: key('conv-g_trip')));
      expect(s.nav.location.value, const GroupLocation('g_trip', 'c_trip'));

      await longPress(tester, find.descendant(of: key('dm-list'), matching: key('conv-d_bea')));
      await tap(tester, key('menu-close-dm'));
      await settleLists(tester);
      // A write made from the test's fake clock reaches drift's watchers only with the next real one.
      await tester.runAsync(() => s.db.setMeta('poke', '1'));
      await settleLists(tester);
      expect(find.descendant(of: key('dm-list'), matching: key('conv-d_bea')), findsNothing);
    });

    testWidgets('L4: new message picks someone and opens the DM', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(
        tester,
        route: (r) => pathOf(r) == '/dms' ? json(200, {'id': 'd_dee', 'userId': 'u_dee', 'lastMessageAt': 0}) : null,
      );
      await tap(tester, key('new-message'));
      await type(tester, key('people-filter'), 'dee');
      await tap(tester, key('pick-dee'));
      expect(s.nav.location.value, const DmLocation('d_dee'));
      expect(transportOf(s).reqs.last.body, {'userId': 'u_dee'});
    });

    testWidgets('L7: friends tabs, accept, cancel, add by username', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(
        tester,
        at: const FriendsLocation(),
        route: (r) => switch ('${r.method} ${pathOf(r)}') {
          'POST /friends/u_cy/accept' => json(200, {'ok': true}),
          'DELETE /friends/u_eli' => json(200, {'ok': true}),
          'POST /friends' =>
            (r.body as Map)['username'] == 'zed'
                ? json(200, {'ok': true})
                : json(404, {'error': 'No user with that username.'}),
          _ => null,
        },
      );
      // Online: Ash (online), Bea (idle), Dee (dnd).
      expect(key('friend-ash'), findsOneWidget);
      expect(key('friend-dee'), findsOneWidget);
      await tap(tester, key('friends-tab-pending'));
      expect(find.text('cy · Wants to be friends'), findsOneWidget);
      await tap(tester, key('accept-cy'));
      await tap(tester, key('cancel-eli'));
      expect(sent(s), containsAll(['POST /friends/u_cy/accept', 'DELETE /friends/u_eli']));

      await tap(tester, key('friends-tab-add'));
      await type(tester, key('add-friend-name'), 'nobody');
      await tap(tester, key('add-friend-send'));
      expect(find.text('No user with that username.'), findsOneWidget);
      await type(tester, key('add-friend-name'), 'zed');
      await tap(tester, key('add-friend-send'));
      expect(find.text('Friend request sent to zed.'), findsOneWidget);
    });

    testWidgets('L7: remove a friend after asking', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(
        tester,
        at: const FriendsLocation(),
        route: (r) => r.method == 'DELETE' ? json(200, {'ok': true}) : null,
      );
      await tap(tester, key('more-bea'));
      await tap(tester, key('menu-unfriend'));
      expect(find.text('Remove Bea?'), findsOneWidget);
      expect(find.text('You can add them again later.'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Remove friend'));
      expect(sent(s), contains('DELETE /friends/u_bea'));
    });

    testWidgets('L5: join by invite: preview, then join and open the server', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final joined = {
        'id': 's_new',
        'name': 'Pottery Night',
        'ownerId': 'u_eli',
        'channels': [
          {'id': 'c_pots', 'name': 'general', 'type': 'text'},
        ],
        'memberIds': [me, 'u_eli'],
      };
      final (_, s) = await pumpLists(
        tester,
        route: (r) => switch ('${r.method} ${pathOf(r)}') {
          'GET /invites/AbC123xy' => json(200, {
            'serverId': 's_new',
            'name': 'Pottery Night',
            'memberCount': 2,
            'alreadyMember': false,
          }),
          'POST /invites/AbC123xy/join' => json(200, joined),
          'GET /bootstrap' => json(200, {
            ...fixtureBoot(),
            'servers': [...fixtureBoot()['servers'] as List, joined],
          }),
          _ => null,
        },
      );
      await tap(tester, key('rail-add'));
      await tap(tester, key('add-join'));
      await type(tester, key('join-code'), 'https://ember.example/invite/AbC123xy');
      await tester.pump(const Duration(milliseconds: 400));
      await settleLists(tester);
      expect(key('join-preview'), findsOneWidget);
      expect(find.textContaining('Pottery Night'), findsWidgets);
      await tap(tester, key('join-submit'));
      expect(s.nav.location.value, const ChannelLocation('s_new', 'c_pots'));
      expect(key('rail-server-s_new'), findsOneWidget);
    });

    testWidgets('L5: a bad code says so', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      await pumpLists(
        tester,
        route: (r) => pathOf(r).startsWith('/invites/') ? json(404, {'error': 'Invite not found or expired.'}) : null,
      );
      await tap(tester, key('rail-add'));
      await tap(tester, key('add-join'));
      await type(tester, key('join-code'), 'Zzzzzzzz');
      await tester.pump(const Duration(milliseconds: 400));
      await settleLists(tester);
      expect(key('join-error'), findsOneWidget);
    });

    testWidgets('L6: create a server and land in it', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(
        tester,
        route: (r) => '${r.method} ${pathOf(r)}' == 'POST /servers'
            ? json(200, {
                'id': 's_mine',
                'name': 'Robin\'s Place',
                'ownerId': me,
                'channels': [
                  {'id': 'c_mine', 'name': 'general', 'type': 'text'},
                ],
                'memberIds': [me],
              })
            : null,
      );
      await tap(tester, key('rail-add'));
      await tap(tester, key('add-create'));
      await type(tester, key('create-name'), 'Robin\'s Place');
      await tap(tester, key('create-submit'));
      expect(s.nav.location.value, const ChannelLocation('s_mine', 'c_mine'));
      expect(key('rail-server-s_mine'), findsOneWidget);
    });

    testWidgets('invite people: a link to this server', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      await pumpLists(
        tester,
        at: const ChannelLocation('s_ember', 'c_general'),
        route: (r) => pathOf(r) == '/servers/s_ember/invites' ? json(200, {'code': 'AbC123xy'}) : null,
      );
      await tap(tester, key('server-header'));
      await tap(tester, key('menu-invite'));
      expect(
        find.byWidgetPredicate((w) => w is SelectableText && w.data == 'https://ember.example/invite/AbC123xy'),
        findsOneWidget,
      );
    });

    testWidgets('L14: leave a server after asking; owners can\'t', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(
        tester,
        at: const ChannelLocation('s_ember', 'c_general'),
        route: (r) => pathOf(r) == '/servers/s_ember/leave' ? json(200, {'ok': true}) : null,
      );
      await tap(tester, key('server-header'));
      await tap(tester, key('menu-leave'));
      expect(find.text('Leave Ember Hall?'), findsOneWidget);
      expect(find.text('You can rejoin with an invite.'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Leave'));
      expect(s.nav.location.value, const HomeLocation());
      expect(key('rail-server-s_ember'), findsNothing);

      await longPress(tester, key('rail-server-s_kiln'));
      expect(key('menu-mark-read'), findsOneWidget);
      expect(key('menu-leave'), findsNothing);
    });

    testWidgets('L9: the profile card: about, servers in common, Message', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(tester);
      s.nav.openOverlay(const ProfileLocation('u_ash'));
      await settleLists(tester);
      expect(find.text('Ash Kettle'), findsWidgets);
      expect(find.text('Bakes bread, fixes bikes.'), findsOneWidget);
      expect(find.text('Out walking'), findsWidgets);
      expect(find.text('Ember Hall'), findsWidgets);
      await tap(tester, key('profile-message'));
      expect(s.nav.location.value, const DmLocation('d_ash'));
      expect(s.nav.overlays.value, isEmpty);
    });

    testWidgets('L9: someone who isn\'t a friend can be added from the card', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(tester, route: (r) => pathOf(r) == '/friends' ? json(200, {'ok': true}) : null);
      s.nav.openOverlay(const ProfileLocation('u_fox'));
      await settleLists(tester);
      expect(find.text('BOT'), findsOneWidget);
      await tap(tester, key('profile-add-friend'));
      expect(transportOf(s).reqs.last.body, {'username': 'fox'});
    });

    testWidgets('L10 L13: my profile in Settings; status from the user panel', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(
        tester,
        route: (r) => switch ('${r.method} ${pathOf(r)}') {
          'PATCH /me/profile' => json(200, {
            'id': me,
            'username': 'robin',
            'profile': {'displayName': 'Robin Hood'},
          }),
          'PATCH /me/status' => json(200, {'ok': true}),
          _ => null,
        },
      );
      await tap(tester, key('status-line'));
      await tap(tester, key('status-dnd'));
      expect(transportOf(s).reqs.last.body, {'status': 'dnd'});
      expect(find.text('Do not disturb'), findsOneWidget);

      s.nav.openOverlay(const SettingsLocation(SettingsSection.myProfile));
      await settleLists(tester);
      await type(tester, key('profile-display-name'), 'Robin Hood');
      expect(find.text('Robin Hood'), findsWidgets, reason: 'the preview follows the field');
      await tap(tester, key('profile-save'));
      expect(sent(s), contains('PATCH /me/profile'));
      expect(key('profile-saved'), findsOneWidget);
      expect(transportOf(s).reqs.lastWhere((r) => pathOf(r) == '/me/profile').body, {'displayName': 'Robin Hood'});
    });

    testWidgets('L11: Settings → Notifications lists each server\'s level', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(tester);
      s.nav.openOverlay(const SettingsLocation(SettingsSection.notifications));
      await settleLists(tester);
      expect(key('notify-server-s_ember'), findsOneWidget);
      expect(find.descendant(of: key('notify-server-s_kiln'), matching: find.text('Nothing')), findsOneWidget);
      expect(find.textContaining('1 channel or conversation has'), findsOneWidget);
    });

    testWidgets('L2: Home greets, shows recent conversations, friends online, servers', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      await pumpLists(tester);
      expect(find.text('Good afternoon, robin'), findsOneWidget);
      expect(key('home-friend-ash'), findsOneWidget);
      expect(key('home-server-s_ember'), findsOneWidget);
      expect(key('home-get-started'), findsNothing);
    });

    testWidgets('L2: a new account gets the first steps', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      await pumpLists(
        tester,
        reads: false,
        boot: {
          'me': {'id': me, 'username': 'robin'},
          'servers': [],
          'dms': [],
          'relationships': [],
        },
      );
      expect(key('home-get-started'), findsOneWidget);
      expect(find.text('No conversations yet. Start one with a friend or someone from a server.'), findsWidgets);
    });

    testWidgets('inbox: conversations with mentions', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(tester, at: const InboxLocation());
      expect(key('inbox-d_ash'), findsOneWidget);
      expect(key('inbox-c_general'), findsOneWidget);
      await tap(tester, key('inbox-c_general'));
      expect(s.nav.location.value, const ChannelLocation('s_ember', 'c_general'));
    });

    testWidgets('L12: a new message raises the badge; reading clears it', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpLists(tester, at: const ChannelLocation('s_ember', 'c_general'));
      await tester.runAsync(
        () => s.sync.applyRow('readState', {'conv': 'c:c_random', 'lastReadId': 'm1', 'unread': 0, 'mentions': 0}),
      );
      await settleLists(tester);
      final before = tester.widget<Text>(find.descendant(of: key('channel-c_random'), matching: find.text('random')));
      await tester.runAsync(
        () => s.sync.applyRow('readState', {'conv': 'c:c_random', 'lastReadId': 'm1', 'unread': 2, 'mentions': 0}),
      );
      await settleLists(tester);
      final after = tester.widget<Text>(find.descendant(of: key('channel-c_random'), matching: find.text('random')));
      expect(after.style?.fontWeight, FontWeight.w700);
      expect(before.style?.fontWeight, isNot(FontWeight.w700));
    });
  });

  group('phone', () {
    testWidgets('Messages tab lists conversations; Home tab has the rail and lists', (tester) async {
      useWindow(tester, TestFF.phone.size);
      final (_, s) = await pumpLists(tester);
      expect(key('rail-home'), findsOneWidget);
      await tap(tester, find.text('Messages').last);
      expect(key('conv-d_ash'), findsOneWidget);
      await tap(tester, key('conv-d_ash'));
      expect(s.nav.location.value, const DmLocation('d_ash'));
    });
  });
}
