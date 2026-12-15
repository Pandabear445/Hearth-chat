// MESSAGES' reducers (M4 spec §8.5): channel and DM messages, edits, deletes, clears. Moved here unchanged from
// sync.dart by SHELL in phase A (plus the open state, §2.4); package MESSAGES owns this file from then on.
import 'package:drift/drift.dart';

import '../../store/database.dart';
import '../registry.dart';
import '../sync.dart';
import 'lists.dart' show applyDm, applyUser;

void registerMessagesReducers(SyncRegistry r) {
  r.row('channelMessage', applyChannelMessage);
  r.row('dmMessage', applyDmMessage);
  for (final name in ['message:new', 'message:update']) {
    r.event(name, (sync, data) => applyChannelMessage(sync, asMap(data)));
  }
  r.event('message:delete', (sync, data) async {
    final id = asStr(asMap(data)['id']);
    sync.tombstone([?id]);
    await (sync.db.delete(sync.db.messages)..where((t) => t.id.equals(id ?? ''))).go();
  });
  r.event('message:delete-bulk', (sync, data) async {
    final ids = asList(asMap(data)['messages']).map((x) => asStr(asMap(x)['id'])).whereType<String>().toList();
    sync.tombstone(ids);
    await (sync.db.delete(sync.db.messages)..where((t) => t.id.isIn(ids))).go();
  });
  r.event('dm:message', (sync, data) async {
    final d = asMap(data);
    if (d['user'] is Map) await applyUser(sync, asStr(asMap(d['user'])['id']) ?? '', asMap(d['user']));
    await applyDm(sync, asMap(d['dm']));
    await applyDmMessage(sync, asMap(d['message']));
  });
  r.event('dm:update', (sync, data) => applyDmMessage(sync, asMap(data)));
  r.event('dm:delete', (sync, data) async {
    final id = asStr(asMap(data)['id']);
    sync.tombstone([?id]);
    await (sync.db.delete(sync.db.messages)..where((t) => t.id.equals(id ?? ''))).go();
  });
  r.event('dm:cleared', (sync, data) => applyDmCleared(sync, asMap(data)));
}

Future<void> applyDmCleared(Sync sync, Map<String, dynamic> d) async {
  final dmId = asStr(d['dmId']) ?? '';
  final ids = asList(d['ids']).whereType<String>().toList();
  final upTo = asStr(d['upTo']);
  if (ids.isNotEmpty) {
    await (sync.db.delete(sync.db.messages)..where((t) => t.id.isIn(ids))).go();
  } else if (upTo != null) {
    // Ids sort by time (the server's ids are time-ordered strings), so "up to" is a string comparison.
    await (sync.db.delete(
      sync.db.messages,
    )..where((t) => t.conversationId.equals(dmId) & t.id.isSmallerOrEqualValue(upTo))).go();
  }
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

Future<void> applyChannelMessage(Sync sync, Map<String, dynamic> row) async {
  final id = asStr(row['id']);
  if (id == null || !await _newer(sync, id, row)) return;
  final o = await sync.opener?.openChannel(row);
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
          body: Value(o?.text),
          format: Value(o?.format),
          verified: Value(o?.trusted ?? false),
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
        ),
      );
}
