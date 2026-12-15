// The message list's database queries (M4 spec §5.4). The list reads only these; history pages, events and the
// outbox write the rows.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../store/database.dart';
import '../sync/reducers/messages.dart' show timerKey, timerLogKey;
import '../sync/registry.dart' show asInt, asMap, asStr;
import 'models.dart';

/// Where the list window sits: at the newest messages ([anchor] null) or around one message (a jump).
class MessageWindow {
  const MessageWindow({this.anchor, this.older = 60, this.newer = 60});
  final String? anchor;
  final int older, newer;
}

/// A timer change drawn between messages ("Alex set messages to disappear after 1 day").
class TimerChange {
  const TimerChange({required this.id, required this.by, required this.secs, required this.at});
  final String id;
  final String? by;
  final int secs;
  final int at;
}

class MessageQueries {
  MessageQueries(this.db);
  final CindrlyDatabase db;

  /// The window's rows, oldest first. Thread replies stay in their thread (as the web's main list), except the one a
  /// jump points at. Rows past their deadline are left out ([nowMs]: server clock).
  Stream<List<MessageView>> window(String conversationId, MessageWindow w, int Function() nowMs) {
    final anchor = w.anchor;
    if (anchor == null) {
      final q = db.select(db.messages)
        ..where((t) => t.conversationId.equals(conversationId) & t.threadId.isNull())
        ..orderBy([(t) => OrderingTerm.desc(t.createdAt), (t) => OrderingTerm.desc(t.id)])
        ..limit(w.older);
      return q.watch().map((rows) => _live(rows.reversed, nowMs()));
    }
    // Around one message: the whole stored conversation, cut to the window around it (a jump is rare and the
    // stored history is what was paged in).
    final q = db.select(db.messages)
      ..where((t) => t.conversationId.equals(conversationId) & (t.threadId.isNull() | t.id.equals(anchor)))
      ..orderBy([(t) => OrderingTerm.asc(t.createdAt), (t) => OrderingTerm.asc(t.id)]);
    return q.watch().map((rows) {
      final i = rows.indexWhere((m) => m.id == anchor);
      if (i < 0) return _live(rows.length > w.older ? rows.sublist(rows.length - w.older) : rows, nowMs());
      final from = i - w.older < 0 ? 0 : i - w.older;
      final to = i + w.newer + 1 > rows.length ? rows.length : i + w.newer + 1;
      return _live(rows.sublist(from, to), nowMs());
    });
  }

  static List<MessageView> _live(Iterable<Message> rows, int now) => [
    for (final m in rows)
      if (m.expiresAt == null || m.expiresAt! > now) MessageView(m),
  ];

  Stream<MessageView?> one(String id) => (db.select(
    db.messages,
  )..where((t) => t.id.equals(id))).watchSingleOrNull().map((m) => m == null ? null : MessageView(m));

  Future<MessageView?> get(String id) async {
    final m = await (db.select(db.messages)..where((t) => t.id.equals(id))).getSingleOrNull();
    return m == null ? null : MessageView(m);
  }

  /// The oldest and newest stored server ids in a conversation (pending copies left out).
  Future<(String?, String?)> bounds(String conversationId) async {
    final q = db.selectOnly(db.messages)
      ..addColumns([db.messages.id.min(), db.messages.id.max()])
      ..where(
        db.messages.conversationId.equals(conversationId) &
            db.messages.pending.equals(false) &
            db.messages.threadId.isNull(),
      );
    final r = await q.getSingle();
    return (r.read(db.messages.id.min()), r.read(db.messages.id.max()));
  }

  /// The newest own message that can be edited (desktop: Up in an empty composer).
  Future<MessageView?> lastOwn(String conversationId, String me) async {
    final m =
        await (db.select(db.messages)
              ..where(
                (t) =>
                    t.conversationId.equals(conversationId) &
                    t.authorId.equals(me) &
                    t.pending.equals(false) &
                    t.state.equals('ok') &
                    t.threadId.isNull(),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    return m == null ? null : MessageView(m);
  }

  /// The conversation's disappearing timer (seconds) as the server last said, or null when not known here.
  Stream<int?> timer(String conversationId) =>
      (db.select(db.meta)..where((t) => t.key.equals(timerKey(conversationId)))).watchSingleOrNull().map(
        (m) => m == null ? null : int.tryParse(m.value),
      );

  Stream<List<TimerChange>> timerChanges(String conversationId) =>
      (db.select(db.meta)..where((t) => t.key.equals(timerLogKey(conversationId)))).watchSingleOrNull().map((m) {
        if (m == null) return const <TimerChange>[];
        try {
          return [
            for (final e in jsonDecode(m.value) as List)
              TimerChange(
                id: asStr(asMap(e)['id']) ?? '',
                by: asStr(asMap(e)['by']),
                secs: asInt(asMap(e)['secs']) ?? 0,
                at: asInt(asMap(e)['at']) ?? 0,
              ),
          ];
        } catch (_) {
          return const <TimerChange>[];
        }
      });

  Stream<String?> draft(String conversationId) => (db.select(
    db.drafts,
  )..where((t) => t.conversationId.equals(conversationId))).watchSingleOrNull().map((d) => d?.draft);

  Future<Draft?> getDraft(String conversationId) =>
      (db.select(db.drafts)..where((t) => t.conversationId.equals(conversationId))).getSingleOrNull();

  Future<void> saveDraft(String conversationId, String text, {String? replyTo}) async {
    if (text.isEmpty && replyTo == null) {
      await (db.delete(db.drafts)..where((t) => t.conversationId.equals(conversationId))).go();
      return;
    }
    await db
        .into(db.drafts)
        .insertOnConflictUpdate(
          DraftsCompanion.insert(conversationId: conversationId, draft: text, replyTo: Value(replyTo)),
        );
  }
}
