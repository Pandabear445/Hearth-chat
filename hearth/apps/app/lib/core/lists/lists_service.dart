// LISTS' actions (M4 spec §5.2, §5.5): every one goes to the server first; what comes back (a REST answer or the
// event that follows) is applied through the same reducer (sync.applyRow), so the database stays the only copy.
// Membership changes (leave, kick, a new group) only call the REST route: TRUST's key manager acts on the events.
import 'package:drift/drift.dart';

import 'dart:async';

import '../../app/contracts/contracts.dart';
import '../api/api_error.dart';
import '../sync/reducers/lists.dart' show ListsMeta;
import '../sync/registry.dart' show asList, asMap, asStr;
import 'queries.dart';

/// The read marker is sent a moment after it moves (app.js syncRead: 600 ms), so scrolling a busy channel is one
/// request.
const readDebounce = Duration(milliseconds: 600);

class ListsService implements ListsActions {
  ListsService(this.s) : queries = ListsQueries(s.db, me: () => s.userId, nowMs: () => s.clock.nowMs());

  final Session s;
  final ListsQueries queries;
  final _readTimers = <String, Timer>{};
  bool _closed = false;

  static String convKey(ConversationRef c) => switch (c) {
    DmRef(:final dmId) => 'd:$dmId',
    ChannelRef(:final channelId) => 'c:$channelId',
    GroupRef(:final channelId) => 'c:$channelId',
  };

  // ------------------------------------------------------------------------------------------ start / refresh

  /// GET /me/unread and GET /me/notify (the web's applyUserState at start-up and after every reconnect).
  Future<void> refresh() async {
    try {
      final u = await s.api.get('/me/unread');
      final since = s.clock.nowMs();
      for (final e in asMap(u['states']).entries) {
        await s.sync.applyRow('readState', {...asMap(e.value), 'conv': e.key});
      }
      await s.db.setMeta(ListsMeta.unreadSince, '$since');
    } on ApiError {
      // Offline or an older server: the counts stay as they were.
    }
    try {
      final n = await s.api.get('/me/notify');
      final prefs = asMap(n['prefs']);
      await s.db.delete(s.db.notifyPrefs).go();
      for (final e in prefs.entries) {
        await s.sync.applyRow('notifyPref', {...asMap(e.value), 'target': e.key});
      }
      if (n['settings'] is Map) await s.sync.apply('notify:settings', n['settings']);
    } on ApiError {
      // As above.
    }
  }

  // -------------------------------------------------------------------------------------------------- reading

  @override
  Future<void> markRead(ConversationRef c, String messageId) async {
    if (messageId.isEmpty || messageId.startsWith('pending-')) return;
    final conv = convKey(c);
    final have = await (s.db.select(s.db.readStates)..where((t) => t.conversationId.equals(c.id))).getSingleOrNull();
    final last = have?.lastReadId;
    final moved = last == null || messageId.compareTo(last) > 0;
    if (!moved && (have?.unread ?? 0) == 0 && (have?.mentions ?? 0) == 0) return;
    await s.sync.applyRow('readState', {
      'conv': conv,
      'lastReadId': moved ? messageId : last,
      'unread': 0,
      'mentions': 0,
    });
    if (!moved) return;
    _readTimers[conv]?.cancel();
    _readTimers[conv] = Timer(readDebounce, () => unawaited(_sendRead(conv, messageId)));
  }

  Future<void> _sendRead(String conv, String messageId, {bool threads = false}) async {
    _readTimers.remove(conv);
    if (_closed) return;
    try {
      final r = await s.api.post('/me/read', {'conv': conv, 'messageId': messageId, if (threads) 'threads': true});
      await s.sync.applyRow('readState', r);
    } on ApiError {
      // The next read (or the next start's GET /me/unread) sets it right.
    }
  }

  /// "Mark as read" from a menu: up to the newest message stored, channels with their threads (app.js markConvRead).
  @override
  Future<void> markConversationRead(ConversationRef c) async {
    final last = await _lastMessageId(c.id);
    final conv = convKey(c);
    await s.sync.applyRow('readState', {'conv': conv, 'lastReadId': ?last, 'unread': 0, 'mentions': 0});
    if (last == null) return;
    _readTimers.remove(conv)?.cancel();
    await _sendRead(conv, last, threads: c is! DmRef);
  }

