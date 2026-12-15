// LISTS's test world: an account with LISTS registered, its database filled through the real reducers from a
// bootstrap like the server's, presence, read markers and notification levels, a scripted server, and a fixed clock.
import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/cindrly_app.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/api/transport.dart';
import 'package:cindrly/features/home/lists_ui.dart';
import 'package:cindrly/features/home/register.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/harness.dart';

/// Saturday 14 March 2026, 3:30 PM (UTC): every time in the lists is shown against this.
final fixedNow = DateTime.utc(2026, 3, 14, 15, 30);
int ago({int days = 0, int hours = 0, int minutes = 0}) =>
    fixedNow.subtract(Duration(days: days, hours: hours, minutes: minutes)).millisecondsSinceEpoch;

const me = 'u_robin';

/// Two servers (one owned), a group chat, three DMs, friends in each state.
Map<String, dynamic> fixtureBoot() => {
  'me': {'id': me, 'username': 'robin', 'displayName': 'Robin', 'status': 'online'},
  'users': {
    'u_ash': {
      'username': 'ash',
      'profile': {
        'displayName': 'Ash Kettle',
        'bio': 'Bakes bread, fixes bikes.',
        'customStatus': {'emoji': '', 'text': 'Out walking'},
      },
    },
    'u_bea': {
      'username': 'bea',
      'profile': {'displayName': 'Bea'},
    },
    'u_cy': {'username': 'cy'},
    'u_dee': {
      'username': 'dee',
      'profile': {'displayName': 'Dee Moss'},
    },
    'u_eli': {'username': 'eli'},
    'u_fox': {'username': 'fox', 'bot': true},
  },
  'servers': [
    {
      'id': 's_ember',
      'name': 'Ember Hall',
      'ownerId': 'u_ash',
      'kind': 'server',
      'myPerms': 1 << 8,
      'categoryOrder': ['cat:Text', 'cat:Projects', 'cat:Voice'],
      'channels': [
        {'id': 'c_general', 'name': 'general', 'type': 'text', 'position': 0},
        {'id': 'c_random', 'name': 'random', 'type': 'text', 'position': 1},
        {'id': 'c_news', 'name': 'announcements', 'type': 'text', 'position': 2},
        {'id': 'c_garden', 'name': 'garden', 'type': 'text', 'category': 'Projects', 'position': 3},
        {'id': 'c_lounge', 'name': 'Lounge', 'type': 'voice', 'position': 4},
      ],
      'memberIds': [me, 'u_ash', 'u_bea', 'u_cy', 'u_dee', 'u_fox'],
      'nicknames': {'u_cy': 'Cyrus'},
    },
    {
      'id': 's_kiln',
      'name': 'Kiln Club',
      'ownerId': me,
      'kind': 'server',
      'myPerms': 1 << 30,
      'channels': [
        {'id': 'c_kiln', 'name': 'general', 'type': 'text', 'position': 0},
      ],
      'memberIds': [me, 'u_eli'],
    },
    {
      'id': 'g_trip',
      'name': '',
      'ownerId': me,
      'kind': 'group',
      'channels': [
        {'id': 'c_trip', 'name': 'chat', 'type': 'text', 'position': 0},
      ],
      'memberIds': [me, 'u_ash', 'u_bea', 'u_dee'],
      'lastMessageAt': ago(days: 1, hours: 2),
    },
  ],
  'dms': [
    {'id': 'd_ash', 'userId': 'u_ash', 'lastMessageAt': ago(minutes: 12)},
    {'id': 'd_bea', 'userId': 'u_bea', 'lastMessageAt': ago(days: 3)},
    {'id': 'd_eli', 'userId': 'u_eli', 'lastMessageAt': ago(days: 400)},
  ],
  'relationships': [
    {'userId': 'u_ash', 'direction': 'mutual'},
    {'userId': 'u_bea', 'direction': 'mutual'},
    {'userId': 'u_dee', 'direction': 'mutual'},
    {'userId': 'u_cy', 'direction': 'incoming'},
    {'userId': 'u_eli', 'direction': 'outgoing'},
  ],
};

