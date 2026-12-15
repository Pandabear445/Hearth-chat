// /bootstrap into the local database, and the reducers for the server's live events (events.dart lists which). The
// cryptography is not here: a MessageOpener (the account, through the Rust core) opens messages, and key states go to
// a handler that unwraps server keys. Trust decisions go through TrustPolicy.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../store/database.dart';
import '../trust/trust_policy.dart';
import 'events.dart';

/// A message opened by the Rust core.
class Opened {
  const Opened(this.text, this.format, {required this.verified, this.bound = true});
  final String? text;
  final String format;

  /// The author's signature (channel) or the pinned key it opened with (DM) checks out.
  final bool verified;

  /// binding.js: the payload's id, reply and time match what the server says about the message.
  final bool bound;

  bool get trusted => verified && bound;
}

abstract class MessageOpener {
  /// A channel message (message:new / update / history). Null if it cannot be opened (yet).
  Future<Opened?> openChannel(Map<String, dynamic> m);

  /// A DM message.
  Future<Opened?> openDm(Map<String, dynamic> m);
}

typedef KeyStateHandler = Future<void> Function(Map<String, dynamic> state);

String? _s(Object? v) => v is String ? v : null;
int? _i(Object? v) => v is num ? v.toInt() : null;
Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Object?> _l(Object? v) => v is List ? v : const [];

class Sync {
  Sync(this.db, this.trust, {this.opener, this.onKeyState});

  final CindrlyDatabase db;
  final TrustPolicy trust;
  MessageOpener? opener;
  KeyStateHandler? onKeyState;

  /// Ephemeral state (not stored).
  final presence = <String, String>{};
  final typing = <String, DateTime>{}; // "<conversation>/<userId>" -> when
  int configVersion = 0;
  bool maintenance = false;

  /// Events seen that nothing handles yet, by name (for the checklist and logs).
  final unhandled = <String, int>{};

  /// Ids of messages deleted in this session: a late message:new / update (or a history page) never brings one back.
  final _deleted = <String>{};
  static const _maxDeleted = 10000;