  Future<String?> _lastMessageId(String convId) async {
    final rows =
        await (s.db.select(s.db.messages)
              ..where((t) => t.conversationId.equals(convId) & t.pending.equals(false))
              ..orderBy([(t) => OrderingTerm.desc(t.id)])
              ..limit(1))
            .get();
    return rows.firstOrNull?.id;
  }

  /// "Mark as read" on a server: every channel, at once here, then the server's answer (POST /servers/:id/read).
  Future<void> markServerRead(String serverId) async {
    final chans = await (s.db.select(s.db.channels)..where((t) => t.serverId.equals(serverId))).get();
    for (final c in chans) {
      await s.sync.applyRow('readState', {'conv': 'c:${c.id}', 'unread': 0, 'mentions': 0});
    }
    final r = await s.api.post('/servers/$serverId/read');
    for (final st in asList(r['states'])) {
      await s.sync.applyRow('readState', asMap(st));
    }
  }

  // ------------------------------------------------------------------------------------- notification levels

  /// L11: 'default' | 'all' | 'mentions' | 'none' for a server ('s:'), channel ('c:') or DM ('d:').
  Future<void> setNotify(String target, String level) async {
    final r = await s.api.request('PUT', '/me/notify/${Uri.encodeComponent(target)}', {'level': level});
    await s.sync.applyRow('notifyPref', asMap(r));
  }

  // ------------------------------------------------------------------------------------------------- servers

  /// L6: a blank server (templates are LATER), opened at its first channel.
  Future<String> createServer(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const UserFacingError('Give your server a name.');
    final r = await s.api.post('/servers', {'name': trimmed});
    await _applyServer(r);
    final id = r['id'] as String;
    _openServerFrom(id, r);
    return id;
  }

  Future<void> _applyServer(Map<String, dynamic> r) async {
    final ks = r['keyState'];
    await s.sync.applyRow('server', Map<String, dynamic>.from(r)..remove('keyState'));
    if (ks is Map) await s.sync.onKeyState?.call(Map<String, dynamic>.from(ks));
  }

  void _openServerFrom(String id, Map<String, dynamic> r) {
    final first = asList(r['channels']).map(asMap).where((c) => c['type'] == 'text').firstOrNull;
    final cid = asStr(first?['id']);
    s.nav.go(cid == null ? ServerHomeLocation(id) : ChannelLocation(id, cid));
  }

  /// L5: GET /invites/:code (name, icon, member count, already a member).
  Future<Map<String, dynamic>> invitePreview(String code) => s.api.get('/invites/${Uri.encodeComponent(code)}');

  /// L5: joins and opens the server at its first text channel.
  Future<void> join(String code) async {
    final r = await s.account.join(code);
    s.nav.go(r.channelId == null ? ServerHomeLocation(r.serverId) : ChannelLocation(r.serverId, r.channelId!));
  }

  /// "Invite people": a link that lasts [hours] (0: never) for [maxUses] (0: no limit). The same kind of link made
  /// in the last minutes comes back (reuse), as the web's dialog asks.
  Future<String> createInvite(String serverId, {int hours = 168, int maxUses = 0}) async {
    final r = await s.api.post('/servers/$serverId/invites', {
      'expiresHours': '$hours',
      'maxUses': '$maxUses',
      'reuse': true,
    });
    final code = asStr(r['code']);
    if (code == null) throw const UserFacingError('Couldn’t make an invite link.');
    return code;
  }

  /// L14: leave a server or group (the events remove it; TRUST's key manager rotates).
  Future<void> leave(String serverId) async {
    await s.api.post('/servers/$serverId/leave');
    // The server's server:remove follows; applying it now keeps the list right when the socket is slow.
    await s.sync.apply('server:remove', {'serverId': serverId});
    final l = s.nav.location.value;
    final inIt = switch (l) {
      ServerHomeLocation(:final serverId) => serverId,
      ChannelLocation(:final serverId) => serverId,
      GroupLocation(:final serverId) => serverId,
      _ => null,
    };
    if (inIt == serverId) s.nav.go(const HomeLocation());
  }

