// The Session contract's implementation (M4 spec §5.3): one account's database, secure-store part, API client (with
// the origin's pinned HttpClient), account, sync and socket, the ephemeral state SHELL tracks (connection, config,
// presence, typing), the registries and the package services.
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:flutter/foundation.dart';

import '../../core/account/account.dart';
import '../../core/api/api_client.dart';
import '../../core/realtime/socket.dart';
import '../../core/store/database.dart';
import '../../core/store/secure_store.dart';
import '../../core/sync/sync.dart';
import '../contracts/contracts.dart';
import '../nav/nav_controller.dart';

class AppSession implements Session {
  AppSession({
    required this.accountKey,
    required this.origin,
    required this.api,
    required this.db,
    required this.account,
    required this.secure,
    NavController? nav,
    @visibleForTesting this.debugUserId,
    @visibleForTesting this.debugUsername,
  }) : _nav = nav ?? NavController(db: db) {
    _users = DbUserDirectory(db);
    // The stubs every port starts with (spec §8.3); packages replace them in their register(Session).
    provide<TrustPort>(const StubTrustPort());
    provide<TrustActions>(NavTrustActions(_nav));
    provide<ModerationActions>(const StubModerationActions());
    provide<ContentFilterPort>(StubContentFilter());
    provide<ListsActions>(const StubListsActions());
    _subs.add(sync.presenceChanges.listen((p) => _presence.value = p));
    _subs.add(
      sync.typingEvents.listen(
        (t) => _typing.add(TypingEvent(conversationId: t.conversationId, userId: t.userId, at: t.at)),
      ),
    );
    _subs.add(sync.notices.listen(_notice));
    // A rotated token (2FA, password change) is what the next start resumes with.
    _subs.add(
      api.tokens.listen((t) {
        if (t != null) unawaited(secure.writeText(SecureKeys.token, t));
      }),
    );
  }

  @override
  final String accountKey;
  @override
  final Uri origin;
  @override
  final ApiClient api;
  @override
  final CindrlyDatabase db;
  @override
  final Account account;
  final SecureStore secure;
  final NavController _nav;
  late final DbUserDirectory _users;
  final _registries = Registries();
  final _services = <Type, Object>{};
  final _closers = <Future<void> Function()>[];
  final _subs = <StreamSubscription<Object?>>[];
  final _config = ValueNotifier(ServerConfig.empty);
  final _connection = ValueNotifier(ConnectionStatus.connecting);
  final _presence = ValueNotifier<Map<String, String>>(const {});
  final _typing = StreamController<TypingEvent>.broadcast();
  StreamSubscription<RealtimeEvent>? _socketSub;
  bool _closed = false;

  /// Fixtures only: who this session is when the account was not signed in through the network.
  final String? debugUserId, debugUsername;

  @override
  String get userId => account.userId ?? debugUserId ?? '';
  @override
  String get username => debugUsername ?? account.username;
  @override
  Sync get sync => account.sync;
  @override
  late final ServerClock clock = _AccountClock(account);
  @override
  ValueListenable<ServerConfig> get config => _config;
  @override
  ValueListenable<ConnectionStatus> get connection => _connection;
  @override
  ValueListenable<Map<String, String>> get presence => _presence;
  @override
  Stream<TypingEvent> get typing => _typing.stream;
  @override
  UserDirectory get users => _users;
  @override
  Registries get registries => _registries;
  @override
  Nav get nav => _nav;
  NavController get navController => _nav;

  @override
  T service<T extends Object>() {
    final s = _services[T];
    if (s == null) throw StateError('no service $T registered');
    return s as T;
  }

  @override
  void provide<T extends Object>(T service) => _services[T] = service;

  @override
  void onClose(Future<void> Function() f) => _closers.add(f);

  /// For tests and fixtures: sets the connection state shown.
  @visibleForTesting
  void debugSetConnection(ConnectionStatus s) => _connection.value = s;

