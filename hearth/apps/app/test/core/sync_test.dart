// /bootstrap and the event reducers against an in-memory SQLCipher database, the trust policy they feed, the secure
// store, and the event checklist (events.dart) against the reducers and the doc.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cindrly/core/store/database.dart';
import 'package:cindrly/core/store/secure_store.dart';
import 'package:cindrly/core/sync/events.dart';
import 'package:cindrly/core/sync/sync.dart';
import 'package:cindrly/core/trust/trust_policy.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeOpener implements MessageOpener {
  @override
  Future<Opened?> openChannel(Map<String, dynamic> m) async =>
      Opened('plain ${m['id']}', 'c2', verified: m['authorId'] != 'mallory');
  @override
  Future<Opened?> openDm(Map<String, dynamic> m) async => Opened('dm ${m['id']}', 'd3', verified: true);
}

/// Opens slowly (as a real open that has to fetch the author's keys first).
class SlowOpener extends FakeOpener {
  @override
  Future<Opened?> openChannel(Map<String, dynamic> m) async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    return super.openChannel(m);
  }
}

Map<String, dynamic> user(String id, {String pk = 'PK', String? sk = 'SK'}) => {
  'id': id,
  'username': id,
  'publicKey': '$pk-$id',
  'signPublicKey': ?(sk == null ? null : '$sk-$id'),
};

