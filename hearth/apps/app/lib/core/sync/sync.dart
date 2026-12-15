// /bootstrap into the local database, and the server's live events through the reducers registered for them
// (registry.dart; reducers/lists.dart, messages.dart, trust.dart; events.dart lists which). Sync keeps the order
// (one at a time, as they arrived), the tombstones and the bootstrap; the session-level events (presence, typing,
// config, maintenance) are handled here for SHELL. The cryptography is not here: a MessageOpener (the account,
// through the Rust core) opens messages, and key states go to a handler (GroupKeys). Trust decisions go through
// TrustPolicy.
import 'dart:async';
import 'dart:convert';

import '../store/database.dart';
import '../trust/trust_policy.dart';
import 'events.dart';
import 'reducers/lists.dart';
import 'reducers/messages.dart';
import 'reducers/trust.dart';
import 'registry.dart';

/// How a message opened (M4 spec §2.4): MESSAGES maps the three to a message, "could not be decrypted" and "needs a
/// newer version of Cindrly". The Rust core decides which.
enum OpenState { ok, failed, unknownFormat }

/// A message opened by the Rust core.
class Opened {
  const Opened(this.text, this.format, {required this.verified, this.bound = true, this.payloadJson})
    : state = OpenState.ok,
      prefix = null;

  /// Known format, did not open (wrong key, tampered, wrong place).
  const Opened.failed()
    : text = null,
      format = '',
      verified = false,
      bound = false,
      payloadJson = null,
      prefix = null,
      state = OpenState.failed;

  /// A ciphertext prefix (or payload version) this core does not read.
  const Opened.unknownFormat(String this.prefix)
    : text = null,
      format = '',
      verified = false,
      bound = false,
      payloadJson = null,
      state = OpenState.unknownFormat;

  final OpenState state;
  final String? text;
  final String format;

  /// The decrypted payload as JSON (for cindrly-render's clean_payload), when it opened.
  final String? payloadJson;

  /// The unknown prefix (`c9:`), for [OpenState.unknownFormat].
  final String? prefix;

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

/// Someone typing in a conversation (from the `typing` event).
typedef Typing = ({String conversationId, String userId, DateTime at});

/// An event SHELL's session acts on: config:update, server:maintenance, server:restarting.
typedef SessionNotice = ({String name, Object? data});

/// The reducers every Sync starts with, in package order.
SyncRegistry defaultReducers() {
  final r = SyncRegistry();
  registerListsReducers(r);
  registerMessagesReducers(r);
  registerTrustReducers(r);
  return r;
}

class Sync {
  Sync(this.db, this.trust, {this.opener, this.onKeyState, SyncRegistry? reducers})
    : reducers = reducers ?? defaultReducers();

  final CindrlyDatabase db;
  final TrustPolicy trust;
  MessageOpener? opener;
  KeyStateHandler? onKeyState;
  final SyncRegistry reducers;

  /// Ephemeral state (not stored).
  final presence = <String, String>{};
  final typing = <String, DateTime>{}; // "<conversation>/<userId>" -> when
  int configVersion = 0;
  bool maintenance = false;

  final _presence = StreamController<Map<String, String>>.broadcast();
  final _typing = StreamController<Typing>.broadcast();
  final _notices = StreamController<SessionNotice>.broadcast();

  /// The whole presence map after each user:presence batch.
  Stream<Map<String, String>> get presenceChanges => _presence.stream;
  Stream<Typing> get typingEvents => _typing.stream;
  Stream<SessionNotice> get notices => _notices.stream;

  /// Called with each /bootstrap after its rows are written and before its key states go to [onKeyState] (TRUST's
  /// KeyRunner: servers, DMs and people for the key manager first).
  final bootstrapHooks = <Future<void> Function(Map<String, dynamic> boot)>[];

  /// Called with every server event after its reducer ran, in the same order (TRUST's KeyRunner reads people's
  /// records and membership changes as the server sent them).
  final eventObservers = <Future<void> Function(String name, Object? data)>[];

  /// The last /bootstrap applied (in memory only), for a key manager that starts after it.
  Map<String, dynamic>? lastBootstrap;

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

  /// Marks messages deleted for this session (reducers call it).
  void tombstone(Iterable<String> ids) {
    _deleted.addAll(ids);
    if (_deleted.length > _maxDeleted) _deleted.removeAll(_deleted.take(_deleted.length - _maxDeleted).toList());
  }

  bool isDeleted(String id) => _deleted.contains(id);

  /// One row of [kind] from a REST response, through the same reducer events use (spec §5.2).
  Future<void> applyRow(String kind, Map<String, dynamic> row) => _serial(() => this.row(kind, row));

