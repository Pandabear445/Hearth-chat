// MESSAGES' per-session service (M4 spec §5.2): history paging, the outbox, typing, attachments and the
// disappearing-message sweep, built once per session in registerMessages and reached with
// `session.service<MessagesService>()`.
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';

import '../../app/contracts/session.dart';
import '../sync/reducers/messages.dart' show offeredTimers;
import 'files.dart';
import 'history.dart';
import 'models.dart';
import 'outbox.dart';
import 'queries.dart';
import 'render.dart';
import 'typing.dart';

class MessagesService {
  MessagesService(this.s, {required BlobTransport blobs, required Future<Directory> Function() dir})
    : queries = MessageQueries(s.db),
      render = RenderCache() {
    history = MessageHistory(s, queries);
    files = Files(s, blobs, dir);
    outbox = Outbox(s, queries, files);
    typing = Typing(s);
  }

  final Session s;
  final MessageQueries queries;
  final RenderCache render;
  late final MessageHistory history;
  late final Files files;
  late final Outbox outbox;
  late final Typing typing;

  Timer? _sweep;
  StreamSubscription<int?>? _next;
  ConnectionStatus? _was;

  void start() {
    s.config.addListener(_config);
    _config();
    s.connection.addListener(_connection);
    unawaited(outbox.resume());
    // Disappearing messages (M11): at each deadline (server clock) the rows past it go.
    final q = s.db.selectOnly(s.db.messages)
      ..addColumns([s.db.messages.expiresAt.min()])
      ..where(s.db.messages.expiresAt.isNotNull());
    _next = q.map((r) => r.read(s.db.messages.expiresAt.min())).watchSingle().listen(_arm);
  }

  void _config() => offeredTimers[s.sync] = s.config.value.disappearingChoices;

  void _connection() {
    final now = s.connection.value;
    if (now == ConnectionStatus.online && _was != ConnectionStatus.online) unawaited(outbox.flush());
    _was = now;
  }

  void _arm(int? at) {
    _sweep?.cancel();
    if (at == null) return;
    final wait = at - s.clock.nowMs();
    _sweep = Timer(Duration(milliseconds: wait < 0 ? 0 : wait + 50), () => unawaited(sweep()));
  }

  /// Drops the messages whose deadline passed (the server deletes them too; this one hides them on time).
  Future<void> sweep() async {
    final now = s.clock.nowMs();
    final rows = await (s.db.select(s.db.messages)..where((t) => t.expiresAt.isSmallerOrEqualValue(now))).get();
    if (rows.isEmpty) return;
    final gone = [for (final r in rows) r.id];
    s.sync.tombstone(gone);
    await (s.db.delete(s.db.messages)..where((t) => t.id.isIn(gone))).go();
    // What was opened of them goes too: decrypted attachments, their cached ciphertext and the rendered text.
    final views = rows.map(MessageView.new).toList();
    await files.drop([
      for (final v in views)
        for (final f in v.files) ...[f.url, ?f.thumbUrl],
    ]);
    render.forget([for (final v in views) v.text]);
  }

  /// True once the session closed (its database with it).
  bool get closed => _closed;
  bool _closed = false;

  Future<void> dispose() async {
    _closed = true;
    s.config.removeListener(_config);
    s.connection.removeListener(_connection);
    _sweep?.cancel();
    await _next?.cancel();
    outbox.dispose();
    history.dispose();
    await typing.dispose();
  }
}