/// Presence as user:presence sends it.
const fixturePresence = [
  {'id': 'u_ash', 'presence': 'online'},
  {'id': 'u_bea', 'presence': 'idle'},
  {'id': 'u_dee', 'presence': 'dnd'},
  {'id': 'u_fox', 'presence': 'online'},
];

/// Read markers (GET /me/unread's states) and levels (GET /me/notify's prefs), as the rows they become.
final fixtureReads = <Map<String, dynamic>>[
  {'conv': 'd:d_ash', 'lastReadId': 'm1', 'unread': 2, 'mentions': 2},
  {'conv': 'c:c_random', 'lastReadId': 'm1', 'unread': 4, 'mentions': 0},
  {'conv': 'c:c_general', 'lastReadId': 'm1', 'unread': 3, 'mentions': 1},
  {'conv': 'c:c_kiln', 'lastReadId': 'm1', 'unread': 5, 'mentions': 0},
  {'conv': 'c:c_trip', 'lastReadId': 'm1', 'unread': 1, 'mentions': 1},
];
final fixturePrefs = <Map<String, dynamic>>[
  {'target': 's:s_kiln', 'level': 'none'},
  {'target': 'c:c_news', 'level': 'mentions'},
];

/// Fills [s]'s database the way a sign-in would, through Sync's reducers.
Future<void> seed(AppSession s, {Map<String, dynamic>? boot, bool reads = true, bool presence = true}) async {
  await s.sync.applyBootstrap(boot ?? fixtureBoot());
  if (reads) {
    for (final r in fixtureReads) {
      await s.sync.applyRow('readState', r);
    }
    for (final p in fixturePrefs) {
      await s.sync.applyRow('notifyPref', p);
    }
  }
  if (presence) await s.sync.apply('user:presence', fixturePresence);
}

FakeTransport transportOf(Session s) => s.api.transport as FakeTransport;

/// A request's path without the API prefix.
String pathOf(Req r) => Uri.decodeComponent(r.url.path.startsWith('/api/') ? r.url.path.substring(4) : r.url.path);

/// Answers with [f], or 404 where it has no answer.
void routeTo(FakeTransport t, HttpReply? Function(Req r) f) =>
    t.route = (r) => f(r) ?? json(404, {'error': 'Not found.'});

/// The whole app (CindrlyApp, so the real shells place LISTS's panes) at [at], with LISTS registered and the fixture
/// in the database. [route] answers the server's requests.
Future<(TestWorld, AppSession)> pumpLists(
  WidgetTester tester, {
  NavLocation at = const HomeLocation(),
  Brightness brightness = Brightness.dark,
  Map<String, dynamic>? boot,
  bool reads = true,
  HttpReply? Function(Req r)? route,
}) async {
  final world = TestWorld.create();
  late AppSession s;
  await tester.runAsync(() async {
    s = await world.addAccount();
    routeTo(transportOf(s), (r) => route?.call(r) ?? defaultRoute(r));
    registerLists(s, watchIdle: false);
    await seed(s, boot: boot, reads: reads);
    await world.services.prefs.setThemeMode(brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light);
  });
  s.nav.go(at);
  await tester.pumpWidget(
    ListsClockScope(
      clock: () => fixedNow,
      child: CindrlyApp(services: world.services, start: false, ownTitleBar: false, openExternal: (_) async {}),
    ),
  );
  await settleLists(tester);
  addTearDown(() async {
    // The lists hold database streams: take the screens down first, then close the session and its database.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(world.dispose);
  });
  return (world, s);
}

/// Lets database work started from the UI finish: the lists' streams hop between fake time (timers, frames) and
/// real time (the database) a few times before the screen shows the result.
Future<void> settleLists(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await settle(tester);
}

/// The fixture's own answers for the refresh LISTS makes at start (so it changes nothing).
HttpReply? defaultRoute(Req r) {
  if (r.method == 'GET' && pathOf(r) == '/me/unread') {
    return json(200, {
      'states': {
        for (final x in fixtureReads) x['conv']: {...x}..remove('conv'),
      },
    });
  }
  if (r.method == 'GET' && pathOf(r) == '/me/notify') {
    return json(200, {
      'prefs': {
        for (final p in fixturePrefs) p['target']: {'level': p['level']},
      },
      'settings': {},
    });
  }
  return null;
}
