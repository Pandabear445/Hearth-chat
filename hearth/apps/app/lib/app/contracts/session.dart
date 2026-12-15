// One signed-in account (M4 spec §5.3, §8.3): its database, API client, account, sync, connection, and the services
// packages register. Widgets get it with SessionScope.of(context).
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/account/account.dart';
import '../../core/api/api_client.dart';
import '../../core/store/database.dart';
import '../../core/sync/sync.dart';
import 'nav.dart';
import 'registries.dart';

/// The server-corrected clock (from /bootstrap's serverNow).
abstract class ServerClock {
  DateTime now();
  int nowMs();
}

/// What GET /api/config says (refreshed on config:update).
class ServerConfig {
  const ServerConfig(this.raw);
  final Map<String, dynamic> raw;
  static const empty = ServerConfig({});

  String get name => raw['name'] is String && (raw['name'] as String).isNotEmpty ? raw['name'] as String : 'Cindrly';
  String? get tagline =>
      raw['tagline'] is String && (raw['tagline'] as String).isNotEmpty ? raw['tagline'] as String : null;
  bool get registrationOpen => raw['registrationOpen'] != false;
  bool get registrationRequiresCode => raw['registrationRequiresCode'] == true;
  int get termsVersion => raw['termsVersion'] is num ? (raw['termsVersion'] as num).toInt() : 0;
  String? get maintenance => raw['maintenance'] is String ? raw['maintenance'] as String : null;
  String? get version => raw['version'] is String ? raw['version'] as String : null;

  /// Only an https privacy policy link is shown (as the web).
  String? get privacyUrl {
    final u = raw['privacyUrl'];
    return u is String && u.toLowerCase().startsWith('https://') ? u : null;
  }

  /// The disappearing timers this server offers (seconds).
  List<int> get disappearingChoices {
    final d = raw['disappearing'];
    final c = d is Map ? d['choices'] : null;
    return [
      for (final x in c is List ? c : const [])
        ?(x is num ? x.toInt() : (x is Map && x['seconds'] is num ? (x['seconds'] as num).toInt() : null)),
    ];
  }
}

enum ConnectionStatus {
  /// First connect after start or sign-in.
  connecting,
  online,

  /// Lost; the socket is reconnecting by conn.js's rules. The pill shows after 1.5 s.
  reconnecting,

  /// The server could not be reached at start: the app reads the database only.
  unreachable,

  /// `server:maintenance` / a 503 maintenance.
  maintenance,

  /// `server:restarting`: expect a reconnect.
  restarting,
}

class TypingEvent {
  const TypingEvent({required this.conversationId, required this.userId, required this.at});
  final String conversationId;
  final String userId;
  final DateTime at;
}

/// Someone as the app shows them: names come from the database (Users, Members).
class UserInfo {
  const UserInfo({required this.id, required this.username, this.displayName, this.nick});
  final String id;
  final String username;
  final String? displayName;

  /// The server nickname, when asked for a server.
  final String? nick;

  /// server nick > display name > username (M3).
  String get shownName => (nick != null && nick!.isNotEmpty)
      ? nick!
      : (displayName != null && displayName!.isNotEmpty)
      ? displayName!
      : username;
}

/// Names, avatars and nicks (a query over Users and Members).
abstract class UserDirectory {
  Stream<UserInfo?> watch(String userId, {String? serverId});
  Future<UserInfo?> get(String userId, {String? serverId});
}

abstract class Session {
  String get accountKey;
  Uri get origin;
  String get userId;
  String get username;
  ApiClient get api;
  CindrlyDatabase get db;
  Account get account;
  Sync get sync;
  ServerClock get clock;
  ValueListenable<ServerConfig> get config;
  ValueListenable<ConnectionStatus> get connection;

  /// userId -> online / idle / dnd / offline (user:presence, in memory).
  ValueListenable<Map<String, String>> get presence;
  Stream<TypingEvent> get typing;
  UserDirectory get users;
  Registries get registries;
  Nav get nav;

  /// A package service registered at session start (TrustPort, ModerationActions, ListsActions, ...).
  T service<T extends Object>();

  /// Registers (or replaces) a service; packages call this from their register(Session) function.
  void provide<T extends Object>(T service);

  /// Runs [f] when the session closes (packages dispose their controllers here).
  void onClose(Future<void> Function() f);
}

/// The active session for the widgets below.
class SessionScope extends InheritedWidget {
  const SessionScope({super.key, required this.session, required super.child});
  final Session session;

  static Session of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<SessionScope>();
    assert(s != null, 'no SessionScope above this widget');
    return s!.session;
  }

  static Session? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SessionScope>()?.session;

  @override
  bool updateShouldNotify(SessionScope old) => old.session != session;
}