  /// For tests and fixtures: sets /config.
  @visibleForTesting
  void debugSetConfig(ServerConfig c) => _config.value = c;

  /// /config (kept in Meta for an offline start).
  Future<void> refreshConfig() async {
    try {
      final c = await api.get('/config');
      _config.value = ServerConfig(c);
      await db.setMeta('config', jsonEncode(c));
      if (c['maintenance'] is String) {
        _connection.value = ConnectionStatus.maintenance;
      } else if (_connection.value == ConnectionStatus.maintenance) {
        _connection.value = account.socket?.connected == true ? ConnectionStatus.online : ConnectionStatus.reconnecting;
      }
    } catch (_) {
      final kept = await db.getMeta('config');
      if (kept != null && _config.value.raw.isEmpty) {
        try {
          _config.value = ServerConfig(Map<String, dynamic>.from(jsonDecode(kept) as Map));
        } catch (_) {}
      }
    }
  }

  /// Connects the realtime socket and follows its state.
  void connect() {
    if (_closed) return;
    final s = account.connect();
    unawaited(_socketSub?.cancel());
    _socketSub = s.events.listen((e) {
      switch (e) {
        case Connected():
          if (_connection.value != ConnectionStatus.maintenance) _connection.value = ConnectionStatus.online;
        case Dropped():
          if (_connection.value != ConnectionStatus.restarting && _connection.value != ConnectionStatus.maintenance) {
            _connection.value = ConnectionStatus.reconnecting;
          }
        case Refused(:final message):
          _connection.value = message == 'maintenance' ? ConnectionStatus.maintenance : ConnectionStatus.reconnecting;
        default:
      }
    });
  }

  void markUnreachable() => _connection.value = ConnectionStatus.unreachable;

  void _notice(SessionNotice n) {
    switch (n.name) {
      case 'config:update':
        unawaited(refreshConfig());
      case 'server:maintenance':
        final d = n.data;
        final on = d is Map && (d['on'] == true || d['message'] is String);
        _connection.value = on ? ConnectionStatus.maintenance : ConnectionStatus.online;
        if (d is Map && d['message'] is String) {
          _config.value = ServerConfig({..._config.value.raw, 'maintenance': d['message']});
        } else if (!on) {
          _config.value = ServerConfig({..._config.value.raw}..remove('maintenance'));
        }
      case 'server:restarting':
        _connection.value = ConnectionStatus.restarting;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final f in _closers.reversed) {
      try {
        await f();
      } catch (_) {}
    }
    await _socketSub?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await account.close();
    await sync.close();
    await _typing.close();
    _nav.dispose();
    try {
      await db.close();
    } catch (_) {}
  }
}

class _AccountClock implements ServerClock {
  _AccountClock(this.account);
  final Account account;
  @override
  int nowMs() => account.serverNowMs;
  @override
  DateTime now() => DateTime.fromMillisecondsSinceEpoch(nowMs());
}

/// UserDirectory over the Users and Members tables.
class DbUserDirectory implements UserDirectory {
  DbUserDirectory(this.db);
  final CindrlyDatabase db;

  UserInfo _info(User u, Member? m) =>
      UserInfo(id: u.id, username: u.username, displayName: u.displayName, nick: m?.nick);

  @override
  Stream<UserInfo?> watch(String userId, {String? serverId}) {
    final users = (db.select(db.users)..where((t) => t.id.equals(userId))).watchSingleOrNull();
    if (serverId == null) return users.map((u) => u == null ? null : _info(u, null));
    return users.asyncMap((u) async {
      if (u == null) return null;
      final m = await (db.select(
        db.members,
      )..where((t) => t.serverId.equals(serverId) & t.userId.equals(userId))).getSingleOrNull();
      return _info(u, m);
    });
  }

  @override
  Future<UserInfo?> get(String userId, {String? serverId}) => watch(userId, serverId: serverId).first;
}
