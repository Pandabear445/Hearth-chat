// LISTS' reducers (M4 spec §8.5): servers, channels, categories, members, users' profiles, relationships, read state,
// notification preferences, the rail order, own membership and timeout details, activity. Package LISTS owns this
// file. The keys part of a user row goes through TrustPolicy (TRUST's), exactly as before.
//
// Row kinds besides SHELL's ('user', 'server', 'dm', 'relationship'), for REST answers that go through the same code
// as events (spec §5.2): 'readState' (POST /me/read, /servers/:id/read, GET /me/unread), 'notifyPref' (PUT
// /me/notify/:target, GET /me/notify), 'blocked' ({userId, blocked}: /bootstrap's `blocked` and TRUST's block
// actions), 'dmHidden' ({id, hidden}: closing a DM on this device, as the web does).
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../store/database.dart';
import '../registry.dart';
import '../sync.dart';

/// Meta keys LISTS writes.
abstract final class ListsMeta {
  /// The rail layout (`{folders, order, focus}`), from /bootstrap's me.rail and rail:update.
  static const rail = 'lists.rail';

  /// notify:settings / GET /me/notify's settings (quiet hours, previews).
  static const notifySettings = 'lists.notifySettings';

  /// Server-clock ms when GET /me/unread was last applied: messages after it count as unread where no marker is
  /// known yet.
  static const unreadSince = 'lists.unreadSince';
}

/// The category a channel sits in, as the web's catOf: its own, else Text or Voice.
String categoryOf(Map<String, dynamic> c) {
  final cat = asStr(c['category']);
  if (cat != null && cat.trim().isNotEmpty) return cat;
  return asStr(c['type']) == 'voice' ? 'Voice' : 'Text';
}

void registerListsReducers(SyncRegistry r) {
  r.row('user', (sync, u) => applyUser(sync, asStr(u['id']) ?? '', u));
  r.row('server', applyServer);
  r.row('dm', applyDm);
  r.row('relationship', applyRelationship);
  r.row('readState', applyRead);
  r.row('notifyPref', applyNotifyPref);
  r.row('blocked', applyBlocked);
  r.row('dmHidden', applyDmHidden);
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
    final uid = asStr(u['id']);
    final sid = asStr(d['serverId']);
    if (uid == null || sid == null) return;
    await applyUser(sync, uid, u);
    await sync.db
        .into(sync.db.members)
        .insert(
          MembersCompanion.insert(serverId: sid, userId: uid, joinedAt: Value(DateTime.now().millisecondsSinceEpoch)),
          mode: InsertMode.insertOrIgnore,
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
    final sid = asStr(d['serverId']);
    final uid = asStr(d['userId']);
    if (sid == null || uid == null) return;
    final nick = asStr(d['nickname']);
    final n = await (sync.db.update(sync.db.members)..where((t) => t.serverId.equals(sid) & t.userId.equals(uid)))
        .write(MembersCompanion(nick: Value(nick == null || nick.isEmpty ? null : nick)));
    if (n == 0) {
      await sync.db
          .into(sync.db.members)
          .insert(
            MembersCompanion.insert(serverId: sid, userId: uid, nick: Value(nick)),
            mode: InsertMode.insertOrIgnore,
          );
    }
  });
  for (final name in ['channel:create', 'channel:update']) {
    r.event(name, (sync, data) => applyChannel(sync, asStr(asMap(data)['serverId']) ?? '', asMap(data)));
  }
  r.event('channel:delete', (sync, data) async {
    final id = asStr(asMap(data)['id']) ?? '';
    await (sync.db.delete(sync.db.channels)..where((t) => t.id.equals(id))).go();
    await (sync.db.delete(sync.db.messages)..where((t) => t.conversationId.equals(id))).go();
    await (sync.db.delete(sync.db.readStates)..where((t) => t.conversationId.equals(id))).go();
  });
  r.event('user:update', (sync, data) => applyUser(sync, asStr(asMap(data)['id']) ?? '', asMap(data)));
  r.event('relationship:update', (sync, data) async {
    final d = asMap(data);
    if (d['user'] is Map) await applyUser(sync, asStr(asMap(d['user'])['id']) ?? '', asMap(d['user']));
    await applyRelationship(sync, asMap(d['relationship']));
  });
  r.event('read:update', (sync, data) => applyRead(sync, asMap(data)));
  r.event('notify:update', (sync, data) => applyNotifyPref(sync, asMap(data)));
  r.event('notify:settings', (sync, data) async {
    if (data is Map) await sync.db.setMeta(ListsMeta.notifySettings, jsonEncode(data));
  });
  r.event('rail:update', (sync, data) async {
    final rail = asMap(data)['rail'];
    if (rail is Map) await sync.db.setMeta(ListsMeta.rail, jsonEncode(rail));
  });
  r.event('membership:update', (sync, data) async {
    final d = asMap(data);
    await _mergeServerJson(sync, asStr(d['serverId']), {'membership': d['membership']});
  });
  r.event('timeout:update', (sync, data) async {
    final d = asMap(data);
    final until = asInt(d['until']);
    await _mergeServerJson(sync, asStr(d['serverId']), {
      'timeout': until == null ? null : {'until': until, 'reason': d['reason']},
    });
  });
  r.event('user:activity', (sync, data) async {
    for (final a in asList(data)) {
      final x = asMap(a);
      final id = asStr(x['id']);
      if (id == null) continue;
      final have = await (sync.db.select(sync.db.users)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (have == null) continue;
      final merged = {..._json(have.json), 'activity': x['activity']};
      await (sync.db.update(
        sync.db.users,
      )..where((t) => t.id.equals(id))).write(UsersCompanion(json: Value(jsonEncode(merged))));
    }
  });
}

