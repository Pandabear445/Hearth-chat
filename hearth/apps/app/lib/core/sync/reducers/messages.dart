// MESSAGES' reducers (M4 spec §8.5): channel and DM messages, edits, deletes, clears, reactions and the disappearing
// timer. The only writer of the Messages table's server-owned rows; the outbox (lib/core/messages/outbox.dart)
// writes the pending copies (`pending-<nonce>`) and these reducers swap them for the real one when its nonce comes
// back.
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';

import '../../../src/rust/api/render.dart' as r;
import '../../store/database.dart';
import '../registry.dart';
import '../sync.dart';
import 'lists.dart' show applyDm, applyUser;

/// The disappearing timers the session's server offers (seconds; /config `disappearing.choices`), set by the
/// messages service when the configuration changes. Empty means the web's defaults (1 h, 1 d, 1 w, 4 w).
final offeredTimers = Expando<List<int>>('offeredTimers');

void registerMessagesReducers(SyncRegistry r) {
  r.row('channelMessage', applyChannelMessage);
  r.row('dmMessage', applyDmMessage);
  r.row('timerEvent', applyTimerEvent);
  for (final name in ['message:new', 'message:update']) {
    r.event(name, (sync, data) => applyChannelMessage(sync, asMap(data)));
  }
  r.event('message:delete', (sync, data) => _drop(sync, [?asStr(asMap(data)['id'])]));
  r.event('message:delete-bulk', (sync, data) async {
    final ids = asList(asMap(data)['messages']).map((x) => asStr(asMap(x)['id'])).whereType<String>().toList();
    await _drop(sync, ids);
  });
  r.event('dm:message', (sync, data) async {
    final d = asMap(data);
    if (d['user'] is Map) await applyUser(sync, asStr(asMap(d['user'])['id']) ?? '', asMap(d['user']));
    final dm = asMap(d['dm']);
    await applyDm(sync, dm);
    final secs = asInt(dm['disappear']);
    if (asStr(dm['id']) != null && secs != null) await sync.db.setMeta(timerKey(asStr(dm['id'])!), '$secs');
    await applyDmMessage(sync, asMap(d['message']));
  });
  r.event('dm:update', (sync, data) => applyDmMessage(sync, asMap(data)));
  r.event('dm:delete', (sync, data) => _drop(sync, [?asStr(asMap(data)['id'])]));
  r.event('dm:cleared', (sync, data) => applyDmCleared(sync, asMap(data)));
  r.event('reaction:update', (sync, data) => applyReactions(sync, asMap(data)));
  r.event('disappear:update', (sync, data) async {
    final d = asMap(data);
    final conv = asStr(d['channelId']) ?? asStr(d['dmId']);
    final secs = asInt(d['seconds']);
    if (conv == null || secs == null) return;
    await sync.db.setMeta(timerKey(conv), '$secs');
    await applyTimerEvent(sync, {
      'conversationId': conv,
      'id': d['id'],
      'by': d['by'],
      'secs': secs,
      'prev': d['prev'],
      'at': d['at'],
    });
  });
}

/// Meta key of a conversation's disappearing timer (seconds, 0 = off), as the server last said.
String timerKey(String conversationId) => 'disappear.$conversationId';

/// Meta key of the timer changes seen in a conversation (a JSON list, newest last, at most [_maxTimerEvents]).
String timerLogKey(String conversationId) => 'disappear.log.$conversationId';
const _maxTimerEvents = 50;

Future<void> _drop(Sync sync, List<String> ids) async {
  if (ids.isEmpty) return;
  sync.tombstone(ids);
  await (sync.db.delete(sync.db.messages)..where((t) => t.id.isIn(ids))).go();
}

Future<void> applyDmCleared(Sync sync, Map<String, dynamic> d) async {
  final dmId = asStr(d['dmId']) ?? '';
  final ids = asList(d['ids']).whereType<String>().toList();
  final upTo = asStr(d['upTo']);
  if (ids.isNotEmpty) {
    await (sync.db.delete(sync.db.messages)..where((t) => t.id.isIn(ids))).go();
  } else if (upTo != null) {
    // Ids sort by time (the server's ids are time-ordered strings), so "up to" is a string comparison. Pending
    // copies (`pending-…`) sort after every server id and stay.
    await (sync.db.delete(sync.db.messages)..where(
          (t) => t.conversationId.equals(dmId) & t.id.isSmallerOrEqualValue(upTo) & t.pending.equals(false),
        ))
        .go();
  }
}