void main() {
  late CindrlyDatabase db;
  late TofuTrustPolicy trust;
  late Sync sync;
  final keyStates = <Map<String, dynamic>>[];

  setUp(() {
    db = CindrlyDatabase.memory(Uint8List.fromList(List.filled(32, 7)));
    trust = TofuTrustPolicy();
    keyStates.clear();
    sync = Sync(db, trust, opener: FakeOpener(), onKeyState: (s) async => keyStates.add(s));
  });

  tearDown(() => db.close());

  Future<void> boot() => sync.applyBootstrap({
    'me': user('me'),
    'serverNow': DateTime.now().millisecondsSinceEpoch,
    'users': {'bob': user('bob'), 'carol': user('carol')},
    'servers': [
      {
        'id': 's1',
        'name': 'Interop',
        'ownerId': 'bob',
        'keyEpoch': 1,
        'channels': [
          {'id': 'c1', 'serverId': 's1', 'name': 'general', 'type': 'text', 'position': 0},
          {'id': 'c2', 'serverId': 's1', 'name': 'voice', 'type': 'voice', 'position': 1},
        ],
      },
    ],
    'dms': [
      {'id': 'd1', 'userId': 'bob'},
    ],
    'relationships': {
      'carol': {'type': 'friend'},
    },
    'keyStates': {
      's1': {'serverId': 's1', 'keyEpoch': 1, 'keys': []},
    },
  });

  test('the database is SQLCipher, keyed', () async {
    final v = await db.customSelect('PRAGMA cipher_version').get();
    expect(v, isNotEmpty);
  });

  test('a keyed database file cannot be read without its key', () async {
    final dir = await Directory.systemTemp.createTemp('cindrly-db');
    try {
      final f = File('${dir.path}/c.db');
      final a = CindrlyDatabase.open(f, Uint8List.fromList(List.filled(32, 1)));
      await a.setMeta('me', 'u1');
      await a.close();
      final b = CindrlyDatabase.open(f, Uint8List.fromList(List.filled(32, 2)));
      await expectLater(b.getMeta('me'), throwsA(anything));
      await b.close();
      final c = CindrlyDatabase.open(f, Uint8List.fromList(List.filled(32, 1)));
      expect(await c.getMeta('me'), 'u1');
      await c.close();
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('bootstrap fills the database and hands key states on', () async {
    await boot();
    expect(await db.getMeta('me'), 'me');
    expect((await db.select(db.users).get()).map((u) => u.id).toSet(), {'me', 'bob', 'carol'});
    expect((await db.select(db.channels).get()).map((c) => c.name).toSet(), {'general', 'voice'});
    expect((await db.select(db.dms).get()).single.userId, 'bob');
    expect((await db.select(db.relationships).get()).single.userId, 'carol');
    expect(keyStates.single['serverId'], 's1');
    expect(trust.keysOf('bob')!.signPublicKey, 'SK-bob');
    expect((await db.select(db.pins).get()).length, 3);
  });

  test('messages: new, opened, edited, deleted, bulk-deleted', () async {
    await boot();
    final at = DateTime.now().millisecondsSinceEpoch;
    for (final id in ['m1', 'm2', 'm3']) {
      expect(
        await sync.apply('message:new', {
          'id': id,
          'channelId': 'c1',
          'serverId': 's1',
          'authorId': 'bob',
          'ciphertext': 'c2.x',
          'epoch': 1,
          'createdAt': at,
        }),
        isTrue,
      );
    }
    var rows = await db.select(db.messages).get();
    expect(rows.map((m) => m.body), ['plain m1', 'plain m2', 'plain m3']);
    expect(rows.every((m) => m.verified && m.format == 'c2'), isTrue);
    await sync.apply('message:update', {
      'id': 'm1',
      'channelId': 'c1',
      'serverId': 's1',
      'authorId': 'bob',
      'ciphertext': 'c2.y',
      'createdAt': at,
      'editedAt': at + 1,
    });
    rows = await db.select(db.messages).get();
    expect(rows.first.ciphertext, 'c2.y');
    expect(rows.first.editedAt, at + 1);
    await sync.apply('message:delete', {'id': 'm1', 'channelId': 'c1'});
    await sync.apply('message:delete-bulk', {
      'channelId': 'c1',
      'messages': [
        {'id': 'm2'},
      ],
    });
    expect((await db.select(db.messages).get()).map((m) => m.id), ['m3']);
  });

  test('DMs: dm:message stores the DM, the user and the message (d3 marks the DM), clear and delete', () async {
    await boot();
    await sync.apply('dm:message', {
      'dm': {'id': 'd2', 'userId': 'dave'},
      'user': user('dave'),
      'message': {'id': '0a', 'dmId': 'd2', 'authorId': 'dave', 'ciphertext': 'd3.x', 'createdAt': 1},
    });
    await sync.apply('dm:message', {
      'dm': {'id': 'd2', 'userId': 'dave'},
      'message': {'id': '0b', 'dmId': 'd2', 'authorId': 'dave', 'ciphertext': 'd3.y', 'createdAt': 2},
    });
    final dm = await (db.select(db.dms)..where((t) => t.id.equals('d2'))).getSingle();
    expect(dm.seenPq, isTrue);
    expect(trust.keysOf('dave'), isNotNull);
    expect((await db.select(db.messages).get()).map((m) => m.body), ['dm 0a', 'dm 0b']);
    await sync.apply('dm:cleared', {'dmId': 'd2', 'upTo': '0a'});
    expect((await db.select(db.messages).get()).map((m) => m.id), ['0b']);
    await sync.apply('dm:delete', {'id': '0b', 'dmId': 'd2'});
    expect(await db.select(db.messages).get(), isEmpty);
  });

  test('servers and members: add, update (channels replaced), nick, remove', () async {
    await boot();
    await sync.apply('server:add', {
      'server': {
        'id': 's2',
        'name': 'Two',
        'channels': [
          {'id': 'c9', 'name': 'general', 'type': 'text'},
        ],
      },
      'users': {'erin': user('erin')},
      'keyState': {'serverId': 's2', 'keyEpoch': 1, 'keys': []},
    });
    expect(keyStates.last['serverId'], 's2');
    await sync.apply('member:add', {'serverId': 's2', 'user': user('frank')});
    await sync.apply('member:nick', {'serverId': 's2', 'userId': 'frank', 'nickname': 'Frankie'});
    final m = await (db.select(db.members)..where((t) => t.userId.equals('frank'))).getSingle();
    expect(m.nick, 'Frankie');
    await sync.apply('server:update', {
      'id': 's2',
      'name': 'Two!',
      'channels': [
        {'id': 'c10', 'name': 'new', 'type': 'text'},
      ],
    });
    final chans = await (db.select(db.channels)..where((t) => t.serverId.equals('s2'))).get();
    expect(chans.map((c) => c.id), ['c10']);
    await sync.apply('member:remove', {'serverId': 's2', 'userId': 'frank'});
    await sync.apply('server:remove', {'serverId': 's2'});
    expect((await db.select(db.servers).get()).map((s) => s.id), ['s1']);
  });

  test('server:update keeps the key epoch and replaces the member list (memberIds)', () async {
    await boot();
    await sync.apply('server:update', {
      'id': 's1',
      'name': 'Renamed',
      'memberIds': ['bob', 'carol', 'me'],
    });
    var s1 = await (db.select(db.servers)..where((t) => t.id.equals('s1'))).getSingle();
    expect((s1.name, s1.keyEpoch), ('Renamed', 1));
    Future<List<String>> members() async =>
        (await (db.select(db.members)..where((t) => t.serverId.equals('s1'))).get()).map((m) => m.userId).toList()
          ..sort();
    expect(await members(), ['bob', 'carol', 'me']);
    await sync.apply('member:nick', {'serverId': 's1', 'userId': 'bob', 'nickname': 'B'});
    await sync.apply('server:update', {
      'id': 's1',
      'name': 'Renamed',
      'memberIds': ['bob', 'me'],
    });
    expect(await members(), ['bob', 'me']);
    // The ones still there keep what else is known about them.
    final bob = await (db.select(db.members)..where((t) => t.userId.equals('bob'))).getSingle();
    expect(bob.nick, 'B');
    // A record without a member list leaves the members alone.
    await sync.apply('server:update', {'id': 's1', 'name': 'Again'});
    expect(await members(), ['bob', 'me']);
    s1 = await (db.select(db.servers)..where((t) => t.id.equals('s1'))).getSingle();
    expect(s1.keyEpoch, 1);
  });

  test('events apply in order even when opening is slow: a delete is never undone by its own late new', () async {
    final slow = Sync(db, trust, opener: SlowOpener());
    await slow.applyBootstrap({
      'me': user('me'),
      'servers': [
        {'id': 's1', 'name': 'S', 'keyEpoch': 1},
      ],
    });
    Map<String, dynamic> msg(String id, {int? editedAt, String ct = 'c2.x'}) => {
      'id': id,
      'channelId': 'c1',
      'serverId': 's1',
      'authorId': 'bob',
      'ciphertext': ct,
      'createdAt': 1,
      'editedAt': ?editedAt,
    };
    // Not awaited, as the socket's listener does: the delete must still land after the slow new.
    unawaited(slow.apply('message:new', msg('m1')));
    unawaited(slow.apply('message:delete', {'id': 'm1', 'channelId': 'c1'}));
    await slow.idle;
    expect(await db.select(db.messages).get(), isEmpty);
    // A copy of a deleted message coming late (history, a retried event) stays deleted.
    await slow.apply('message:new', msg('m1'));
    await slow.apply('message:update', msg('m1', editedAt: 5));
    expect(await db.select(db.messages).get(), isEmpty);
    // Edits: an older one never replaces a newer one; the plain new arriving after its edit is ignored.
    await slow.apply('message:update', msg('m2', editedAt: 9, ct: 'c2.v2'));
    await slow.apply('message:update', msg('m2', editedAt: 7, ct: 'c2.v1'));
    await slow.apply('message:new', msg('m2', ct: 'c2.v0'));
    final m2 = await db.select(db.messages).getSingle();
    expect((m2.ciphertext, m2.editedAt), ('c2.v2', 9));
    await slow.apply('message:update', msg('m2', editedAt: 10, ct: 'c2.v3'));
    expect((await db.select(db.messages).getSingle()).ciphertext, 'c2.v3');
  });

  test('resync: the bootstrap fetched after a reconnect is applied before the events that arrive meanwhile', () async {
    await boot();
    final fetched = Completer<Map<String, dynamic>>();
    unawaited(sync.resync(() => fetched.future));
    unawaited(
      sync.apply('user:update', {
        'id': 'bob',
        // publicUser keeps the display name in the profile.
        'profile': {'displayName': 'Bob (live)'},
      }),
    );
    // /bootstrap answers after the event came in.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    fetched.complete({
      'me': user('me'),
      'users': {
        'bob': {
          ...user('bob'),
          'profile': {'displayName': 'Bob (bootstrap)'},
        },
      },
    });
    await sync.idle;
    final bob = await (db.select(db.users)..where((t) => t.id.equals('bob'))).getSingle();
    expect(bob.displayName, 'Bob (live)');
  });

  test('a changed identity key is not believed (TOFU), the pinned one stays', () async {
    await boot();
    await sync.apply('user:update', user('bob', pk: 'EVIL'));
    final bob = await (db.select(db.users)..where((t) => t.id.equals('bob'))).getSingle();
    expect(bob.publicKey, 'PK-bob');
    expect(trust.changes['bob'], 'EVIL-bob');
  });

  test('relationships, read state, presence, typing', () async {
    await boot();
    await sync.apply('relationship:update', {
      'relationship': {'userId': 'carol', 'removed': true},
    });
    expect(await db.select(db.relationships).get(), isEmpty);
    await sync.apply('read:update', {'conv': 'c:c1', 'lastReadId': 'm9', 'unread': 3, 'mentions': 1});
    final r = await db.select(db.readStates).getSingle();
    expect((r.conversationId, r.unread, r.mentions), ('c1', 3, 1));
    await sync.apply('user:presence', [
      {'id': 'bob', 'presence': 'online'},
    ]);
    expect(sync.presence['bob'], 'online');
    await sync.apply('typing', {'channelId': 'c1', 'userId': 'bob'});
    expect(sync.typing.keys, ['c1/bob']);
  });

  test('deferred events are counted, not applied', () async {
    expect(await sync.apply('reaction:update', {'messageId': 'x'}), isFalse);
    expect(await sync.apply('no-such-event', {}), isFalse);
    expect(sync.unhandled, {'reaction:update': 1, 'no-such-event': 1});
  });

  test('the checklist: every listed handled/connection event is applied; names are unique', () async {
    final names = serverEvents.map((e) => e.name).toList();
    expect(names.toSet().length, names.length);
    for (final e in serverEvents) {
      final applied = await sync.apply(e.name, e.name == 'user:presence' ? [] : <String, dynamic>{});
      expect(applied, e.status != EventStatus.deferred, reason: e.name);
      if (e.status == EventStatus.deferred) expect(e.milestone, isNotEmpty, reason: e.name);
    }
  });

  test('the checklist doc lists every event with the same status', () {
    final doc = File('../../docs/native-design/server-events.md').readAsStringSync();
    for (final e in serverEvents) {
      final row = RegExp('^\\| `${RegExp.escape(e.name)}` \\| ([a-z]+) ', multiLine: true).firstMatch(doc);
      expect(row, isNotNull, reason: '${e.name} missing from server-events.md');
      expect(row!.group(1), e.status.name, reason: e.name);
    }
  });

  test('secure store: bytes in, bytes out, database key made once', () async {
    final s = InMemorySecureStore();
    await s.writeText(SecureKeys.token, 'tok');
    expect(await s.readText(SecureKeys.token), 'tok');
    final k1 = await s.databaseKey();
    final k2 = await s.databaseKey();
    expect(k1, hasLength(32));
    expect(k2, k1);
    await s.clear();
    expect(await s.read(SecureKeys.databaseKey), isNull);
  });
}