Map<String, dynamic> _json(String? s) {
  if (s == null || s.isEmpty) return {};
  try {
    final v = jsonDecode(s);
    return v is Map ? Map<String, dynamic>.from(v) : {};
  } catch (_) {
    return {};
  }
}

Future<void> _mergeServerJson(Sync sync, String? id, Map<String, dynamic> extra) async {
  if (id == null) return;
  final have = await (sync.db.select(sync.db.servers)..where((t) => t.id.equals(id))).getSingleOrNull();
  if (have == null) return;
  await (sync.db.update(
    sync.db.servers,
  )..where((t) => t.id.equals(id))).write(ServersCompanion(json: Value(jsonEncode({..._json(have.json), ...extra}))));
}

/// A custom status as one line: emoji, then text.
String? customStatusLine(Object? cs) {
  final m = asMap(cs);
  final line = [asStr(m['emoji']) ?? '', asStr(m['text']) ?? ''].where((x) => x.trim().isNotEmpty).join(' ').trim();
  return line.isEmpty ? null : line;
}

Future<void> applyUser(Sync sync, String id, Map<String, dynamic> u) async {
  if (id.isEmpty) return;
  final pk = asStr(u['publicKey']);
  if (pk != null) sync.trust.see(id, pk, asStr(u['signPublicKey']));
  final pinned = sync.trust.keysOf(id);
  final have = await (sync.db.select(sync.db.users)..where((t) => t.id.equals(id))).getSingleOrNull();
  final merged = {if (have != null) ..._json(have.json), ...u};
  final profile = asMap(merged['profile']);
  await sync.db
      .into(sync.db.users)
      .insertOnConflictUpdate(
        UsersCompanion.insert(
          id: id,
          username: Value(asStr(merged['username']) ?? ''),
          // The server keeps it in the profile (publicUser: profile.displayName); a flat one is from older shapes.
          displayName: Value(asStr(profile['displayName']) ?? asStr(merged['displayName'])),
          // What TrustPolicy believes, not what the server says (a refused key change keeps the pinned key).
          publicKey: Value(pinned?.publicKey ?? pk ?? have?.publicKey),
          signPublicKey: Value(pinned?.signPublicKey ?? asStr(merged['signPublicKey'])),
          pq: Value(asStr(merged['pq'])),
          presence: Value(merged['presence'] is String ? merged['presence'] as String : have?.presence),
          avatar: Value(asStr(merged['avatar'])),
          // Only the account's own row (selfUser) carries its chosen status.
          status: Value(asStr(merged['status']) ?? have?.status),
          customStatus: Value(customStatusLine(profile['customStatus'])),
          bot: Value(merged['bot'] == true),
          json: Value(jsonEncode(merged)),
        ),
      );
  // selfUser carries the rail layout (the web's folders and order).
  if (u['rail'] is Map) await sync.db.setMeta(ListsMeta.rail, jsonEncode(u['rail']));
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
  final have = await (sync.db.select(sync.db.servers)..where((t) => t.id.equals(id))).getSingleOrNull();
  int? position = have?.position;
  if (position == null) {
    // A server joined later goes after the ones there (the rail's default order is when you joined).
    final max = sync.db.servers.position.max();
    final row = await (sync.db.selectOnly(sync.db.servers)..addColumns([max])).getSingle();
    position = (row.read(max) ?? -1) + 1;
  }
  // server:update carries the whole record (serializeServer); keep what other events added (membership, timeout).
  final merged = {
    if (have != null) ...{
      for (final e in _json(have.json).entries)
        if (e.key == 'membership' || e.key == 'timeout') e.key: e.value,
    },
    ...s,
  };
  await sync.db
      .into(sync.db.servers)
      .insertOnConflictUpdate(
        ServersCompanion.insert(
          id: id,
          name: asStr(s['name']) ?? have?.name ?? '',
          ownerId: Value(asStr(s['ownerId']) ?? have?.ownerId),
          // The server's record of a server (serializeServer) has no keyEpoch: only key states set it
          // (Account.takeKeyState). A server:update for a role or channel change must not reset it to 0.
          keyEpoch: asInt(s['keyEpoch']) != null ? Value(asInt(s['keyEpoch'])!) : const Value.absent(),
          json: Value(jsonEncode(merged)),
          kind: Value(asStr(s['kind']) ?? have?.kind ?? 'server'),
          icon: Value(s.containsKey('icon') ? asStr(s['icon']) : have?.icon),
          position: Value(position),
        ),
      );
  if (s['channels'] is List) {
    final ids = <String>[];
    final cats = <String>[];
    for (final c in asList(s['channels'])) {
      final ch = asMap(c);
      await applyChannel(sync, id, ch);
      if (asStr(ch['id']) != null) ids.add(ch['id'] as String);
      final cat = categoryOf(ch);
      if (!cats.contains(cat)) cats.add(cat);
    }
    await (sync.db.delete(sync.db.channels)..where((t) => t.serverId.equals(id) & t.id.isNotIn(ids))).go();
    // Categories in the server's order (categoryOrder: 'cat:<name>' keys), then as their channels come.
    final order = [
      for (final k in asList(s['categoryOrder']))
        if (k is String && k.startsWith('cat:')) k.substring(4),
    ];
    final sorted = [
      for (final o in order)
        if (cats.contains(o)) o,
      for (final c in cats)
        if (!order.contains(c)) c,
    ];
    await (sync.db.delete(sync.db.categories)..where((t) => t.serverId.equals(id))).go();
    for (var i = 0; i < sorted.length; i++) {
      await sync.db
          .into(sync.db.categories)
          .insertOnConflictUpdate(
            CategoriesCompanion.insert(id: '$id/${sorted[i]}', serverId: id, name: sorted[i], position: Value(i)),
          );
    }
  }
  // serializeServer sends memberIds (ids); older shapes had members (ids or records).
  final members = s['memberIds'] is List ? asList(s['memberIds']) : asList(s['members']);
  final nicks = asMap(s['nicknames']);
  final roles = asMap(s['memberRoles']);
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
      if (s.containsKey('nicknames') || s.containsKey('memberRoles')) {
        final nick = asStr(nicks[uid]);
        await (sync.db.update(sync.db.members)..where((t) => t.serverId.equals(id) & t.userId.equals(uid))).write(
          MembersCompanion(
            nick: s.containsKey('nicknames') ? Value(nick == null || nick.isEmpty ? null : nick) : const Value.absent(),
            roles: s.containsKey('memberRoles') ? Value(jsonEncode(asList(roles[uid]))) : const Value.absent(),
          ),
        );
      }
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
          categoryId: Value('${asStr(c['serverId']) ?? serverId}/${categoryOf(c)}'),
          topic: Value(asStr(c['topic'])),
          json: Value(jsonEncode(c)),
        ),
      );
}

