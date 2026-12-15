// Every signed-in account on this device (M4 spec §5.3): opening their sessions, signing in (a temporary account
// key until the user id is known), switching, signing out, and what to show after a sign-out (A12).
//
// Storage per account: <support>/accounts/<accountKey>/cindrly.db (SQLCipher, keyed from the account's part of the
// secure store), PrefixedSecureStore('acct/<accountKey>/'). Desktop keeps every signed-in session connected; phones
// only the active one (others connect on switch).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/account/account.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/api/transport.dart';
import '../../core/net/pinning.dart';
import '../../core/realtime/socket.dart';
import '../../core/store/database.dart';
import '../../core/store/secure_store.dart';
import '../../core/trust/trust_policy.dart';
import '../contracts/contracts.dart';
import 'account_registry.dart';
import 'app_session.dart';

/// Device notes (A9) at app level, per origin and username: they must outlive a sign-out (the web keeps them across
/// log-outs) so a known device skips the "new sign-in" e-mail.
class SecureDeviceNotes implements DeviceNotes {
  SecureDeviceNotes(this.store, Uri origin) : _o = base64Url.encode(utf8.encode(originOf(origin))).replaceAll('=', '');
  final SecureStore store;
  final String _o;
  String _k(String username) =>
      'device.$_o.${base64Url.encode(utf8.encode(username.toLowerCase())).replaceAll('=', '')}';
  @override
  Future<String?> read(String username) => store.readText(_k(username));
  @override
  Future<void> write(String username, String note) => store.writeText(_k(username), note);
}

/// What the manager needs from the platform; tests pass in-memory and fake parts.
class SessionEnvironment {
  SessionEnvironment({
    required this.secure,
    required this.pins,
    required this.solveCaptcha,
    this.supportDir,
    this.transportFor,
    this.connectorFor,
    this.trustPolicy,
    this.keepAllConnected = true,
    this.registerPackages,
    this.connectSockets = true,
  });

  /// The app-level secure store (accounts get a prefixed part of it).
  final ListableSecureStore secure;
  final PinnedClients pins;
  final CaptchaSolver solveCaptcha;

  /// null: databases in memory (tests).
  final Directory? supportDir;

  /// The HTTP transport for an origin; default: dart:io with the origin's pinned client.
  final Future<HttpTransport> Function(Uri origin)? transportFor;
  final Future<WsConnector> Function(Uri origin)? connectorFor;

  /// default: KeysTrustPolicy (cindrly-keys); tests without the Rust library pass a TofuTrustPolicy.
  final TrustPolicy Function()? trustPolicy;
  final bool keepAllConnected;

  /// The packages' register(Session) functions, in order (bootstrap.dart).
  final void Function(Session s)? registerPackages;

  /// Tests that only look at screens leave sockets off.
  final bool connectSockets;
}

/// A sign-in in progress (A1-A7): an account on a temporary key until the server says who it is.
class PendingSignIn {
  PendingSignIn._(this.tempKey, this.origin, this.api, this.account, this.db, this.secure);
  final String tempKey;
  final Uri origin;
  final ApiClient api;
  final Account account;
  final CindrlyDatabase db;
  final PrefixedSecureStore secure;

  /// Set while the robot check is being solved (the screen's "Checking you're not a robot…" line).
  final captchaWorking = ValueNotifier(false);
}

class SignedOutNotice {
  const SignedOutNotice(this.entry, this.reason);
  final AccountEntry entry;
  final String reason;
}

class SessionManager extends ChangeNotifier {
  SessionManager(this.env, this.registry);
  final SessionEnvironment env;
  final AccountRegistry registry;
  final _sessions = <String, AppSession>{};

  /// The last sign-out this device did not ask for (A12), until dismissed.
  final signedOut = ValueNotifier<SignedOutNotice?>(null);

  /// Unread dots per account in the switcher (LISTS sets them; SHELL shows them).
  final unread = ValueNotifier<Map<String, bool>>(const {});

  AppSession? get active => registry.activeKey == null ? null : _sessions[registry.activeKey];
  Map<String, AppSession> get sessions => Map.unmodifiable(_sessions);

  // ----------------------------------------------------------------------------------------------- storage

  File? _dbFile(String key) => env.supportDir == null ? null : File('${env.supportDir!.path}/accounts/$key/cindrly.db');

  PrefixedSecureStore _secureFor(String key) => PrefixedSecureStore(env.secure, 'acct/$key/');

  Future<CindrlyDatabase> _openDb(String key, SecureStore secure) async {
    final dbKey = await secure.databaseKey();
    final f = _dbFile(key);
    if (f == null) return CindrlyDatabase.memory(dbKey);
    await f.parent.create(recursive: true);
    return CindrlyDatabase.open(f, dbKey);
  }