  // Everything below runs one at a time, in the order it was called: a Stream doesn't wait for an async listener,
  // and a reducer that awaits (opening a message can fetch a user) must not let a later event (its delete, a newer
  // edit, a bootstrap) finish first.
  Future<void> _tail = Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() f) {
    final r = _tail.then((_) => f());
    _tail = r.then<void>((_) {}, onError: (Object _) {});
    return r;
  }

  /// Resolves once everything queued so far has been applied.
  Future<void> get idle => _serial(() async {});

  // ---------------------------------------------------------------------------------------------- bootstrap

  /// /bootstrap (at sign-in, and again after every reconnect: the server doesn't replay what was missed).
  Future<void> applyBootstrap(Map<String, dynamic> boot) => _serial(() => _applyBootstrap(boot));

  /// After a reconnect (app.js runs loadBootstrap on every socket 'connect'): fetches /bootstrap and applies it in
  /// the queue's order, so the events that arrive meanwhile are applied after it.
  Future<void> resync(Future<Map<String, dynamic>> Function() fetch) => _serial(() async {
    await _applyBootstrap(await fetch());
  });

  Future<void> _applyBootstrap(Map<String, dynamic> boot) async {
    final me = _m(boot['me']);
    final serverNow = _i(boot['serverNow']);
    await db.transaction(() async {
      if (_s(me['id']) != null) await db.setMeta('me', me['id'] as String);
      if (serverNow != null) {
        await db.setMeta('serverOffset', '${serverNow - DateTime.now().millisecondsSinceEpoch}');
      }
      final users = _m(boot['users']);
      for (final e in users.entries) {
        await _user(e.key, _m(e.value));
      }
      if (_s(me['id']) != null) await _user(me['id'] as String, me);
      for (final s in _l(boot['servers'])) {
        await _server(_m(s));
      }
      for (final d in _l(boot['dms'])) {
        await _dm(_m(d));
      }
      final rel = boot['relationships'];
      if (rel is Map) {
        for (final e in rel.entries) {
          await _relationship({'userId': e.key, ..._m(e.value)});
        }
      } else {
        for (final r in _l(rel)) {
          await _relationship(_m(r));
        }
      }
    });
    final ks = _m(boot['keyStates']);
    for (final k in ks.values) {
      await onKeyState?.call(_m(k));
    }
  }

  // ------------------------------------------------------------------------------------------------- events

  /// Applies one server event (after every one queued before it). Returns false for the ones not handled yet
  /// (events.dart, deferred).
  Future<bool> apply(String name, Object? data) => _serial(() => _apply(name, data));

  void _tombstone(Iterable<String> ids) {
    _deleted.addAll(ids);
    if (_deleted.length > _maxDeleted) _deleted.removeAll(_deleted.take(_deleted.length - _maxDeleted).toList());
  }

  Future<bool> _apply(String name, Object? data) async {
    final d = _m(data);
    switch (name) {
      case 'message:new':
      case 'message:update':
        await _channelMessage(d);
      case 'message:delete':
        _tombstone([?_s(d['id'])]);
        await (db.delete(db.messages)..where((t) => t.id.equals(_s(d['id']) ?? ''))).go();
      case 'message:delete-bulk':
        final ids = _l(d['messages']).map((m) => _s(_m(m)['id'])).whereType<String>().toList();
        _tombstone(ids);
        await (db.delete(db.messages)..where((t) => t.id.isIn(ids))).go();
      case 'dm:message':
        if (d['user'] is Map) await _user(_s(_m(d['user'])['id']) ?? '', _m(d['user']));
        await _dm(_m(d['dm']));
        await _dmMessage(_m(d['message']));
      case 'dm:update':
        await _dmMessage(d);
      case 'dm:delete':
        _tombstone([?_s(d['id'])]);
        await (db.delete(db.messages)..where((t) => t.id.equals(_s(d['id']) ?? ''))).go();
      case 'dm:cleared':
        await _dmCleared(d);
      case 'keys:state':
        await onKeyState?.call(d);
      case 'server:add':
        for (final e in _m(d['users']).entries) {
          await _user(e.key, _m(e.value));
        }
        await _server(_m(d['server']));
        if (d['keyState'] is Map) await onKeyState?.call(_m(d['keyState']));
      case 'server:update':
        await _server(d);
      case 'server:remove':
        await _removeServer(_s(d['serverId']) ?? '');
      case 'member:add':
        final u = _m(d['user']);
        await _user(_s(u['id']) ?? '', u);
        await db
            .into(db.members)
            .insertOnConflictUpdate(
              MembersCompanion.insert(serverId: _s(d['serverId']) ?? '', userId: _s(u['id']) ?? ''),
            );
      case 'member:remove':
        await (db.delete(
          db.members,
        )..where((t) => t.serverId.equals(_s(d['serverId']) ?? '') & t.userId.equals(_s(d['userId']) ?? ''))).go();
      case 'member:nick':
        await db
            .into(db.members)
            .insertOnConflictUpdate(
              MembersCompanion.insert(
                serverId: _s(d['serverId']) ?? '',
                userId: _s(d['userId']) ?? '',
                nick: Value(_s(d['nickname'])),
              ),
            );
      case 'channel:create':
      case 'channel:update':
        await _channel(_s(d['serverId']) ?? '', d);
      case 'channel:delete':
        await (db.delete(db.channels)..where((t) => t.id.equals(_s(d['id']) ?? ''))).go();
        await (db.delete(db.messages)..where((t) => t.conversationId.equals(_s(d['id']) ?? ''))).go();
      case 'user:update':
        await _user(_s(d['id']) ?? '', d);
      case 'relationship:update':
        if (d['user'] is Map) await _user(_s(_m(d['user'])['id']) ?? '', _m(d['user']));
        await _relationship(_m(d['relationship']));
      case 'read:update':
        await _read(d);
      case 'user:presence':
        for (final p in _l(data)) {
          final x = _m(p);
          final id = _s(x['id']);
          if (id == null) continue;
          final pr = x['presence'];
          presence[id] = pr is String ? pr : jsonEncode(pr);
        }
      case 'typing':
        final conv = _s(d['channelId']) ?? _s(d['dmId']);
        if (conv != null) typing['$conv/${_s(d['userId'])}'] = DateTime.now();
      case 'config:update':
        configVersion++;
      case 'server:maintenance':
        maintenance = d['on'] == true || d['message'] is String;
      case 'session:revoked':
      case 'flood':
      case 'server:restarting':
        break; // the connection acts on these (realtime/socket.dart)
      default:
        unhandled[name] = (unhandled[name] ?? 0) + 1;
        return false;
    }
    final info = eventInfo(name);
    return info != null && info.status != EventStatus.deferred;
  }

  // ------------------------------------------------------------------------------------------------ helpers

  Future<void> _user(String id, Map<String, dynamic> u) async {
    if (id.isEmpty) return;
    final pk = _s(u['publicKey']);
    if (pk != null) trust.see(id, pk, _s(u['signPublicKey']));
    final pinned = trust.keysOf(id);
    final have = await (db.select(db.users)..where((t) => t.id.equals(id))).getSingleOrNull();
    final merged = {if (have != null) ...jsonDecode(have.json) as Map<String, dynamic>, ...u};
    await db
        .into(db.users)
        .insertOnConflictUpdate(
          UsersCompanion.insert(
            id: id,
            username: Value(_s(merged['username']) ?? ''),
            // The server keeps it in the profile (publicUser: profile.displayName); a flat one is from older shapes.
            displayName: Value(_s(_m(merged['profile'])['displayName']) ?? _s(merged['displayName'])),
            // What TrustPolicy believes, not what the server says (a refused key change keeps the pinned key).
            publicKey: Value(pinned?.publicKey ?? pk),
            signPublicKey: Value(pinned?.signPublicKey ?? _s(merged['signPublicKey'])),
            pq: Value(_s(merged['pq'])),
            presence: Value(merged['presence'] is String ? merged['presence'] as String : have?.presence),
            json: Value(jsonEncode(merged)),
          ),
        );
    if (pinned != null) {
      await db
          .into(db.pins)
          .insertOnConflictUpdate(
            PinsCompanion.insert(userId: id, publicKey: pinned.publicKey, signPublicKey: Value(pinned.signPublicKey)),
          );
    }
  }

  Future<void> _server(Map<String, dynamic> s) async {
    final id = _s(s['id']);
    if (id == null) return;
    await db
        .into(db.servers)
        .insertOnConflictUpdate(
          ServersCompanion.insert(
            id: id,
            name: _s(s['name']) ?? '',
            ownerId: Value(_s(s['ownerId'])),
            // The server's record of a server (serializeServer) has no keyEpoch: only key states set it
            // (Account.takeKeyState). A server:update for a role or channel change must not reset it to 0.
            keyEpoch: _i(s['keyEpoch']) != null ? Value(_i(s['keyEpoch'])!) : const Value.absent(),
            json: Value(jsonEncode(s)),
          ),
        );
    if (s['channels'] is List) {
      final ids = <String>[];
      for (final c in _l(s['channels'])) {
        final ch = _m(c);
        await _channel(id, ch);
        if (_s(ch['id']) != null) ids.add(ch['id'] as String);
      }
      await (db.delete(db.channels)..where((t) => t.serverId.equals(id) & t.id.isNotIn(ids))).go();
    }
    // serializeServer sends memberIds (ids); older shapes had members (ids or records).
    final members = s['memberIds'] is List ? _l(s['memberIds']) : _l(s['members']);
    if (s['memberIds'] is List || s['members'] is List) {
      final ids = <String>[];
      for (final m in members) {
        final uid = m is String ? m : _s(_m(m)['id']) ?? _s(_m(m)['userId']);
        if (uid == null) continue;
        ids.add(uid);
        await db
            .into(db.members)
            .insert(
              MembersCompanion.insert(serverId: id, userId: uid),
              mode: InsertMode.insertOrIgnore,
            );
      }
      // A whole list: whoever isn't in it any more left.
      await (db.delete(db.members)..where((t) => t.serverId.equals(id) & t.userId.isNotIn(ids))).go();
    }
  }

  Future<void> _channel(String serverId, Map<String, dynamic> c) async {
    final id = _s(c['id']);
    if (id == null) return;
    await db
        .into(db.channels)
        .insertOnConflictUpdate(
          ChannelsCompanion.insert(
            id: id,
            serverId: _s(c['serverId']) ?? serverId,
            name: _s(c['name']) ?? '',
            type: Value(_s(c['type']) ?? 'text'),
            position: Value(_i(c['position']) ?? 0),
          ),
        );
  }

  Future<void> _removeServer(String id) async {
    await db.transaction(() async {
      final chans = await (db.select(db.channels)..where((t) => t.serverId.equals(id))).get();
      await (db.delete(db.messages)..where((t) => t.conversationId.isIn(chans.map((c) => c.id)))).go();
      await (db.delete(db.channels)..where((t) => t.serverId.equals(id))).go();
      await (db.delete(db.members)..where((t) => t.serverId.equals(id))).go();
      await (db.delete(db.groupKeys)..where((t) => t.serverId.equals(id))).go();
      await (db.delete(db.servers)..where((t) => t.id.equals(id))).go();
    });
  }

  Future<void> _dm(Map<String, dynamic> d) async {
    final id = _s(d['id']);
    if (id == null) return;
    final have = await (db.select(db.dms)..where((t) => t.id.equals(id))).getSingleOrNull();
    await db
        .into(db.dms)
        .insertOnConflictUpdate(
          DmsCompanion.insert(
            id: id,
            userId: _s(d['userId']) ?? have?.userId ?? '',
            seenPq: Value(have?.seenPq ?? false),
            lastAt: Value(_i(d['lastMessageAt']) ?? have?.lastAt),
          ),
        );
  }

  Future<void> _relationship(Map<String, dynamic> r) async {
    final uid = _s(r['userId']);
    if (uid == null) return;
    if (r['removed'] == true) {
      await (db.delete(db.relationships)..where((t) => t.userId.equals(uid))).go();
      return;
    }
    await db
        .into(db.relationships)
        .insertOnConflictUpdate(
          RelationshipsCompanion.insert(userId: uid, type: _s(r['type']) ?? _s(r['direction']) ?? 'friend'),
        );
  }

  Future<void> _read(Map<String, dynamic> st) async {
    final conv = _s(st['conv']);
    if (conv == null) return;
    final id = conv.contains(':') ? conv.substring(conv.indexOf(':') + 1) : conv;
    await db
        .into(db.readStates)
        .insertOnConflictUpdate(
          ReadStatesCompanion.insert(
            conversationId: id,
            lastReadId: Value(_s(st['lastReadId'])),
            unread: Value(_i(st['unread']) ?? 0),
            mentions: Value(_i(st['mentions']) ?? 0),
          ),
        );
  }

  Future<void> _dmCleared(Map<String, dynamic> d) async {
    final dmId = _s(d['dmId']) ?? '';
    final ids = _l(d['ids']).whereType<String>().toList();
    final upTo = _s(d['upTo']);
    if (ids.isNotEmpty) {
      await (db.delete(db.messages)..where((t) => t.id.isIn(ids))).go();
    } else if (upTo != null) {
      // Ids sort by time (the server's ids are time-ordered strings), so "up to" is a string comparison.
      await (db.delete(
        db.messages,
      )..where((t) => t.conversationId.equals(dmId) & t.id.isSmallerOrEqualValue(upTo))).go();
    }
  }

  /// Whether a message (new, edited or from history) may be stored: not one deleted this session, and never an older
  /// version over a newer one (two quick edits, or a message:new arriving after its edit).
  Future<bool> _newer(String id, Map<String, dynamic> m) async {
    if (_deleted.contains(id)) return false;
    final have = await (db.select(db.messages)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (have == null) return true;
    final was = have.editedAt;
    if (was == null) return true;
    final now = _i(m['editedAt']);
    return now != null && now >= was;
  }

  Future<void> _channelMessage(Map<String, dynamic> m) async {
    final id = _s(m['id']);
    if (id == null || !await _newer(id, m)) return;
    final o = await opener?.openChannel(m);
    await db
        .into(db.messages)
        .insertOnConflictUpdate(
          MessagesCompanion.insert(
            id: id,
            conversationId: _s(m['channelId']) ?? '',
            kind: 'c',
            serverId: Value(_s(m['serverId'])),
            authorId: _s(m['authorId']) ?? '',
            ciphertext: _s(m['ciphertext']) ?? '',
            epoch: Value(_i(m['epoch'])),
            createdAt: _i(m['createdAt']) ?? 0,
            editedAt: Value(_i(m['editedAt'])),
            replyTo: Value(_s(m['replyTo'])),
            threadId: Value(_s(m['threadId'])),
            body: Value(o?.text),
            format: Value(o?.format),
            verified: Value(o?.trusted ?? false),
          ),
        );
  }

  Future<void> _dmMessage(Map<String, dynamic> m) async {
    final id = _s(m['id']);
    if (id == null || !await _newer(id, m)) return;
    final o = await opener?.openDm(m);
    if (o != null && o.format == 'd3') {
      await (db.update(
        db.dms,
      )..where((t) => t.id.equals(_s(m['dmId']) ?? ''))).write(const DmsCompanion(seenPq: Value(true)));
    }
    await db
        .into(db.messages)
        .insertOnConflictUpdate(
          MessagesCompanion.insert(
            id: id,
            conversationId: _s(m['dmId']) ?? '',
            kind: 'd',
            authorId: _s(m['authorId']) ?? '',
            ciphertext: _s(m['ciphertext']) ?? '',
            createdAt: _i(m['createdAt']) ?? 0,
            editedAt: Value(_i(m['editedAt'])),
            replyTo: Value(_s(m['replyTo'])),
            body: Value(o?.text),
            format: Value(o?.format),
            verified: Value(o?.trusted ?? false),
          ),
        );
  }
}