Future<void> removeServer(Sync sync, String id) async {
  await sync.db.transaction(() async {
    final chans = await (sync.db.select(sync.db.channels)..where((t) => t.serverId.equals(id))).get();
    final ids = chans.map((c) => c.id).toList();
    await (sync.db.delete(sync.db.messages)..where((t) => t.conversationId.isIn(ids))).go();
    await (sync.db.delete(sync.db.readStates)..where((t) => t.conversationId.isIn(ids))).go();
    await (sync.db.delete(sync.db.channels)..where((t) => t.serverId.equals(id))).go();
    await (sync.db.delete(sync.db.categories)..where((t) => t.serverId.equals(id))).go();
    await (sync.db.delete(sync.db.members)..where((t) => t.serverId.equals(id))).go();
    await (sync.db.delete(sync.db.servers)..where((t) => t.id.equals(id))).go();
  });
}

Future<void> applyDm(Sync sync, Map<String, dynamic> d) async {
  final id = asStr(d['id']);
  if (id == null) return;
  final have = await (sync.db.select(sync.db.dms)..where((t) => t.id.equals(id))).getSingleOrNull();
  final last = asInt(d['lastMessageAt']) ?? have?.lastAt;
  // A closed DM comes back when something new is said in it (the web's rule).
  final hidden = (have?.hidden ?? false) && !(last != null && have?.lastAt != null && last > have!.lastAt!);
  await sync.db
      .into(sync.db.dms)
      .insertOnConflictUpdate(
        DmsCompanion.insert(
          id: id,
          userId: asStr(d['userId']) ?? have?.userId ?? '',
          seenPq: Value(have?.seenPq ?? false),
          lastAt: Value(last),
          hidden: Value(hidden),
          groupId: Value(have?.groupId),
        ),
      );
}