/// reaction:update `{messageId, channelId | dmId, reactions: [{emoji, userIds}]}` (also the POST's answer).
Future<void> applyReactions(Sync sync, Map<String, dynamic> d) async {
  final id = asStr(d['messageId']);
  if (id == null) return;
  await (sync.db.update(sync.db.messages)..where((t) => t.id.equals(id))).write(
    MessagesCompanion(reactions: Value(jsonEncode(cleanReactions(d['reactions'])))),
  );
}

/// The reaction list as the server sends it, kept to well-formed entries.
List<Map<String, Object>> cleanReactions(Object? list) => [
  for (final e in asList(list))
    if (asStr(asMap(e)['emoji']) case final emoji? when emoji.isNotEmpty)
      {'emoji': emoji, 'userIds': asList(asMap(e)['userIds']).whereType<String>().toList()},
];

/// One timer change (`{conversationId, id, by, secs, prev, at}`), from disappear:update or a history page's
/// timerEvents.
Future<void> applyTimerEvent(Sync sync, Map<String, dynamic> e) async {
  final conv = asStr(e['conversationId']);
  final id = asStr(e['id']);
  final at = asInt(e['at']);
  if (conv == null || id == null || at == null) return;
  final key = timerLogKey(conv);
  final have = await sync.db.getMeta(key);
  final list = [
    for (final x in (have == null ? const [] : jsonDecode(have) as List)) asMap(x),
  ]..removeWhere((x) => x['id'] == id);
  list
    ..add({'id': id, 'by': asStr(e['by']), 'secs': asInt(e['secs']) ?? 0, 'prev': asInt(e['prev']) ?? 0, 'at': at})
    ..sort((a, b) => (asInt(a['at']) ?? 0).compareTo(asInt(b['at']) ?? 0));
  final kept = list.length > _maxTimerEvents ? list.sublist(list.length - _maxTimerEvents) : list;
  await sync.db.setMeta(key, jsonEncode(kept));
}

/// Whether a message (new, edited or from history) may be stored: not one deleted this session, and never an older
/// version over a newer one (two quick edits, or a message:new arriving after its edit).
Future<bool> _newer(Sync sync, String id, Map<String, dynamic> row) async {
  if (sync.isDeleted(id)) return false;
  final have = await (sync.db.select(sync.db.messages)..where((t) => t.id.equals(id))).getSingleOrNull();
  if (have == null) return true;
  final was = have.editedAt;
  if (was == null) return true;
  final now = asInt(row['editedAt']);
  return now != null && now >= was;
}

/// What a reader keeps of an opened message: the cleaned payload, its deadline, the scheduled flag and whether its
/// binding failed (cindrly-render clean_payload; spec §2.4, M3, M11).
class _Kept {
  const _Kept({this.payload, this.expiresAt, this.sch = false, this.state = 'ok', this.bindingMismatch = false});
  final String? payload;
  final int? expiresAt;
  final bool sch;
  final String state;
  final bool bindingMismatch;
}

_Kept _keep(Sync sync, Opened? o, Map<String, dynamic> row, String id) {
  final serverExpires = asInt(row['expiresAt']);
  if (o == null) return _Kept(expiresAt: serverExpires);
  if (o.state == OpenState.unknownFormat) return _Kept(expiresAt: serverExpires, state: 'unknownFormat');
  if (o.state == OpenState.failed) return _Kept(expiresAt: serverExpires, state: 'failed');
  final json = o.payloadJson;
  if (json == null) return _Kept(expiresAt: serverExpires);
  final createdAt = asInt(row['createdAt']) ?? 0;
  try {
    final c = r.cleanPayload(
      payloadJson: json,
      ctx: r.PayloadCtx(
        messageId: id,
        createdAtMs: createdAt.toDouble(),
        replyTo: asStr(row['replyTo']),
        threadId: asStr(row['threadId']),
        offeredTimers: Uint32List.fromList(offeredTimers[sync] ?? const []),
        trusted: o.trusted,
      ),
    );
    if (c.newerVersion) return _Kept(expiresAt: serverExpires, state: 'unknownFormat');
    final p = asMap(jsonDecode(c.json));
    final x = asInt(p['x']);
    // disappear.js deadline: the earlier of the server's and the payload's own (only offered timers count).
    final own = x == null ? null : createdAt + x * 1000;
    final expires = serverExpires == null || serverExpires <= 0
        ? own
        : own == null
        ? serverExpires
        : (own < serverExpires ? own : serverExpires);
    return _Kept(
      payload: c.json,
      expiresAt: expires,
      sch: asMap(p['b'])['sch'] == 1,
      bindingMismatch: c.bindingMismatch,
    );
  } catch (_) {
    // A payload cindrly-render refuses is one this device could not read.
    return _Kept(expiresAt: serverExpires, state: 'failed');
  }
}