  /// The same, for a reducer already running in the queue.
  Future<void> row(String kind, Map<String, dynamic> row) async {
    final r = reducers.rowReducer(kind) ?? (throw StateError('no row reducer for $kind'));
    await r(this, row);
  }

  // ---------------------------------------------------------------------------------------------- bootstrap

  /// /bootstrap (at sign-in, and again after every reconnect: the server doesn't replay what was missed).
  Future<void> applyBootstrap(Map<String, dynamic> boot) => _serial(() => _applyBootstrap(boot));

  /// After a reconnect (app.js runs loadBootstrap on every socket 'connect'): fetches /bootstrap and applies it in
  /// the queue's order, so the events that arrive meanwhile are applied after it.
  Future<void> resync(Future<Map<String, dynamic>> Function() fetch) => _serial(() async {
    await _applyBootstrap(await fetch());
  });

  Future<void> _applyBootstrap(Map<String, dynamic> boot) async {
    final me = asMap(boot['me']);
    final serverNow = asInt(boot['serverNow']);
    await db.transaction(() async {
      if (asStr(me['id']) != null) await db.setMeta('me', me['id'] as String);
      // A8 asks for a two-factor code only when it is on (settings.js codeField).
      if (me.containsKey('totpEnabled')) await db.setMeta('me.totp', me['totpEnabled'] == true ? '1' : '0');
      if (serverNow != null) {
        await db.setMeta('serverOffset', '${serverNow - DateTime.now().millisecondsSinceEpoch}');
      }
      final users = asMap(boot['users']);
      for (final e in users.entries) {
        await row('user', {...asMap(e.value), 'id': e.key});
      }
      if (asStr(me['id']) != null) await row('user', me);
      for (final s in asList(boot['servers'])) {
        await row('server', asMap(s));
      }
      for (final d in asList(boot['dms'])) {
        await row('dm', asMap(d));
      }
      final rel = boot['relationships'];
      if (rel is Map) {
        for (final e in rel.entries) {
          await row('relationship', {'userId': e.key, ...asMap(e.value)});
        }
      } else {
        for (final r in asList(rel)) {
          await row('relationship', asMap(r));
        }
      }
    });
    lastBootstrap = boot;
    for (final h in List.of(bootstrapHooks)) {
      await h(boot);
    }
    final ks = asMap(boot['keyStates']);
    for (final k in ks.values) {
      await onKeyState?.call(asMap(k));
    }
  }

  // ------------------------------------------------------------------------------------------------- events

  /// Applies one server event (after every one queued before it). Returns false for the ones not handled yet
  /// (events.dart, deferred).
  Future<bool> apply(String name, Object? data) => _serial(() => _apply(name, data));

  Future<bool> _apply(String name, Object? data) async {
    final r = reducers.eventReducer(name);
    if (r != null) {
      await r(this, data);
    } else if (!_session(name, data)) {
      unhandled[name] = (unhandled[name] ?? 0) + 1;
      await _observe(name, data);
      return false;
    }
    await _observe(name, data);
    final info = eventInfo(name);
    return info != null && info.status != EventStatus.deferred;
  }

  Future<void> _observe(String name, Object? data) async {
    for (final o in List.of(eventObservers)) {
      await o(name, data);
    }
  }

  /// The session-level events (SHELL): kept in memory or passed on as notices. False for anything else.
  bool _session(String name, Object? data) {
    final d = asMap(data);
    switch (name) {
      case 'user:presence':
        for (final p in asList(data)) {
          final x = asMap(p);
          final id = asStr(x['id']);
          if (id == null) continue;
          final pr = x['presence'];
          presence[id] = pr is String ? pr : jsonEncode(pr);
        }
        _presence.add(Map.unmodifiable(presence));
      case 'typing':
        final conv = asStr(d['channelId']) ?? asStr(d['dmId']);
        final uid = asStr(d['userId']);
        if (conv != null) {
          final at = DateTime.now();
          typing['$conv/$uid'] = at;
          if (uid != null) _typing.add((conversationId: conv, userId: uid, at: at));
        }
      case 'config:update':
        configVersion++;
        _notices.add((name: name, data: data));
      case 'server:maintenance':
        maintenance = d['on'] == true || d['message'] is String;
        _notices.add((name: name, data: data));
      case 'server:restarting':
        _notices.add((name: name, data: data));
      case 'session:revoked':
      case 'flood':
        break; // the connection acts on these (realtime/socket.dart)
      default:
        return false;
    }
    return true;
  }

  Future<void> close() async {
    await _presence.close();
    await _typing.close();
    await _notices.close();
  }
}
