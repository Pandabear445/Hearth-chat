// SHELL's core pieces (M4 spec §5, §8.3): TLS pinning decisions, the per-account secure-store parts, the account
// registry and keys, schema v1 -> v2, and the navigation controller.
import 'dart:io';

import 'package:cindrly/app/accounts/account_registry.dart';
import 'package:cindrly/app/contracts/nav.dart';
import 'package:cindrly/app/nav/nav_controller.dart';
import 'package:cindrly/core/api/transport.dart';
import 'package:cindrly/core/net/pinning.dart';
import 'package:cindrly/core/store/database.dart';
import 'package:cindrly/core/store/secure_store.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

String hex(Uint8List d) => d.map((b) => b.toRadixString(16).padLeft(2, '0')).join().padRight(64, '0');

void main() {
  group('pinning', () {
    final der = Uint8List.fromList([1, 2, 3]);

    test('originOf normalises scheme, host and port', () {
      expect(originOf(Uri.parse('https://Chat.Example/x')), 'https://chat.example:443');
      expect(originOf(Uri.parse('wss://chat.example/socket.io')), 'https://chat.example:443');
      expect(originOf(Uri.parse('http://127.0.0.1:47000')), 'http://127.0.0.1:47000');
    });

    test('an unpinned origin is a TOFU question (A2), a matching pin passes, another pin is A3', () {
      final first = judgeCertificate(origin: 'https://e:443', der: der, pin: null, hash: hex)!;
      expect(first.changed, isFalse);
      expect(first.presented, hex(der));
      expect(judgeCertificate(origin: 'https://e:443', der: der, pin: hex(der), hash: hex), isNull);
      final changed = judgeCertificate(origin: 'https://e:443', der: der, pin: 'f' * 64, hash: hex)!;
      expect(changed.changed, isTrue);
      expect(changed.pinned, 'f' * 64);
    });

    test('a certificate the core cannot read is refused, never pinned', () {
      final p = judgeCertificate(origin: 'https://e:443', der: der, pin: null, hash: (_) => throw StateError('x'));
      expect(p!.presented, isEmpty);
    });

    test('PinnedClients: trust, forget, one client per origin, problems surfaced once', () async {
      final store = MemoryPinStore();
      final c = PinnedClients(pins: store, hash: hex);
      final a = await c.clientFor(Uri.parse('https://e.example/api/x'));
      expect(await c.clientFor(Uri.parse('https://e.example/other')), same(a));
      await c.trust(Uri.parse('https://e.example'), 'ab' * 32);
      expect(await store.read('https://e.example:443'), 'ab' * 32);
      expect(await c.pinFor(Uri.parse('https://e.example:443/')), 'ab' * 32);
      expect(c.takeProblem(Uri.parse('https://e.example')), isNull);
      await c.forget(Uri.parse('https://e.example'));
      expect(await store.read('https://e.example:443'), isNull);
      c.close();
    });

    test('SecurePinStore keeps pins under a name the device store accepts', () async {
      final s = InMemorySecureStore();
      await SecurePinStore(s).write('https://e.example:443', 'cd' * 32);
      final names = await s.names();
      expect(names.single, matches(RegExp(r'^tls\.pin\.[A-Za-z0-9_-]+$')));
    });
  });

  test('closing a transport leaves the shared pinned client open for the next session', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(
      (r) => r.response
        ..write('{}')
        ..close(),
    );
    final shared = HttpClient();
    addTearDown(() async {
      shared.close(force: true);
      await server.close(force: true);
    });
    final url = Uri.parse('http://127.0.0.1:${server.port}/api/config');
    IoTransport(client: shared).close();
    final reply = await IoTransport(client: shared).send('GET', url, const {}, null);
    expect(reply.status, 200);
  });

  group('secure store parts', () {
    test('an account’s part reads and clears only its own names', () async {
      final inner = InMemorySecureStore();
      final a = PrefixedSecureStore(inner, 'acct/aaaa/');
      final b = PrefixedSecureStore(inner, 'acct/bbbb/');
      await a.writeText('token', 'A');
      await b.writeText('token', 'B');
      await inner.writeText('tls.pin.x', 'pin');
      expect(await a.readText('token'), 'A');
      await a.clear();
      expect(await a.readText('token'), isNull);
      expect(await b.readText('token'), 'B');
      expect(await inner.readText('tls.pin.x'), 'pin');
    });

    test('each part gets its own database key', () async {
      final inner = InMemorySecureStore();
      final k1 = await PrefixedSecureStore(inner, 'acct/1/').databaseKey();
      final k2 = await PrefixedSecureStore(inner, 'acct/2/').databaseKey();
      expect(k1, hasLength(32));
      expect(k1, isNot(k2));
      expect(await PrefixedSecureStore(inner, 'acct/1/').databaseKey(), k1);
    });
  });

  group('account registry', () {
    test('accountKey is stable, short and differs per origin and user', () {
      final k = accountKeyFor('https://e.example:443', 'u1');
      expect(k, matches(RegExp(r'^[a-z2-7]{16}$')));
      expect(accountKeyFor('https://e.example:443', 'u1'), k);
      expect(accountKeyFor('https://f.example:443', 'u1'), isNot(k));
      expect(accountKeyFor('https://e.example:443', 'u2'), isNot(k));
    });

    test('persists accounts and the active one; removing the active picks another', () async {
      final dir = await Directory.systemTemp.createTemp('cindrly-reg');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/accounts.json');
      final r = AccountRegistry(f);
      const a = AccountEntry(accountKey: 'a', origin: 'https://e.example:443', userId: 'u1', username: 'robin');
      const b = AccountEntry(
        accountKey: 'b',
        origin: 'https://f.example:8443',
        userId: 'u2',
        username: 'wren',
        displayName: 'Wren',
      );
      await r.put(a);
      await r.put(b);
      await r.setActive('b');
      final again = AccountRegistry(f);
      await again.load();
      expect(again.accounts.map((e) => e.accountKey), ['a', 'b']);
      expect(again.activeKey, 'b');
      expect(again.active!.host, 'f.example:8443');
      expect(again.active!.shownName, 'Wren');
      expect(f.readAsStringSync(), isNot(contains('token')));
      await again.remove('b');
      expect(again.activeKey, 'a');
    });
  });

  group('schema v2', () {
    test('a v1 database migrates: new columns and tables, rows kept, stored group keys dropped', () async {
      final dir = await Directory.systemTemp.createTemp('cindrly-mig');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/c.db');
      final key = Uint8List.fromList(List.filled(32, 9));

      // Make a v1 file: a v2 database taken back to v1's shape.
      final v2 = CindrlyDatabase.open(f, key);
      await v2.into(v2.users).insert(UsersCompanion.insert(id: 'u1', username: const Value('robin')));
      await v2
          .into(v2.messages)
          .insert(
            MessagesCompanion.insert(
              id: 'm1',
              conversationId: 'c1',
              kind: 'c',
              authorId: 'u1',
              ciphertext: 'x',
              createdAt: 5,
              body: const Value('hi'),
            ),
          );
      final dropCols = <(TableInfo, List<GeneratedColumn>)>[
        (v2.users, [v2.users.avatar, v2.users.status, v2.users.customStatus, v2.users.bot]),
        (v2.servers, [v2.servers.kind, v2.servers.icon, v2.servers.position]),
        (v2.channels, [v2.channels.categoryId, v2.channels.topic, v2.channels.json]),
        (v2.members, [v2.members.roles, v2.members.joinedAt]),
        (v2.dms, [v2.dms.hidden, v2.dms.groupId]),
        (
          v2.messages,
          [
            v2.messages.payload,
            v2.messages.reactions,
            v2.messages.expiresAt,
            v2.messages.pending,
            v2.messages.nonce,
            v2.messages.state,
            v2.messages.bindingFlag,
            v2.messages.sch,
          ],
        ),
      ];
      for (final (t, cols) in dropCols) {
        for (final c in cols) {
          await v2.customStatement('ALTER TABLE ${t.actualTableName} DROP COLUMN ${c.name}');
        }
      }
      for (final TableInfo t in [
        v2.categories,
        v2.outbox,
        v2.uploads,
        v2.drafts,
        v2.fileCache,
        v2.notifyPrefs,
        v2.wordFilters,
      ]) {
        await v2.customStatement('DROP TABLE ${t.actualTableName}');
      }
      await v2.customStatement(
        'CREATE TABLE group_keys (server_id TEXT NOT NULL, epoch INTEGER NOT NULL, key BLOB NOT NULL, PRIMARY KEY (server_id, epoch))',
      );
      await v2.customStatement('PRAGMA user_version = 1');
      await v2.close();

      final db = CindrlyDatabase.open(f, key);
      addTearDown(db.close);
      final m = await (db.select(db.messages)..where((t) => t.id.equals('m1'))).getSingle();
      expect(m.body, 'hi');
      expect(m.state, 'ok');
      final u = await (db.select(db.users)..where((t) => t.id.equals('u1'))).getSingle();
      expect(u.username, 'robin');
      await db.into(db.drafts).insert(DraftsCompanion.insert(conversationId: 'c1', draft: 'x'));
      final tables = await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'table'").get();
      final names = tables.map((r) => r.read<String>('name')).toSet();
      expect(
        names,
        containsAll(['categories', 'outbox', 'uploads', 'drafts', 'file_cache', 'notify_prefs', 'word_filters']),
      );
      expect(names, isNot(contains('group_keys')));
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.data.values.single, 2);
    });
  });

  group('NavController', () {
    test('back closes overlays, then history, then goes up a level', () {
      final n = NavController();
      n.go(const ServerHomeLocation('s1'));
      n.go(const ChannelLocation('s1', 'c1'));
      n.openOverlay(const SettingsLocation());
      n.openOverlay(const SettingsLocation());
      expect(n.overlays.value, hasLength(1), reason: 'the same overlay twice is one');
      n.back();
      expect(n.overlays.value, isEmpty);
      n.back();
      expect(n.location.value, const ServerHomeLocation('s1'));
      n.dispose();
    });

    test('replace (Jump to present) adds no Back step; Back goes where it went before the jump', () {
      final n = NavController();
      n.go(const ServerHomeLocation('s1'));
      n.go(const ChannelLocation('s1', 'c1'));
      n.go(const MessageLocation(ChannelRef('s1', 'c1'), 'm1'));
      n.replace(const ChannelLocation('s1', 'c1'));
      expect(n.location.value, const ChannelLocation('s1', 'c1'));
      n.back();
      expect(n.location.value, const ServerHomeLocation('s1'), reason: 'not the channel again, nor the jump');
      // From a link straight into a jump: replacing it keeps the step before the jump.
      n.go(const MessageLocation(ChannelRef('s1', 'c2'), 'm2'));
      n.replace(const ChannelLocation('s1', 'c2'));
      n.back();
      expect(n.location.value, const ServerHomeLocation('s1'));
      n.dispose();
    });

    test('locations round-trip through JSON (restore last place)', () {
      for (final l in <NavLocation>[
        const HomeLocation(),
        const FriendsLocation(),
        const InboxLocation(),
        const ServerHomeLocation('s'),
        const ChannelLocation('s', 'c'),
        const DmLocation('d'),
        const GroupLocation('s', 'g'),
      ]) {
        expect(NavLocation.fromJson(l.toJson()), l);
      }
      expect(
        NavLocation.fromJson(const MessageLocation(ChannelRef('s', 'c'), 'm').toJson()),
        const ChannelLocation('s', 'c'),
      );
    });
  });
}
