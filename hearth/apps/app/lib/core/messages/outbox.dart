// Sending (M4 spec M5, M6, §5.6): a new message is stored at once as a pending copy (`pending-<nonce>`) and an
// Outbox row, then sealed and posted in order. The payload is built by cindrly-render (build_payload: binding, field
// rules) and sealed by Account (sealChannel / sealDm), never by hand. The server echoes the nonce and the reducer
// swaps the pending copy for the real message. Offline, rows wait and go when the connection is back; a request that
// failed for good leaves the row "Couldn't send. Retry · Delete".
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../app/contracts/nav.dart';
import '../../app/contracts/ports.dart';
import '../../app/contracts/session.dart';
import '../../src/rust/api/render.dart' as r;
import '../api/api_error.dart';
import '../store/database.dart';
import '../sync/registry.dart' show asList, asMap, asStr;
import 'files.dart';
import 'queries.dart';

/// Where a payload is sealed: Account (the Rust core) in the app. A seam so tests can run without keys.
abstract class MessageSealer {
  Future<({String ciphertext, int epoch})> sealChannel(String channelId, String payloadJson);
  Future<({String ciphertext, String format})> sealDm(String dmId, String payloadJson);
}

class AccountSealer implements MessageSealer {
  AccountSealer(this.s);
  final Session s;
  @override
  Future<({String ciphertext, int epoch})> sealChannel(String channelId, String payloadJson) =>
      s.account.sealChannel(channelId, payloadJson);
  @override
  Future<({String ciphertext, String format})> sealDm(String dmId, String payloadJson) =>
      s.account.sealDm(dmId, payloadJson);
}

class Outbox {
  Outbox(this.s, this.queries, this.files, {Random? random}) : _random = random ?? Random.secure();
  final Session s;
  final MessageQueries queries;
  final Files files;
  final Random _random;

  /// Account in the app; tests replace it.
  late MessageSealer sealer = AccountSealer(s);

  /// Upload progress of pending messages (nonce -> 0..1).
  final progress = ValueNotifier<Map<String, double>>(const {});

  bool _again = false;
  Timer? _retry;

  String _nonce() => List.generate(24, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[_random.nextInt(36)]).join();

  static String _kind(ConversationRef c) => c is DmRef ? 'd' : 'c';

  /// Queues a new message and starts sending it. [files] are staged now (images prepared, each file encrypted with
  /// its own key and written encrypted to disk), so the send survives a restart.
  Future<String> send(ConversationRef c, String text, {String? replyTo, List<PickedFile> files = const []}) async {
    final t = text.trim();
    if (t.isEmpty && files.isEmpty) throw const UserFacingError('Write something first.');
    if (t.length > 4000) throw const UserFacingError('Messages can be up to 4,000 characters.');
    final staged = <Map<String, dynamic>>[];
    for (final f in files) {
      staged.add(await this.files.stage(f));
    }
    final nonce = _nonce();
    final now = s.clock.nowMs();
    final entry = {
      'text': t,
      'replyTo': ?replyTo,
      if (c is ChannelRef) 'serverId': c.serverId,
      if (c is GroupRef) 'serverId': c.serverId,
      'files': staged,
    };
    await s.db.transaction(() async {
      await s.db
          .into(s.db.outbox)
          .insert(
            OutboxCompanion.insert(
              nonce: nonce,
              conversationId: c.id,
              kind: _kind(c),
              payload: jsonEncode(entry),
              createdAt: now,
            ),
          );
      await s.db
          .into(s.db.messages)
          .insert(
            MessagesCompanion.insert(
              id: 'pending-$nonce',
              conversationId: c.id,
              kind: _kind(c),
              serverId: Value(switch (c) {
                ChannelRef(:final serverId) || GroupRef(:final serverId) => serverId,
                DmRef() => null,
              }),
              authorId: s.userId,
              ciphertext: '',
              createdAt: now,
              replyTo: Value(replyTo),
              body: Value(t),
              payload: Value(jsonEncode({'t': t, 'f': staged.map(_shownFile).toList()})),
              pending: const Value(true),
              nonce: Value(nonce),
            ),
          );
    });
    unawaited(flush());
    return nonce;
  }