  Future<ApiClient> _api(Uri origin) async {
    final transport = env.transportFor != null
        ? await env.transportFor!(origin)
        : IoTransport(client: await env.pins.clientFor(origin));
    return ApiClient(
      origin,
      transport: transport,
      solveCaptcha: env.solveCaptcha,
      deviceNotes: SecureDeviceNotes(env.secure, origin),
    );
  }

  Future<WsConnector> _connector(Uri origin) async =>
      env.connectorFor != null ? env.connectorFor!(origin) : ioConnector(client: await env.pins.clientFor(origin));

  Account _account(
    ApiClient api,
    CindrlyDatabase db,
    SecureStore secure,
    WsConnector connector,
    String key, {
    String? keysState,
  }) => Account(
    api: api,
    db: db,
    secure: secure,
    // The key manager's state this device stored (TRUST's KeyRunner writes it): pins survive restarts.
    trust: env.trustPolicy?.call() ?? KeysTrustPolicy(stateFor: (_) => keysState),
    connector: connector,
    onSignedOut: (reason) => _onSignedOut(key, reason),
  );

  // ------------------------------------------------------------------------------------------- start, open

  /// Opens the accounts this device has (all on desktop, the active one on phones).
  Future<void> start() async {
    await registry.load();
    for (final e in registry.accounts) {
      if (env.keepAllConnected || e.accountKey == registry.activeKey) {
        try {
          await open(e);
        } catch (_) {
          // A11/A12 territory: the session could not be opened (signed out meanwhile); it shows as signed out.
        }
      }
    }
    notifyListeners();
  }

  /// Opens (resumes) one account's session.
  Future<AppSession> open(AccountEntry e) async {
    final have = _sessions[e.accountKey];
    if (have != null) return have;
    final secure = _secureFor(e.accountKey);
    final db = await _openDb(e.accountKey, secure);
    final api = await _api(e.originUri);
    final account = _account(
      api,
      db,
      secure,
      await _connector(e.originUri),
      e.accountKey,
      keysState: await db.getMeta('keys.state'),
    );
    final s = AppSession(
      accountKey: e.accountKey,
      origin: e.originUri,
      api: api,
      db: db,
      account: account,
      secure: secure,
    );
    _sessions[e.accountKey] = s;
    try {
      final r = await account.resume();
      await s.navController.restore();
      await s.refreshConfig();
      env.registerPackages?.call(s);
      if (r.offline) {
        s.markUnreachable();
      } else if (env.connectSockets) {
        s.connect();
      }
    } catch (err) {
      _sessions.remove(e.accountKey);
      await s.close();
      rethrow;
    }
    notifyListeners();
    return s;
  }

  // ---------------------------------------------------------------------------------------------- sign-in

  /// A1: the server's public `/config`. A refused certificate comes back as its [CertificateProblem] (A2/A3).
  Future<Map<String, dynamic>> probeConfig(Uri origin) async {
    final api = await _api(origin);
    final url = api.url('/config');
    env.pins.takeProblem(url);
    try {
      return await api.get('/config');
    } on ApiError catch (e) {
      if (e.kind == ApiErrorKind.network) {
        final p = env.pins.takeProblem(url);
        if (p != null) throw p;
      }
      rethrow;
    }
  }

  /// A2 "Trust this server".
  Future<void> trustCertificate(CertificateProblem p) => env.pins.trust(Uri.parse(p.origin), p.presented);

  /// Starts a sign-in or sign-up against [origin] on a temporary key.
  Future<PendingSignIn> beginSignIn(Uri origin) async {
    final r = Random.secure();
    final tmp = 'tmp${List.generate(13, (_) => 'abcdefghijklmnopqrstuvwxyz234567'[r.nextInt(32)]).join()}';
    final secure = _secureFor(tmp);
    final db = await _openDb(tmp, secure);
    late PendingSignIn p;
    final transport = env.transportFor != null
        ? await env.transportFor!(origin)
        : IoTransport(client: await env.pins.clientFor(origin));
    final api = ApiClient(
      origin,
      transport: transport,
      solveCaptcha: (salt, difficulty) async {
        p.captchaWorking.value = true;
        try {
          return await env.solveCaptcha(salt, difficulty);
        } finally {
          p.captchaWorking.value = false;
        }
      },
      deviceNotes: SecureDeviceNotes(env.secure, origin),
    );
    final account = Account(api: api, db: db, secure: secure, trust: env.trustPolicy?.call());
    p = PendingSignIn._(tmp, origin, api, account, db, secure);
    return p;
  }

  /// Whether this device has signed in to [username] on [origin] before (A9's "This device will be remembered").
  Future<bool> knownDevice(Uri origin, String username) async =>
      (await SecureDeviceNotes(env.secure, origin).read(username)) != null;

