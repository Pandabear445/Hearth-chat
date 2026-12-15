// TRUST's moderation side (M4 spec §2.5 S6, S7, A11/S9, A13): blocking, reports, the terms gate and deleting the
// account, as app.js and settings.js do them. The server decides; this only asks it and keeps what it answered.
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/foundation.dart';

import '../../app/contracts/contracts.dart';
import '../api/api_client.dart';
import '../api/api_error.dart';
import '../store/database.dart';
import '../sync/registry.dart';

/// The report dialog (S6): opened as an overlay so anyone can start it through [ModerationActions.report].
class ReportLocation extends OverlayLocation {
  const ReportLocation({this.messageId, required this.userId, this.serverId});
  final String? messageId;
  final String userId;

  /// The server the person was reported from (a member list), for "Also show it to the moderators".
  final String? serverId;
  @override
  bool operator ==(Object other) =>
      other is ReportLocation && other.messageId == messageId && other.userId == userId && other.serverId == serverId;
  @override
  int get hashCode => Object.hash('report', messageId, userId, serverId);
}

/// app.js CATEGORY_LABEL, in its order.
const reportCategories = <String, String>{
  'spam': 'Spam',
  'harassment': 'Harassment or bullying',
  'hate': 'Hate speech',
  'threats': 'Threats or violence',
  'sexual': 'Sexual content',
  'child_safety': 'Child safety',
  'self_harm': 'Self-harm',
  'illegal': 'Illegal content',
  'impersonation': 'Impersonation',
  'scam': 'Scam or fraud',
  'other': 'Something else',
};

/// One message shared with the admins (the reported one last).
class Evidence {
  const Evidence({
    required this.id,
    required this.authorId,
    required this.text,
    required this.createdAt,
    this.files = const [],
    this.reported = false,
  });
  final String id;
  final String authorId;
  final String text;
  final List<String> files;
  final int createdAt;
  final bool reported;
  Map<String, Object?> toJson() => {'id': id, 'text': text, 'files': files};
}

/// What a report is about, worked out before the dialog draws.
class ReportSubject {
  const ReportSubject({
    required this.userId,
    required this.name,
    required this.instance,
    this.messageId,
    this.shareServerId,
    this.shareServerName,
  });
  final String userId;
  final String name;
  final String instance;
  final String? messageId;

  /// A server (not a group) whose moderators may see it too.
  final String? shareServerId;
  final String? shareServerName;
}

class ModerationService implements ModerationActions {
  ModerationService({required this.api, required this.db, this.openOverlay, this.afterDeleted});

  final ApiClient api;
  final CindrlyDatabase db;
  final void Function(OverlayLocation l)? openOverlay;

  /// After DELETE /me: makes the session notice it is gone (the next request answers account_deleted, which signs
  /// the device out and wipes it, as A12 describes).
  final Future<void> Function()? afterDeleted;

  /// The people this account blocked (/bootstrap `blocked`, kept up to date by block/unblock).
  final blocked = ValueNotifier<Set<String>>(const {});

  /// The accepted terms version (/bootstrap `tosAccepted`).
  final tosAccepted = ValueNotifier<int>(0);

  static const _blockedMeta = 'trust.blocked';
  static const _tosMeta = 'trust.tosAccepted';

  /// Reads what the last /bootstrap left (offline start).
  Future<void> load() async {
    try {
      final b = jsonDecode(await db.getMeta(_blockedMeta) ?? '[]');
      blocked.value = {...asList(b).whereType<String>()};
    } catch (_) {}
    tosAccepted.value = int.tryParse(await db.getMeta(_tosMeta) ?? '') ?? tosAccepted.value;
  }

  /// A /bootstrap (Sync.bootstrapHooks).
  Future<void> takeBootstrap(Map<String, dynamic> boot) async {
    if (boot['blocked'] is List) await _setBlocked({...asList(boot['blocked']).whereType<String>()});
    final t = boot['tosAccepted'];
    if (t is num) {
      tosAccepted.value = t.toInt();
      await db.setMeta(_tosMeta, '${t.toInt()}');
    }
  }

  Future<void> _setBlocked(Set<String> s) async {
    blocked.value = s;
    await db.setMeta(_blockedMeta, jsonEncode(s.toList()));
  }

  // ------------------------------------------------------------------------------------------------ S7

  @override
  Future<void> block(String userId) async {
    await _ask(() => api.post('/blocks/${Uri.encodeComponent(userId)}'));
    await _setBlocked({...blocked.value, userId});
  }

  @override
  Future<void> unblock(String userId) async {
    await _ask(() => api.request('DELETE', '/blocks/${Uri.encodeComponent(userId)}'));
    await _setBlocked({...blocked.value}..remove(userId));
  }

  @override
  Stream<bool> isBlocked(String userId) {
    late StreamController<bool> c;
    void push() => c.add(blocked.value.contains(userId));
    c = StreamController<bool>(
      // A widget may still subscribe while the session closes (sign-out rebuilds): it gets no updates then.
      onListen: () {
        if (_disposed) return;
        push();
        blocked.addListener(push);
      },
      onCancel: () {
        if (!_disposed) blocked.removeListener(push);
      },
    );
    return c.stream.distinct();
  }