  /// What the pending copy shows of a staged file (no address yet).
  static Map<String, dynamic> _shownFile(Map<String, dynamic> f) => {
    'url': '',
    'name': f['name'],
    'type': f['type'],
    'size': f['size'],
    'w': ?f['w'],
    'h': ?f['h'],
  };

  /// Sends what is queued, oldest first. One run at a time; a call while one runs makes it go round again and
  /// waits for that run.
  Future<void> flush() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _flushLoop().whenComplete(() => _running = null);
  }

  Future<void>? _running;

  Future<void> _flushLoop() async {
    do {
      _again = false;
      final rows =
          await (s.db.select(s.db.outbox)
                ..where((t) => t.state.equals('queued'))
                ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
              .get();
      for (final o in rows) {
        if (!await _sendOne(o)) return;
      }
    } while (_again);
  }

  /// The message being sent now, and those cancelled while it was (Cancel on an upload in progress).
  String? _inFlight;
  final _cancelled = <String>{};

  /// Stops [nonce]'s send between steps once it was cancelled: no further upload, no POST.
  void _checkCancelled(String nonce) {
    if (_cancelled.contains(nonce)) throw const _Cancelled();
  }

  /// One queued message. False when the rest should wait (offline, rate limited).
  Future<bool> _sendOne(OutboxData o) async {
    _inFlight = o.nonce;
    try {
      final r = await _sendOneInner(o);
      return r;
    } on _Cancelled {
      return true;
    } finally {
      _inFlight = null;
      _cancelled.remove(o.nonce);
      // Whatever happened (sent, waiting to go again, failed, cancelled), this attempt's progress is over.
      _progress(o.nonce, null);
    }
  }

  Future<bool> _sendOneInner(OutboxData o) async {
    final e = asMap(jsonDecode(o.payload));
    final pendingId = 'pending-${o.nonce}';
    try {
      await _mark(o.nonce, 'sending');
      // Files first, in order; each one carries on from where it stopped.
      final f = <Map<String, dynamic>>[];
      final uploaded = <String>[];
      final staged = asList(e['files']).map(asMap).toList();
      for (var i = 0; i < staged.length; i++) {
        final x = staged[i];
        _checkCancelled(o.nonce);
        final url = await files.upload(
          x['upload'] as String,
          onProgress: (p) {
            _checkCancelled(o.nonce);
            _progress(o.nonce, (i + p) / staged.length);
          },
        );
        uploaded.add(x['upload'] as String);
        String? th;
        if (x['thumbUpload'] is String) {
          _checkCancelled(o.nonce);
          th = await files.upload(x['thumbUpload'] as String);
          uploaded.add(x['thumbUpload'] as String);
        }
        f.add({
          'url': url,
          'name': x['name'],
          'type': x['type'],
          'size': x['size'],
          'k': x['k'],
          'w': ?x['w'],
          'h': ?x['h'],
          if (th != null) 'th': {'url': th, 'k': x['thumbK']},
          'alt': ?x['alt'],
          'sp': ?x['sp'],
        });
      }
      final replyTo = asStr(e['replyTo']);
      final ttl = await queries.timer(o.conversationId).first;
      final text = asStr(e['text']) ?? '';
      final payload = r.buildPayload(
        input: r.PayloadInput(
          text: text,
          filesJson: f.isEmpty ? null : jsonEncode(f),
          replyTo: replyTo,
          expiresIn: ttl != null && ttl > 0 ? ttl : null,
          nowMs: s.clock.nowMs().toDouble(),
        ),
      );
      final urls = [
        for (final x in f) ...[x['url'] as String, if (x['th'] is Map) (x['th'] as Map)['url'] as String],
      ];
      final body = <String, dynamic>{
        'nonce': o.nonce,
        'replyTo': ?replyTo,
        'ttl': ?ttl,
        if (urls.isNotEmpty) 'files': urls,
      };
      _checkCancelled(o.nonce);
      final Map<String, dynamic> res;
      if (o.kind == 'd') {
        final sealed = await sealer.sealDm(o.conversationId, payload);
        res = await s.api.post('/dms/${o.conversationId}/messages', {...body, 'ciphertext': sealed.ciphertext});
        await s.sync.applyRow('dmMessage', res);
      } else {
        final sealed = await sealer.sealChannel(o.conversationId, payload);
        final serverId = asStr(e['serverId']);
        res = await s.api.post('/channels/${o.conversationId}/messages', {
          ...body,
          'ciphertext': sealed.ciphertext,
          'epoch': sealed.epoch,
          'mentions': await _mentioned(serverId, text),
          'everyone': RegExp(r'(^|\s)@(everyone|channel|here)\b', caseSensitive: false).hasMatch(text),
        });
        await s.sync.applyRow('channelMessage', res);
      }
      // The reducer swapped the copy when the nonce came back; this covers an answer without it.
      await (s.db.delete(s.db.messages)..where((t) => t.id.equals(pendingId))).go();
      await (s.db.delete(s.db.outbox)..where((t) => t.nonce.equals(o.nonce))).go();
      await files.forget(uploaded);
      _progress(o.nonce, null);
      return true;
    } on _Cancelled {
      rethrow;
    } on IOException {
      // A transport that let a dropped connection through as is: the same as offline.
      return _queueAgain(o.nonce, null);
    } on TimeoutException {
      return _queueAgain(o.nonce, null);
    } on ApiError catch (err) {
      if (_cancelled.contains(o.nonce)) return true;
      if (err.status == 0 || err.status == 429 || err.status >= 500 && err.status != 507) {
        // Offline, busy or "too many": it waits and goes again (a reconnect, or the server's Retry-After).
        return _queueAgain(o.nonce, err.retryAfter);
      }
      await _fail(o.nonce, err.message);
      return true;
    } on UserFacingError catch (err) {
      await _fail(o.nonce, err.message);
      return true;
    } catch (err) {
      if (_cancelled.contains(o.nonce)) return true;
      await _fail(o.nonce, 'Couldn’t send this message.');
      return true;
    }
  }

  Future<bool> _queueAgain(String nonce, int? retryAfter) async {
    await _mark(nonce, 'queued');
    _retry?.cancel();
    _retry = Timer(Duration(seconds: retryAfter ?? 15), () => unawaited(flush()));
    return false;
  }

  void _progress(String nonce, double? p) {
    if (p == null && !progress.value.containsKey(nonce)) return;
    final m = Map<String, double>.of(progress.value);
    if (p == null) {
      m.remove(nonce);
    } else {
      m[nonce] = p;
    }
    progress.value = m;
  }

  Future<void> _mark(String nonce, String state) =>
      (s.db.update(s.db.outbox)..where((t) => t.nonce.equals(nonce))).write(OutboxCompanion(state: Value(state)));

  Future<void> _fail(String nonce, String error) async {
    _progress(nonce, null);
    await (s.db.update(s.db.outbox)..where((t) => t.nonce.equals(nonce))).write(
      OutboxCompanion(state: const Value('failed'), error: Value(error), attempts: const Value.absent()),
    );
    await (s.db.update(
      s.db.messages,
    )..where((t) => t.id.equals('pending-$nonce'))).write(const MessagesCompanion(state: Value('sendFailed')));
  }

  /// The reason a pending message failed, if it did.
  Stream<String?> errorOf(String nonce) => (s.db.select(
    s.db.outbox,
  )..where((t) => t.nonce.equals(nonce))).watchSingleOrNull().map((o) => o?.state == 'failed' ? o?.error : null);

  /// "Retry" on a failed message.
  Future<void> retry(String nonce) async {
    await _mark(nonce, 'queued');
    await (s.db.update(
      s.db.messages,
    )..where((t) => t.id.equals('pending-$nonce'))).write(const MessagesCompanion(state: Value('ok')));
    unawaited(flush());
  }

  /// "Delete" on a message that was never sent, or "Cancel" on one whose files are uploading: a send in flight stops
  /// before its next upload step and never posts.
  Future<void> discard(String nonce) async {
    if (_inFlight == nonce) _cancelled.add(nonce);
    final o = await (s.db.select(s.db.outbox)..where((t) => t.nonce.equals(nonce))).getSingleOrNull();
    if (o != null) {
      final staged = asList(asMap(jsonDecode(o.payload))['files']).map(asMap);
      await files.forget([
        for (final x in staged) ...[?asStr(x['upload']), ?asStr(x['thumbUpload'])],
      ]);
    }
    await (s.db.delete(s.db.outbox)..where((t) => t.nonce.equals(nonce))).go();
    await (s.db.delete(s.db.messages)..where((t) => t.id.equals('pending-$nonce'))).go();
  }

  /// app.js mentionedIds: the members whose username the text @mentions (roles are not in M4).
  Future<List<String>> _mentioned(String? serverId, String text) async {
    if (serverId == null) return const [];
    final names = {for (final m in RegExp(r'(?:^|\s)@([\w.]{2,24})').allMatches(text)) m.group(1)!.toLowerCase()};
    if (names.isEmpty) return const [];
    final q = s.db.select(s.db.users).join([innerJoin(s.db.members, s.db.members.userId.equalsExp(s.db.users.id))])
      ..where(s.db.members.serverId.equals(serverId));
    return [
      for (final row in await q.get())
        if (row.readTable(s.db.users).id != s.userId &&
            names.contains(row.readTable(s.db.users).username.toLowerCase()))
          row.readTable(s.db.users).id,
    ];
  }

  // ------------------------------------------------------------------------------- edit, delete, react (direct)

  /// Edits an own message: the same binding (`u r th ts`, `v + 1`: binding.js bindEdit), its files, poll, timer and
  /// still-linked previews kept, sealed again with the current key.
  Future<void> edit(ConversationRef c, String messageId, String text) async {
    final t = text.trim();
    if (t.isEmpty) throw const UserFacingError('A message can’t be empty. Delete it instead.');
    if (t.length > 4000) throw const UserFacingError('Messages can be up to 4,000 characters.');
    final m = await queries.get(messageId);
    if (m == null || m.authorId != s.userId) throw const UserFacingError('Message not found.');
    final payload = r.buildPayload(
      input: r.PayloadInput(text: t, editOfJson: m.payloadJson ?? '{}', nowMs: s.clock.nowMs().toDouble()),
    );
    if (c is DmRef) {
      final sealed = await sealer.sealDm(c.dmId, payload);
      final res = await s.api.patch('/dm-messages/$messageId', {'ciphertext': sealed.ciphertext});
      await s.sync.applyRow('dmMessage', res);
    } else {
      final sealed = await sealer.sealChannel(c.id, payload);
      final res = await s.api.patch('/messages/$messageId', {'ciphertext': sealed.ciphertext, 'epoch': sealed.epoch});
      await s.sync.applyRow('channelMessage', res);
    }
  }

  /// Deletes a message (own, or with Manage Messages; the server decides).
  Future<void> delete(ConversationRef c, String messageId) async {
    if (messageId.startsWith('pending-')) return discard(messageId.substring(8));
    await s.api.delete(c is DmRef ? '/dm-messages/$messageId' : '/messages/$messageId');
    s.sync.tombstone([messageId]);
    await (s.db.delete(s.db.messages)..where((t) => t.id.equals(messageId))).go();
  }

  /// Adds or takes away the own reaction (the server toggles).
  Future<void> react(String messageId, String emoji) async {
    final res = await s.api.post('/messages/$messageId/reactions', {'emoji': emoji});
    await (s.db.update(s.db.messages)..where((t) => t.id.equals(messageId))).write(
      MessagesCompanion(reactions: Value(jsonEncode(_reactions(res['reactions'])))),
    );
  }

  static List<Map<String, Object>> _reactions(Object? list) => [
    for (final e in asList(list))
      if (asStr(asMap(e)['emoji']) case final emoji?)
        {'emoji': emoji, 'userIds': asList(asMap(e)['userIds']).whereType<String>().toList()},
  ];

  /// Rows left "sending" by a run that was cut off (the app closed) go back in the queue at start.
  Future<void> resume() async {
    await (s.db.update(
      s.db.outbox,
    )..where((t) => t.state.equals('sending'))).write(const OutboxCompanion(state: Value('queued')));
    unawaited(flush());
  }

  void dispose() {
    _retry?.cancel();
    progress.dispose();
  }
}

/// Thrown inside a send that was cancelled, to stop it between steps.
class _Cancelled implements Exception {
  const _Cancelled();
}