/// The pending copy a message with this nonce replaces, and its outbox entry (the server echoes the sender's nonce).
Future<void> _settle(Sync sync, Map<String, dynamic> row) async {
  final nonce = asStr(row['nonce']);
  if (nonce == null) return;
  await (sync.db.delete(sync.db.messages)..where((t) => t.id.equals('pending-$nonce'))).go();
  await (sync.db.delete(sync.db.outbox)..where((t) => t.nonce.equals(nonce))).go();
}

Future<void> applyChannelMessage(Sync sync, Map<String, dynamic> row) async {
  final id = asStr(row['id']);
  if (id == null || !await _newer(sync, id, row)) return;
  // A legacy (server-readable) or bot message has no ciphertext: it shows with its "not end-to-end encrypted" tag.
  final legacy = row['legacy'] == true || row['ciphertext'] == null;
  final o = legacy ? null : await sync.opener?.openChannel(row);
  final k = legacy
      ? _Kept(
          payload: jsonEncode({'t': asStr(row['content']) ?? '', 'legacy': 1}),
          expiresAt: asInt(row['expiresAt']),
        )
      : _keep(sync, o, row, id);
  await _settle(sync, row);
  await sync.db
      .into(sync.db.messages)
      .insertOnConflictUpdate(
        MessagesCompanion.insert(
          id: id,
          conversationId: asStr(row['channelId']) ?? '',
          kind: 'c',
          serverId: Value(asStr(row['serverId'])),
          authorId: asStr(row['authorId']) ?? '',
          ciphertext: asStr(row['ciphertext']) ?? '',
          epoch: Value(asInt(row['epoch'])),
          createdAt: asInt(row['createdAt']) ?? 0,
          editedAt: Value(asInt(row['editedAt'])),
          replyTo: Value(asStr(row['replyTo'])),
          threadId: Value(asStr(row['threadId'])),
          body: Value(legacy ? asStr(row['content']) : o?.text),
          format: Value(legacy ? 'legacy' : o?.format),
          verified: Value(o?.trusted ?? false),
          payload: Value(k.payload),
          reactions: Value(jsonEncode(cleanReactions(row['reactions']))),
          expiresAt: Value(k.expiresAt),
          pending: const Value(false),
          nonce: Value(asStr(row['nonce'])),
          state: Value(k.state),
          bindingFlag: Value(k.bindingMismatch ? 'mismatch' : null),
          sch: Value(k.sch || row['scheduled'] == true),
        ),
      );
}

Future<void> applyDmMessage(Sync sync, Map<String, dynamic> row) async {
  final id = asStr(row['id']);
  if (id == null || !await _newer(sync, id, row)) return;
  final o = await sync.opener?.openDm(row);
  if (o != null && o.format == 'd3') {
    await (sync.db.update(
      sync.db.dms,
    )..where((t) => t.id.equals(asStr(row['dmId']) ?? ''))).write(const DmsCompanion(seenPq: Value(true)));
  }
  final k = _keep(sync, o, row, id);
  await _settle(sync, row);
  await sync.db
      .into(sync.db.messages)
      .insertOnConflictUpdate(
        MessagesCompanion.insert(
          id: id,
          conversationId: asStr(row['dmId']) ?? '',
          kind: 'd',
          authorId: asStr(row['authorId']) ?? '',
          ciphertext: asStr(row['ciphertext']) ?? '',
          createdAt: asInt(row['createdAt']) ?? 0,
          editedAt: Value(asInt(row['editedAt'])),
          replyTo: Value(asStr(row['replyTo'])),
          body: Value(o?.text),
          format: Value(o?.format),
          verified: Value(o?.trusted ?? false),
          payload: Value(k.payload),
          reactions: Value(jsonEncode(cleanReactions(row['reactions']))),
          expiresAt: Value(k.expiresAt),
          pending: const Value(false),
          nonce: Value(asStr(row['nonce'])),
          state: Value(k.state),
          bindingFlag: Value(k.bindingMismatch ? 'mismatch' : null),
          sch: Value(k.sch || row['scheduled'] == true),
        ),
      );
}