  /// The account signed in: move its storage to its real key, list it, open its session, make it active.
  Future<AppSession> completeSignIn(PendingSignIn p) async {
    final uid = p.account.userId ?? (throw StateError('not signed in'));
    final base = p.origin.toString().replaceAll(RegExp(r'/+$'), '');
    final key = accountKeyFor(base, uid);
    final existing = _sessions[key];
    if (existing != null) {
      // Signed in again to an account that is open: keep the open one, drop this sign-in's copy.
      await _discard(p, keepServerSession: true);
      await registry.setActive(key);
      notifyListeners();
      return existing;
    }
    if (registry.full && !registry.accounts.any((a) => a.accountKey == key)) {
      await abandon(p);
      throw const UserFacingError('You can sign in to at most 5 accounts on this device.');
    }
    // Secrets first (the database's key among them), then the database file.
    final names = await env.secure.names();
    final from = 'acct/${p.tempKey}/';
    final to = 'acct/$key/';
    for (final n in names.where((n) => n.startsWith(to))) {
      await env.secure.delete(n);
    }
    for (final n in names.where((n) => n.startsWith(from))) {
      final v = await env.secure.read(n);
      if (v != null) await env.secure.write('$to${n.substring(from.length)}', Uint8List.fromList(v));
      await env.secure.delete(n);
    }
    final username = p.account.username;
    final me = await (p.db.select(p.db.users)..where((t) => t.id.equals(uid))).getSingleOrNull();
    await p.account.close();
    await p.db.close();
    if (env.supportDir != null) {
      final src = Directory('${env.supportDir!.path}/accounts/${p.tempKey}');
      final dst = Directory('${env.supportDir!.path}/accounts/$key');
      if (await dst.exists()) await dst.delete(recursive: true);
      if (await src.exists()) await src.rename(dst.path);
    }
    // In memory (tests) the database is simply opened again: resume() reloads it from /bootstrap.
    await registry.put(
      AccountEntry(accountKey: key, origin: base, userId: uid, username: username, displayName: me?.displayName),
    );
    return open(registry.active!);
  }

  /// A sign-in that was not finished (cancelled, failed): its temporary storage goes.
  Future<void> abandon(PendingSignIn p) => _discard(p, keepServerSession: false);

  Future<void> _discard(PendingSignIn p, {required bool keepServerSession}) async {
    if (!keepServerSession && p.api.token != null) {
      try {
        await p.api.logout();
      } catch (_) {}
    }
    await p.account.close();
    try {
      await p.db.close();
    } catch (_) {}
    await p.secure.clear();
    await _deleteFiles(p.tempKey);
  }

  // ----------------------------------------------------------------------------------------- switch, out

  Future<void> switchTo(String accountKey) async {
    final e = registry.accounts.where((a) => a.accountKey == accountKey).firstOrNull;
    if (e == null) return;
    await registry.setActive(accountKey);
    if (!_sessions.containsKey(accountKey)) await open(e);
    if (!env.keepAllConnected) {
      for (final k in _sessions.keys.where((k) => k != accountKey).toList()) {
        await _sessions.remove(k)!.close();
      }
    }
    notifyListeners();
  }

  /// "Sign out" for one account: the server session ends and this device's copy is wiped (Account.logout).
  Future<void> signOut(String accountKey) async {
    final s = _sessions[accountKey];
    if (s == null) {
      await _forget(accountKey);
      return;
    }
    await s.account.logout();
  }

  Future<void> _onSignedOut(String key, String reason) async {
    final entry = registry.accounts.where((a) => a.accountKey == key).firstOrNull;
    await _forget(key);
    final sentence = reason != 'signed_out' && reason != 'logged_out';
    if (entry != null && sentence) signedOut.value = SignedOutNotice(entry, reason);
    notifyListeners();
  }

  Future<void> _forget(String key) async {
    final s = _sessions.remove(key);
    await s?.close();
    await _secureFor(key).clear();
    await _deleteFiles(key);
    await registry.remove(key);
  }

  /// The account's folder (database, attachment cache, staged uploads) and, from earlier versions, its messages
  /// folder outside it.
  Future<void> _deleteFiles(String key) async {
    final root = env.supportDir;
    if (root == null) return;
    for (final d in [
      Directory('${root.path}/accounts/$key'),
      Directory('${root.path}/messages/${key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}'),
    ]) {
      if (await d.exists()) await d.delete(recursive: true);
    }
  }

  void dismissSignedOut() => signedOut.value = null;

  /// What an account built by the manager calls when it signs out (fixtures build theirs by hand).
  @visibleForTesting
  Future<void> debugSignedOut(String accountKey, String reason) => _onSignedOut(accountKey, reason);

  /// Adds an already-open session (tests and fixtures).
  @visibleForTesting
  Future<void> debugAdd(AccountEntry e, AppSession s) async {
    _sessions[e.accountKey] = s;
    await registry.put(e);
    env.registerPackages?.call(s);
    notifyListeners();
  }

  Future<void> closeAll() async {
    for (final s in _sessions.values.toList()) {
      await s.close();
    }
    _sessions.clear();
  }
}
