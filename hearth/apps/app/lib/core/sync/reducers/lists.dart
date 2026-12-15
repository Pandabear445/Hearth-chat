// LISTS' reducers (M4 spec §8.5): servers, channels, members, users' profiles, relationships, read state. Moved here
// unchanged from sync.dart by SHELL in phase A; package LISTS owns this file from then on. The keys part of a user
// row goes through TrustPolicy (TRUST's), exactly as before.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../store/database.dart';
import '../registry.dart';
import '../sync.dart';

void registerListsReducers(SyncRegistry r) {
  r.row('user', (sync, u) => applyUser(sync, asStr(u['id']) ?? '', u));
  r.row('server', applyServer);
  r.row('dm', applyDm);
  r.row('relationship', applyRelationship);
  r.event('server:add', (sync, data) async {
    final d = asMap(data);
    for (final e in asMap(d['users']).entries) {
      await applyUser(sync, e.key, asMap(e.value));
    }
    await applyServer(sync, asMap(d['server']));
    if (d['keyState'] is Map) await sync.onKeyState?.call(asMap(d['keyState']));
  });
  r.event('server:update', (sync, data) => applyServer(sync, asMap(data)));
  r.event('server:remove', (sync, data) => removeServer(sync, asStr(asMap(data)['serverId']) ?? ''));
  r.event('member:add', (sync, data) async {
    final d = asMap(data);
    final u = asMap(d['user']);
    await applyUser(sync, asStr(u['id']) ?? '', u);
    await sync.db
        .into(sync.db.members)
        .insertOnConflictUpdate(
          MembersCompanion.insert(serverId: asStr(d['serverId']) ?? '', userId: asStr(u['id']) ?? ''),
        );
  });
  r.event('member:remove', (sync, data) async {
    final d = asMap(data);
    await (sync.db.delete(
      sync.db.members,
    )..where((t) => t.serverId.equals(asStr(d['serverId']) ?? '') & t.userId.equals(asStr(d['userId']) ?? ''))).go();
  });
  r.event('member:nick', (sync, data) async {
    final d = asMap(data);
    await sync.db
        .into(sync.db.members)
        .insertOnConflictUpdate(
          MembersCompanion.insert(
            serverId: asStr(d['serverId']) ?? '',
            userId: asStr(d['userId']) ?? '',
            nick: Value(asStr(d['nickname'])),
          ),
        );
  });
  for (final name in ['channel:create', 'channel:update']) {
    r.event(name, (sync, data) => applyChannel(sync, asStr(asMap(data)['serverId']) ?? '', asMap(data)));
  }
  r.event('channel:delete', (sync, data) async {
    final id = asStr(asMap(data)['id']) ?? '';
    await (sync.db.delete(sync.db.channels)..where((t) => t.id.equals(id))).go();
    await (sync.db.delete(sync.db.messages)..where((t) => t.conversationId.equals(id))).go();
  });
  r.event('user:update', (sync, data) => applyUser(sync, asStr(asMap(data)['id']) ?? '', asMap(data)));
  r.event('relationship:update', (sync, data) async {
    final d = asMap(data);
    if (d['user'] is Map) await applyUser(sync, asStr(asMap(d['user'])['id']) ?? '', asMap(d['user']));
    await applyRelationship(sync, asMap(d['relationship']));
  });
  r.event('read:update', (sync, data) => applyRead(sync, asMap(data)));
}

Future<void> applyUser(Sync sync, String id, Map<String, dynamic> u) async {
  if (id.isEmpty) return;
  final pk = asStr(u['publicKey']);
  if (pk != null) sync.trust.see(id, pk, asStr(u['signPublicKey']));
  final pinned = sync.trust.keysOf(id);
  final have = await (sync.db.select(sync.db.users)..where((t) => t.id.equals(id))).getSingleOrNull();
  final merged = {if (have != null) ...jsonDecode(have.json) as Map<String, dynamic>, ...u};
  await sync.db
      .into(sync.db.users)
      .insertOnConflictUpdate(
        UsersCompanion.insert(
          id: id,
          username: Value(asStr(merged['username']) ?? ''),
          // The server keeps it in the profile (publicUser: profile.displayName); a flat one is from older shapes.
          displayName: Value(asStr(asMap(merged['profile'])['displayName']) ?? asStr(merged['displayName'])),
          // What TrustPolicy believes, not what the server says (a refused key change keeps the pinned key).
          publicKey: Value(pinned?.publicKey ?? pk),
          signPublicKey: Value(pinned?.signPublicKey ?? asStr(merged['signPublicKey'])),
          pq: Value(asStr(merged['pq'])),
          presence: Value(merged['presence'] is String ? merged['presence'] as String : have?.presence),
          json: Value(jsonEncode(merged)),
        ),
      );
  if (pinned != null) {
    await sync.db
        .into(sync.db.pins)
        .insertOnConflictUpdate(
          PinsCompanion.insert(userId: id, publicKey: pinned.publicKey, signPublicKey: Value(pinned.signPublicKey)),
        );
  }
}

