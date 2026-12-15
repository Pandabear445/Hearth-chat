// LISTS's rules and queries without widgets: notification levels (the web's notifyLevel), invite links, the list
// queries over a database filled by the real reducers, and ListsService's requests to the server.
import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/lists/invites.dart';
import 'package:cindrly/core/lists/lists_service.dart';
import 'package:cindrly/core/lists/model.dart';
import 'package:cindrly/core/lists/queries.dart';
import 'package:cindrly/core/store/database.dart' show MessagesCompanion, RelationshipsCompanion;
import 'package:cindrly/core/sync/reducers/lists.dart' show ListsMeta;
import 'package:cindrly/features/home/home_page.dart' show greeting;
import 'package:cindrly/features/home/idle_watcher.dart';
import 'package:cindrly/features/home/lists_ui.dart' show shortTime;
import 'package:cindrly/features/home/register.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import 'support.dart';

void main() {
  group('notification levels', () {
    test('own level, else the server\'s, else All; none mutes; timed mutes win', () {
      const all = NotifyPref('all');
      const mentions = NotifyPref('mentions');
      const none = NotifyPref('none');
      expect(effectiveLevel(null, null, 0), NotifyLevel.all);
      expect(effectiveLevel(null, mentions, 0), NotifyLevel.mentions);
      expect(effectiveLevel(all, none, 0), NotifyLevel.all);
      expect(effectiveLevel(const NotifyPref('default'), none, 0), NotifyLevel.muted);
      expect(effectiveLevel(NotifyPref('all', muteUntil: 100), null, 50), NotifyLevel.muted);
      expect(effectiveLevel(NotifyPref('all', muteUntil: 100), null, 150), NotifyLevel.all);
      expect(effectiveLevel(all, NotifyPref('default', muteUntil: 100), 50), NotifyLevel.muted);
    });

    test('the stored column round-trips plain levels and timed mutes', () {
      expect(NotifyPref.decode(null).level, 'default');
      expect(NotifyPref.decode('mentions').explicit, 'mentions');
      final p = NotifyPref.decode('{"level":"all","muteUntil":99,"e":1}');
      expect(p.level, 'all');
      expect(p.muteUntil, 99);
      expect(p.suppressEveryone, isTrue);
      expect(NotifyPref.decode('{broken').level, 'default');
      expect(choiceOf(const NotifyPref('muted')), 'none');
    });

    test('row badges: mentions-only hides the dot, muted hides everything', () {
      const u = Unread(count: 3, mentions: 1);
      expect(RowBadges.of(u, NotifyLevel.all).unread, isTrue);
      final m = RowBadges.of(u, NotifyLevel.mentions);
      expect((m.unread, m.mentions), (false, 1));
      final x = RowBadges.of(u, NotifyLevel.muted);
      expect((x.unread, x.mentions, x.muted), (false, 0, true));
    });
  });

  group('invites', () {
    test('codes from links and bare codes, as the web parses them', () {
      expect(parseInvite('https://ember.example/invite/AbC123xy'), 'AbC123xy');
      expect(parseInvite('  AbC123xy '), 'AbC123xy');
      expect(parseInvite('abc'), '');
      expect(parseInvite('https://x.example/invite/ab-cd'), '');
    });

    test('only this server\'s own invite links open inside the app', () {
      final o = Uri.parse('https://ember.example:443');
      expect(ownInviteCode(o, 'https://ember.example/invite/AbC123xy'), 'AbC123xy');
      expect(ownInviteCode(o, 'https://EMBER.example/invite/AbC123xy/'), 'AbC123xy');
      expect(ownInviteCode(o, 'https://evil.example/invite/AbC123xy'), isNull);
      expect(ownInviteCode(o, 'http://ember.example/invite/AbC123xy'), isNull);
      expect(ownInviteCode(o, 'https://ember.example/x/invite/AbC123xy'), isNull);
      expect(ownInviteCode(o, 'AbC123xy'), isNull);
      expect(inviteLink(Uri.parse('https://ember.example'), 'AbC123xy'), 'https://ember.example/invite/AbC123xy');
    });
  });

  test('times, greetings and group titles', () {
    expect(shortTime(fixedNow.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch, fixedNow), '3:25 PM');
    expect(shortTime(fixedNow.subtract(const Duration(days: 1)).millisecondsSinceEpoch, fixedNow), 'Yesterday');
    expect(shortTime(fixedNow.subtract(const Duration(days: 3)).millisecondsSinceEpoch, fixedNow), 'Mar 11');
    expect(shortTime(fixedNow.subtract(const Duration(days: 400)).millisecondsSinceEpoch, fixedNow), 'Feb 7, 2025');
    expect(shortTime(0, fixedNow), '');
    expect(greeting(DateTime(2026, 1, 1, 9)), 'Good morning');
    expect(greeting(DateTime(2026, 1, 1, 14)), 'Good afternoon');
    expect(greeting(DateTime(2026, 1, 1, 21)), 'Good evening');
    expect(ListsQueries.groupTitle('Trip', ['A', 'B']), 'Trip');
    expect(ListsQueries.groupTitle('', ['A', 'B']), 'A and B');
  });

  group('queries over the reducers', () {
    late TestWorld world;
    late AppSession s;
    late ListsQueries q;

    setUp(() async {
      world = TestWorld.create();
      s = await world.addAccount();
      routeTo(transportOf(s), defaultRoute);
      await seed(s);
      q = ListsQueries(s.db, me: () => me, nowMs: () => fixedNow.millisecondsSinceEpoch);
    });
    tearDown(() => world.dispose());

    test('rail: servers in order (groups left out), badges by level', () async {
      final rail = await q.rail().first;
      expect(rail.map((r) => r.name), ['Ember Hall', 'Kiln Club']);
      expect(rail[0].badges.mentions, 1);
      expect(rail[0].badges.unread, isTrue);
      // Kiln Club is set to Nothing: no dot, no badge.
      expect(rail[1].badges.unread, isFalse);
      expect(rail[1].badges.muted, isTrue);
      expect(rail[0].firstChannelId, 'c_general');
    });

    test('channels: categories in the server\'s order, voice last, levels applied', () async {
      final cats = await q.channelsOf('s_ember').first;
      expect(cats.map((c) => c.name), ['Text', 'Projects', 'Voice']);
      expect(cats[0].channels.map((c) => c.name), ['general', 'random', 'announcements']);
      final random = cats[0].channels[1];
      expect(random.badges.unread, isTrue);
      expect(cats[2].channels.single.name, 'Lounge');
    });

    test('server info: owner, perms, member count', () async {
      final ember = (await q.server('s_ember').first)!;
      expect(ember.canInvite(me), isTrue);
      expect(ember.memberCount, 6);
      final kiln = (await q.server('s_kiln').first)!;
      expect(kiln.ownerId, me);
      expect((await q.server('g_trip').first)!.isGroup, isTrue);
      expect(await q.server('nope').first, isNull);
    });

    test('conversations: DMs and groups, the latest first, with titles and pings', () async {
      final c = await q.conversations().first;
      expect(c.first.title, 'Ash Kettle');
      expect(c.first.badges.mentions, 2);
      final group = c.firstWhere((x) => x.isGroup);
      expect(group.memberIds.toSet(), {'u_ash', 'u_bea', 'u_dee'});
      expect(group.channelId, 'c_trip');
      expect(c.last.title, 'eli');
    });

    test('friends, requests, members and people', () async {
      final f = await q.friends().first;
      expect(f.where((x) => x.isFriend).map((x) => x.person.username).toSet(), {'ash', 'bea', 'dee'});
      expect(f.firstWhere((x) => x.person.username == 'cy').type, 'incoming');
      expect(await q.pendingRequests().first, 1);
      expect(await q.relationship('u_eli').first, 'outgoing');
      expect(await q.relationship('u_fox').first, isNull);
      final m = await q.members('s_ember').first;
      expect(m.firstWhere((x) => x.person.id == 'u_cy').shownName, 'Cyrus');
      expect(m.firstWhere((x) => x.person.id == 'u_ash').owner, isTrue);
      final ash = (await q.person('u_ash').first)!;
      expect(ash.shownName, 'Ash Kettle');
      expect(ash.customStatus, 'Out walking');
      expect(await q.sharedServers('u_ash').first, ['Ember Hall']);
    });

    test('a conversation read to the end (unread 0, no newer messages) counts as read', () async {
      await s.sync.applyRow('readState', {'conv': 'c:c_random', 'lastReadId': 'm9', 'unread': 0, 'mentions': 0});
      final random = (await q.channelsOf('s_ember').first)[0].channels[1];
      expect((random.badges.unread, random.badges.mentions), (false, 0));
    });

    test('messages after the server’s counts raise them: live @mentions, replies to me, never blocked pings', () async {
      final t0 = fixedNow.millisecondsSinceEpoch;
      await s.db.setMeta(ListsMeta.unreadSince, '$t0');
      Future<void> msg(String id, String conv, String author, String text, {String kind = 'c', String? reply}) => s.db
          .into(s.db.messages)
          .insert(
            MessagesCompanion.insert(
              id: id,
              conversationId: conv,
              kind: kind,
              authorId: author,
              ciphertext: 'x',
              createdAt: t0 + int.parse(id.substring(1)),
              body: Value(text),
              replyTo: Value(reply),
            ),
          );
      // Before the server's count (it already counts these): nothing added.
      await s.db.setMeta(ListsMeta.unreadSince, '${t0 + 4}');
      await msg('m3', 'c_general', 'u_ash', 'older, already in the server’s 3');
      await msg('m4', 'c_general', me, 'mine');
      await msg('m5', 'c_general', 'u_ash', 'hey @Robin, look'); // a live mention
      await msg('m6', 'c_general', 'u_bea', 'agreed', reply: 'm4'); // a reply to me
      await msg('m7', 'c_general', 'u_bea', 'mail @robin.smith'); // someone else
      var u = (await q.unreadNow())['c_general']!;
      expect((u.count, u.mentions), (3 + 3, 1 + 2));
      // A DM the server counts 3 for (not paged in): a 4th adds to it rather than replacing it.
      await s.sync.applyRow('readState', {'conv': 'd:d_bea', 'lastReadId': 'm1', 'unread': 3, 'mentions': 3});
      await msg('m8', 'd_bea', 'u_bea', 'one more', kind: 'd');
      u = (await q.unreadNow(everyMessage: {'d_bea', 'd_ash'}))['d_bea']!;
      expect((u.count, u.mentions), (4, 4));
      // A blocked person's new DM counts as unread but never as a mention.
      await s.db
          .into(s.db.relationships)
          .insertOnConflictUpdate(RelationshipsCompanion.insert(userId: 'u_ash', type: 'blocked'));
      await msg('m9', 'd_ash', 'u_ash', 'hello?', kind: 'd');
      u = (await q.unreadNow(everyMessage: {'d_bea', 'd_ash'}))['d_ash']!;
      expect((u.count, u.mentions), (3, 2));
    });

    test('inbox: conversations and channels with mentions', () async {
      final i = await q.inbox().first;
      expect(i.map((x) => x.title).toSet(), containsAll(['Ash Kettle', '#general']));
      expect(i.any((x) => x.title == '#random'), isFalse);
    });

    test('a relationship removed by the server disappears; blocks stay', () async {
      await s.sync.apply('relationship:update', {
        'relationship': {'userId': 'u_bea', 'removed': true},
      });
      expect(await q.relationship('u_bea').first, isNull);
      await s.sync.applyRow('blocked', {'userId': 'u_fox', 'blocked': true});
      expect(await q.relationship('u_fox').first, 'blocked');
    });
  });

  group('ListsService talks to the server', () {
    late TestWorld world;
    late AppSession s;
    late ListsService lists;
    late FakeTransport tr;

    setUp(() async {
      world = TestWorld.create();
      s = await world.addAccount();
      tr = transportOf(s);
      routeTo(tr, defaultRoute);
      registerLists(s, watchIdle: false);
      await seed(s);
      lists = s.service<ListsService>();
      expect(s.service<ListsActions>(), same(lists));
    });
    tearDown(() => world.dispose());

    test('refresh reads /me/unread and /me/notify into the database', () async {
      routeTo(
        tr,
        (r) => switch (pathOf(r)) {
          '/me/unread' => json(200, {
            'states': {
              'c:c_random': {'lastReadId': 'm9', 'unread': 0, 'mentions': 0},
            },
          }),
          '/me/notify' => json(200, {
            'prefs': {
              's:s_ember': {'level': 'mentions'},
            },
          }),
          _ => null,
        },
      );
      await lists.refresh();
      final rs = await (s.db.select(s.db.readStates)..where((t) => t.conversationId.equals('c_random'))).getSingle();
      expect((rs.lastReadId, rs.unread), ('m9', 0));
      final prefs = await lists.queries.notifyPrefs().first;
      expect(prefs.keys, ['s:s_ember']);
    });

    test('setNotify sends PUT /me/notify/:target and keeps the answer', () async {
      routeTo(tr, (r) => r.method == 'PUT' ? json(200, {'target': 'c:c_general', 'level': 'none'}) : null);
      await lists.setNotify('c:c_general', 'none');
      expect(pathOf(tr.reqs.last), '/me/notify/c:c_general');
      expect(tr.reqs.last.body, {'level': 'none'});
      expect((await lists.queries.notifyPrefs().first)['c:c_general']?.level, 'none');
    });

    test('markRead clears locally at once and sends one POST /me/read after a pause', () async {
      routeTo(tr, (r) => pathOf(r) == '/me/read' ? json(200, {'conv': 'c:c_general', 'unread': 0}) : null);
      await lists.markRead(const ChannelRef('s_ember', 'c_general'), 'm5');
      await lists.markRead(const ChannelRef('s_ember', 'c_general'), 'm6');
      final rs = await (s.db.select(s.db.readStates)..where((t) => t.conversationId.equals('c_general'))).getSingle();
      expect((rs.lastReadId, rs.unread, rs.mentions), ('m6', 0, 0));
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final posts = tr.reqs.where((r) => pathOf(r) == '/me/read').toList();
      expect(posts, hasLength(1));
      expect((posts.single.body as Map)['messageId'], 'm6');
      expect((posts.single.body as Map)['conv'], 'c:c_general');
    });

    test('friends: add, accept, remove', () async {
      routeTo(tr, (r) => json(200, {'ok': true}));
      await lists.addFriend('  Zed ');
      await lists.acceptFriend('u_cy');
      await lists.removeFriend('u_eli');
      expect(
        [
          for (final r in tr.reqs)
            if (pathOf(r).startsWith('/friends')) '${r.method} ${pathOf(r)}',
        ],
        ['POST /friends', 'POST /friends/u_cy/accept', 'DELETE /friends/u_eli'],
      );
      expect(tr.reqs.firstWhere((r) => pathOf(r) == '/friends').body, {'username': 'Zed'});
      expect(() => lists.addFriend(' '), throwsA(isA<UserFacingError>()));
    });

    test('openDm uses the DM there is, else POST /dms, and goes there', () async {
      await lists.openDm('u_ash');
      expect(s.nav.location.value, const DmLocation('d_ash'));
      routeTo(tr, (r) => pathOf(r) == '/dms' ? json(200, {'id': 'd_new', 'userId': 'u_cy', 'lastMessageAt': 0}) : null);
      await lists.openDm('u_cy');
      expect(s.nav.location.value, const DmLocation('d_new'));
      expect(tr.reqs.last.body, {'userId': 'u_cy'});
    });

    test('closeDm hides it until the next message', () async {
      s.nav.go(const DmLocation('d_bea'));
      await lists.closeDm('d_bea');
      expect(s.nav.location.value, const HomeLocation());
      expect((await lists.queries.conversations().first).any((c) => c.id == 'd_bea'), isFalse);
      await s.sync.applyRow('dm', {'id': 'd_bea', 'userId': 'u_bea', 'lastMessageAt': ago()});
      expect((await lists.queries.conversations().first).any((c) => c.id == 'd_bea'), isTrue);
    });

    test('createServer, join, invites and leave', () async {
      routeTo(
        tr,
        (r) => switch ('${r.method} ${pathOf(r)}') {
          'POST /servers' => json(200, {
            'id': 's_new',
            'name': 'New Place',
            'ownerId': me,
            'channels': [
              {'id': 'c_new', 'name': 'general', 'type': 'text'},
            ],
            'memberIds': [me],
          }),
          'POST /servers/s_ember/invites' => json(200, {'code': 'AbC123xy'}),
          'POST /servers/s_ember/leave' => json(200, {'ok': true}),
          _ => null,
        },
      );
      final id = await lists.createServer('New Place');
      expect(id, 's_new');
      expect(s.nav.location.value, const ChannelLocation('s_new', 'c_new'));
      expect(tr.reqs.firstWhere((r) => pathOf(r) == '/servers').body, {'name': 'New Place'});
      expect(await lists.createInvite('s_ember'), 'AbC123xy');
      s.nav.go(const ChannelLocation('s_ember', 'c_general'));
      await lists.leave('s_ember');
      expect(s.nav.location.value, const HomeLocation());
      expect(await lists.queries.server('s_ember').first, isNull);
    });

    test('a server opens on the channel last read there', () async {
      expect(await lists.serverEntry('s_ember'), const ChannelLocation('s_ember', 'c_general'));
      await lists.rememberChannel('s_ember', 'c_garden');
      expect(await lists.serverEntry('s_ember'), const ChannelLocation('s_ember', 'c_garden'));
      await s.sync.apply('server:update', {
        'id': 's_ember',
        'channels': [
          {'id': 'c_general', 'name': 'general', 'type': 'text'},
        ],
      });
      expect(await lists.serverEntry('s_ember'), const ChannelLocation('s_ember', 'c_general'));
    });

    test('status, custom status and display name', () async {
      routeTo(
        tr,
        (r) => switch ('${r.method} ${pathOf(r)}') {
          'PATCH /me/profile' => json(200, {
            'id': me,
            'username': 'robin',
            'profile': {'displayName': 'Rob'},
          }),
          'PUT /me/custom-status' => json(200, {
            'id': me,
            'username': 'robin',
            'profile': {
              'displayName': 'Rob',
              'customStatus': {'emoji': '', 'text': 'Busy'},
            },
          }),
          _ => json(200, {'ok': true}),
        },
      );
      await lists.setStatus('dnd');
      await lists.updateProfile(displayName: ' Rob ');
      await lists.setCustomStatus(text: 'Busy');
      final p = (await lists.queries.person(me).first)!;
      expect((p.status, p.displayName, p.customStatus), ('dnd', 'Rob', 'Busy'));
      expect(tr.reqs.firstWhere((r) => pathOf(r) == '/me/status').body, {'status': 'dnd'});
      expect(tr.reqs.firstWhere((r) => pathOf(r) == '/me/profile').body, {'displayName': 'Rob'});
    });
  });

  test('idle: no input for the timeout, then back on the next input', () async {
    final seen = <bool>[];
    final w = IdleWatcher(onChange: seen.add, desktop: false, timeout: const Duration(milliseconds: 60));
    w.activity();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(seen, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(seen, [true]);
    w.activity();
    expect(seen, [true, false]);
    w.stop();
  });
}