  bool _disposed = false;

  bool blockedNow(String userId) => blocked.value.contains(userId);

  // ------------------------------------------------------------------------------------------------ S6

  @override
  Future<void> report({String? messageId, String? userId}) async {
    var uid = userId;
    if (uid == null && messageId != null) {
      uid = (await (db.select(db.messages)..where((t) => t.id.equals(messageId))).getSingleOrNull())?.authorId;
    }
    if (uid == null) throw const UserFacingError('That message isn’t here any more.');
    final open = openOverlay;
    if (open == null) throw const UserFacingError('This isn’t available in this version yet.');
    open(ReportLocation(messageId: messageId, userId: uid));
  }

  /// Who and where a report is about (S6's header and the "moderators of" choice).
  Future<ReportSubject> subject(ReportLocation l, {required String instance}) async {
    final u = await (db.select(db.users)..where((t) => t.id.equals(l.userId))).getSingleOrNull();
    final name = u == null
        ? 'Someone'
        : (u.displayName?.isNotEmpty ?? false)
        ? u.displayName!
        : u.username;
    String? sid = l.serverId;
    if (l.messageId != null) {
      final m = await (db.select(db.messages)..where((t) => t.id.equals(l.messageId!))).getSingleOrNull();
      sid = m?.serverId;
    }
    Server? s;
    if (sid != null) s = await (db.select(db.servers)..where((t) => t.id.equals(sid!))).getSingleOrNull();
    final shareable = s != null && s.kind != 'group';
    return ReportSubject(
      userId: l.userId,
      name: name,
      instance: instance,
      messageId: l.messageId,
      shareServerId: shareable ? s.id : null,
      shareServerName: shareable ? s.name : null,
    );
  }

  /// The reported message and, with [context], up to 4 readable ones before it in the same conversation.
  Future<List<Evidence>> evidence(String messageId, {bool context = true}) async {
    final m = await (db.select(db.messages)..where((t) => t.id.equals(messageId))).getSingleOrNull();
    if (m == null) return const [];
    final before = !context
        ? const <Message>[]
        : await (db.select(db.messages)
                ..where(
                  (t) =>
                      t.conversationId.equals(m.conversationId) &
                      t.createdAt.isSmallerThanValue(m.createdAt) &
                      t.body.isNotNull() &
                      t.state.equals('ok'),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
                ..limit(4))
              .get();
    Evidence of(Message x, bool reported) =>
        Evidence(id: x.id, authorId: x.authorId, text: x.body ?? '', createdAt: x.createdAt, reported: reported);
    return [for (final x in before.reversed) of(x, false), of(m, true)];
  }

  /// "Send report" (POST /reports).
  Future<void> sendReport({
    required ReportSubject subject,
    required String category,
    required String details,
    required List<Evidence> evidence,
    required bool toServer,
  }) async {
    if (!reportCategories.containsKey(category)) throw const UserFacingError('Pick what’s wrong.');
    final d = details.length > 2000 ? details.substring(0, 2000) : details;
    await _ask(
      () => api.post('/reports', {
        'category': category,
        'details': d,
        'targetId': subject.userId,
        'context': subject.messageId != null
            ? {'kind': 'message', 'messageId': subject.messageId}
            : {'kind': 'user', 'serverId': ?subject.shareServerId},
        'evidence': [for (final e in evidence) e.toJson()],
        'toServer': subject.shareServerId != null && toServer && category != 'child_safety',
      }),
    );
  }

  // ------------------------------------------------------------------------------------------------ A11, S9

  /// GET /terms: the text and its version.
  Future<({String text, int version})> terms() async {
    final r = await _ask(() => api.get('/terms'));
    return (text: r['text'] as String? ?? '', version: (r['version'] as num?)?.toInt() ?? 0);
  }

  /// "I agree" (POST /terms/accept) for [version].
  Future<void> acceptTerms(int version) async {
    await _ask(() => api.post('/terms/accept'));
    tosAccepted.value = version;
    await db.setMeta(_tosMeta, '$version');
  }

  // ------------------------------------------------------------------------------------------------ A13

  /// DELETE /me with the step-up proof and the typed username (settings.js deleteAccount).
  Future<void> deleteAccount(StepUpProof proof, {required String confirm}) async {
    await _ask(() => api.request('DELETE', '/me', {...proof.body(), 'confirm': confirm}));
    await afterDeleted?.call();
  }

  /// A server's refusal in its own words; anything else in plain ones.
  static Future<T> _ask<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on ApiError catch (e) {
      if (e.kind == ApiErrorKind.network) {
        throw const UserFacingError('Couldn’t reach the server. Check your connection and try again.');
      }
      throw UserFacingError(e.message);
    }
  }

  void dispose() {
    _disposed = true;
    blocked.dispose();
    tosAccepted.dispose();
  }
}