Future<void> applyServer(Sync sync, Map<String, dynamic> s) async {
  final id = asStr(s['id']);
  if (id == null) return;
  await sync.db
      .into(sync.db.servers)
      .insertOnConflictUpdate(
        ServersCompanion.insert(
          id: id,
          name: asStr(s['name']) ?? '',
          ownerId: Value(asStr(s['ownerId'])),
          // The server's record of a server (serializeServer) has no keyEpoch: only key states set it
          // (Account.takeKeyState). A server:update for a role or channel change must not reset it to 0.
          keyEpoch: asInt(s['keyEpoch']) != null ? Value(asInt(s['keyEpoch'])!) : const Value.absent(),
          json: Value(jsonEncode(s)),
        ),
      );
  if (s['channels'] is List) {
    final ids = <String>[];
    for (final c in asList(s['channels'])) {
      final ch = asMap(c);
      await applyChannel(sync, id, ch);
      if (asStr(ch['id']) != null) ids.add(ch['id'] as String);
    }
    await (sync.db.delete(sync.db.channels)..where((t) => t.serverId.equals(id) & t.id.isNotIn(ids))).go();
  }
  // serializeServer sends memberIds (ids); older shapes had members (ids or records).
  final members = s['memberIds'] is List ? asList(s['memberIds']) : asList(s['members']);
  if (s['memberIds'] is List || s['members'] is List) {
    final ids = <String>[];
    for (final m in members) {
      final uid = m is String ? m : asStr(asMap(m)['id']) ?? asStr(asMap(m)['userId']);
      if (uid == null) continue;
      ids.add(uid);
      await sync.db
          .into(sync.db.members)
          .insert(
            MembersCompanion.insert(serverId: id, userId: uid),
            mode: InsertMode.insertOrIgnore,
          );
    }
    // A whole list: whoever isn't in it any more left.
    await (sync.db.delete(sync.db.members)..where((t) => t.serverId.equals(id) & t.userId.isNotIn(ids))).go();
  }
}

Future<void> applyChannel(Sync sync, String serverId, Map<String, dynamic> c) async {
  final id = asStr(c['id']);
  if (id == null) return;
  await sync.db
      .into(sync.db.channels)
      .insertOnConflictUpdate(
        ChannelsCompanion.insert(
          id: id,
          serverId: asStr(c['serverId']) ?? serverId,
          name: asStr(c['name']) ?? '',
          type: Value(asStr(c['type']) ?? 'text'),
          position: Value(asInt(c['position']) ?? 0),
        ),
      );
}

Future<void> removeServer(Sync sync, String id) async {
  await sync.db.transaction(() async {
    final chans = await (sync.db.select(sync.db.channels)..where((t) => t.serverId.equals(id))).get();
    await (sync.db.delete(sync.db.messages)..where((t) => t.conversationId.isIn(chans.map((c) => c.id)))).go();
    await (sync.db.delete(sync.db.channels)..where((t) => t.serverId.equals(id))).go();
    await (sync.db.delete(sync.db.members)..where((t) => t.serverId.equals(id))).go();
    await (sync.db.delete(sync.db.servers)..where((t) => t.id.equals(id))).go();
  });
}

Future<void> applyDm(Sync sync, Map<String, dynamic> d) async {
  final id = asStr(d['id']);
  if (id == null) return;
  final have = await (sync.db.select(sync.db.dms)..where((t) => t.id.equals(id))).getSingleOrNull();
  await sync.db
      .into(sync.db.dms)
      .insertOnConflictUpdate(
        DmsCompanion.insert(
          id: id,
          userId: asStr(d['userId']) ?? have?.userId ?? '',
          seenPq: Value(have?.seenPq ?? false),
          lastAt: Value(asInt(d['lastMessageAt']) ?? have?.lastAt),
        ),
      );
}

Future<void> applyRelationship(Sync sync, Map<String, dynamic> r) async {
  final uid = asStr(r['userId']);
  if (uid == null) return;
  if (r['removed'] == true) {
    await (sync.db.delete(sync.db.relationships)..where((t) => t.userId.equals(uid))).go();
    return;
  }
  await sync.db
      .into(sync.db.relationships)
      .insertOnConflictUpdate(
        RelationshipsCompanion.insert(userId: uid, type: asStr(r['type']) ?? asStr(r['direction']) ?? 'friend'),
      );
}

Future<void> applyRead(Sync sync, Map<String, dynamic> st) async {
  final conv = asStr(st['conv']);
  if (conv == null) return;
  final id = conv.contains(':') ? conv.substring(conv.indexOf(':') + 1) : conv;
  await sync.db
      .into(sync.db.readStates)
      .insertOnConflictUpdate(
        ReadStatesCompanion.insert(
          conversationId: id,
          lastReadId: Value(asStr(st['lastReadId'])),
          unread: Value(asInt(st['unread']) ?? 0),
          mentions: Value(asInt(st['mentions']) ?? 0),
        ),
      );
}