Future<void> applyDmHidden(Sync sync, Map<String, dynamic> d) async {
  final id = asStr(d['id']);
  if (id == null) return;
  await (sync.db.update(
    sync.db.dms,
  )..where((t) => t.id.equals(id))).write(DmsCompanion(hidden: Value(d['hidden'] != false)));
}

Future<void> applyRelationship(Sync sync, Map<String, dynamic> r) async {
  final uid = asStr(r['userId']);
  if (uid == null) return;
  if (r['removed'] == true) {
    // Blocking removes the friendship too; the block itself stays.
    await (sync.db.delete(
      sync.db.relationships,
    )..where((t) => t.userId.equals(uid) & t.type.equals('blocked').not())).go();
    return;
  }
  await sync.db
      .into(sync.db.relationships)
      .insertOnConflictUpdate(
        RelationshipsCompanion.insert(userId: uid, type: asStr(r['type']) ?? asStr(r['direction']) ?? 'mutual'),
      );
}

/// {userId, blocked}: a block (from /bootstrap's `blocked` or a block made here) or its end.
Future<void> applyBlocked(Sync sync, Map<String, dynamic> r) async {
  final uid = asStr(r['userId']);
  if (uid == null) return;
  if (r['blocked'] == false) {
    await (sync.db.delete(sync.db.relationships)..where((t) => t.userId.equals(uid) & t.type.equals('blocked'))).go();
    return;
  }
  await sync.db
      .into(sync.db.relationships)
      .insertOnConflictUpdate(RelationshipsCompanion.insert(userId: uid, type: 'blocked'));
}

Future<void> applyRead(Sync sync, Map<String, dynamic> st) async {
  final conv = asStr(st['conv']);
  if (conv == null) return;
  // Thread markers (t:) and voice-chat ping markers belong to MESSAGES' threads (later); the list shows channels.
  if (conv.startsWith('t:')) return;
  final id = conv.contains(':') ? conv.substring(conv.indexOf(':') + 1) : conv;
  final have = await (sync.db.select(sync.db.readStates)..where((t) => t.conversationId.equals(id))).getSingleOrNull();
  await sync.db
      .into(sync.db.readStates)
      .insertOnConflictUpdate(
        ReadStatesCompanion.insert(
          conversationId: id,
          lastReadId: Value(st.containsKey('lastReadId') ? asStr(st['lastReadId']) : have?.lastReadId),
          unread: Value(asInt(st['unread']) ?? 0),
          mentions: Value((asInt(st['mentions']) ?? 0) + (asInt(st['threadMentions']) ?? 0)),
        ),
      );
}

/// notify:update / PUT /me/notify/:target: {target, level, muteUntil, suppressEveryone}. The level column keeps the
/// level, or a small JSON object when a timed mute or the @everyone switch is set too (NotifyPref.decode reads both).
Future<void> applyNotifyPref(Sync sync, Map<String, dynamic> p) async {
  final target = asStr(p['target']);
  if (target == null) return;
  final level = asStr(p['level']) ?? 'default';
  final until = asInt(p['muteUntil']);
  final sup = p['suppressEveryone'] == true;
  if (level == 'default' && until == null && !sup) {
    await (sync.db.delete(sync.db.notifyPrefs)..where((t) => t.target.equals(target))).go();
    return;
  }
  final stored = until == null && !sup ? level : jsonEncode({'level': level, 'muteUntil': ?until, if (sup) 'e': 1});
  await sync.db
      .into(sync.db.notifyPrefs)
      .insertOnConflictUpdate(NotifyPrefsCompanion.insert(target: target, level: stored));
}