  /// Where a tap on a server's tile goes: the channel last open there on this device, else its first text channel.
  Future<NavLocation> serverEntry(String serverId) async {
    final last = await s.db.getMeta('lists.lastChannel.$serverId');
    final chans =
        await (s.db.select(s.db.channels)
              ..where((t) => t.serverId.equals(serverId) & t.type.equals('text'))
              ..orderBy([(t) => OrderingTerm(expression: t.position)]))
            .get();
    final pick = chans.where((c) => c.id == last).firstOrNull ?? chans.firstOrNull;
    return pick == null ? ServerHomeLocation(serverId) : ChannelLocation(serverId, pick.id);
  }

  /// Remembers the channel open in a server (per device).
  Future<void> rememberChannel(String serverId, String channelId) =>
      s.db.setMeta('lists.lastChannel.$serverId', channelId);

  // ---------------------------------------------------------------------------------------------- DMs, groups

  @override
  Future<void> openDm(String userId) async {
    final have = await (s.db.select(s.db.dms)..where((t) => t.userId.equals(userId))).getSingleOrNull();
    String id;
    if (have != null) {
      id = have.id;
    } else {
      final d = await s.api.post('/dms', {'userId': userId});
      await s.sync.applyRow('dm', d);
      id = d['id'] as String;
    }
    await s.sync.applyRow('dmHidden', {'id': id, 'hidden': false});
    s.nav.go(DmLocation(id));
  }

  /// L4: "New group": POST /groups with the people picked (and a name, if one was typed).
  Future<void> createGroup(List<String> userIds, {String name = ''}) async {
    if (userIds.isEmpty) throw const UserFacingError('Pick at least one person.');
    final r = await s.api.post('/groups', {'userIds': userIds, if (name.trim().isNotEmpty) 'name': name.trim()});
    await _applyServer(r);
    final chat = asList(r['channels']).map(asMap).where((c) => c['type'] == 'text').firstOrNull;
    final cid = asStr(chat?['id']);
    if (cid != null) s.nav.go(GroupLocation(r['id'] as String, cid));
  }

  /// L14: close a DM on this device (it comes back with the next message, as the web).
  Future<void> closeDm(String dmId) async {
    await s.sync.applyRow('dmHidden', {'id': dmId, 'hidden': true});
    final l = s.nav.location.value;
    if (l is DmLocation && l.dmId == dmId) s.nav.go(const HomeLocation());
  }

  // ------------------------------------------------------------------------------------------------- friends

  /// L7: "Add friend" by username (the server's own wording for every refusal).
  Future<void> addFriend(String username) async {
    final u = username.trim();
    if (u.isEmpty) throw const UserFacingError('Type a username.');
    await s.api.post('/friends', {'username': u});
  }

  Future<void> acceptFriend(String userId) => s.api.post('/friends/$userId/accept');

  /// Decline, cancel or remove: the same route.
  Future<void> removeFriend(String userId) async => s.api.delete('/friends/$userId');

  // --------------------------------------------------------------------------------------- presence, profile

  /// L13: Online, Idle, Do not disturb, Invisible (PATCH /me/status). The user:update that follows is applied too.
  Future<void> setStatus(String status) async {
    await s.api.patch('/me/status', {'status': status});
    await s.sync.applyRow('user', {'id': s.userId, 'status': status});
  }

  /// L10: the custom status (PUT /me/custom-status; empty clears it).
  Future<void> setCustomStatus({String emoji = '', String text = ''}) async {
    final r = await s.api.request('PUT', '/me/custom-status', {'emoji': emoji.trim(), 'text': text.trim()});
    if (r is Map && r['id'] is String) await s.sync.applyRow('user', Map<String, dynamic>.from(r));
  }

  /// L10: profile fields (PATCH /me/profile merges with what is there); the answer is the new own record.
  Future<void> updateProfile({required String displayName}) async {
    final r = await s.api.patch('/me/profile', {'displayName': displayName.trim()});
    if (r['id'] is String) await s.sync.applyRow('user', r);
  }

  /// L13: tells the server this device has gone unused (or is used again): presence:idle {idle}.
  void setIdle(bool idle) => s.account.socket?.emit('presence:idle', [
    {'idle': idle},
  ]);

  Future<void> close() async {
    _closed = true;
    for (final t in _readTimers.values) {
      t.cancel();
    }
    _readTimers.clear();
  }
}
