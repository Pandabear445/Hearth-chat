// One signed-in account on this device: sign-up and sign-in (Argon2id, the one-time PBKDF2 upgrade, the robot check,
// two-factor), step-up, the account's own keys (signing key, post-quantum key), the realtime connection, server keys,
// c2 channel messages and d3 DMs, as public/js/app.js and secure.js do them. Every cryptographic step is a Rust core
// call (src/rust/api/proto.dart, the same functions the Rust test bot uses). Pure Dart: the headless client
// (apps/tools/headless) runs this without Flutter.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;

import '../../src/rust/api/proto.dart' as p;
import '../../src/rust/api/render.dart' as r;
import '../api/api_client.dart';
import '../api/api_error.dart';
import '../realtime/socket.dart';
import '../store/database.dart';
import '../store/secure_store.dart';
import '../sync/sync.dart';
import '../trust/trust_policy.dart';

/// A protocol step that failed for a reason the caller can test.
class AccountError implements Exception {
  AccountError(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => 'AccountError($code: $message)';
}

class _Me {
  _Me(this.id, this.publicKey, this.identity, this.pqSeed, this.signPublicKey, this.sign);
  final String id;
  final String publicKey;
  final Uint8List identity;
  final Uint8List? pqSeed;
  final String signPublicKey;
  final Uint8List sign;
}

/// What the password unlocked at sign-in or sign-up, for secure.js ensurePqKey's password branch. Used during the
/// sign-in only: nothing of the password is kept afterwards (a step-up asks for it again, as the web does).
class _PwCtx {
  _PwCtx(this.authKey, this.wrapKey, this.encPrivateKey);
  final String authKey;
  final Uint8List wrapKey;
  final String encPrivateKey;
}

/// The steps of a sign-in or sign-up the set-up screen (A7) names.
enum SignInStep {
  /// Deriving the password's keys and opening the identity.
  keys,

  /// The one-time PBKDF2 -> Argon2id upgrade, or the post-quantum key's set-up.
  upgrade,

  /// /bootstrap into the database.
  loading,
}

/// Server (group) keys by server and epoch (M4 spec §8.3). TRUST's KeyRunner implements this over KeyStore; until
/// it lands, [LegacyGroupKeys] does what M3 did, in memory (v2 stores no group keys, as secure.js).
abstract class GroupKeys {
  /// The epoch to write with, or null when none is known yet.
  int? currentEpoch(String serverId);
  Uint8List? key(String serverId, int epoch);

  /// A server's key state (/bootstrap keyStates, keys:state, server:add's keyState).
  Future<void> onKeyState(Map<String, dynamic> state);

  /// Forget everything (sign-out).
  void clear();
}

class SignInResult {
  SignInResult(this.userId, this.kdf, this.upgraded);
  final String userId;
  final String kdf;
  final bool upgraded;
}

class Account implements MessageOpener {
  Account({
    required this.api,
    required this.db,
    required this.secure,
    TrustPolicy? trust,
    this.socketHeaders = const {},
    this.connector,
    this.onSignedOut,
    GroupKeys Function(Account account)? groupKeys,
  }) : trust = trust ?? KeysTrustPolicy() {
    keys = groupKeys?.call(this) ?? LegacyGroupKeys(this);
    sync = Sync(db, this.trust, opener: this, onKeyState: (st) => keys.onKeyState(st));
    // A request answered "signed out" (401 / signed_out): the session is over on this device.
    _apiSignedOut = api.signedOut.listen((e) => unawaited(_signedOutHere(e.code ?? 'unauthorized')));
  }

  final ApiClient api;
  final CindrlyDatabase db;
  final SecureStore secure;
  final TrustPolicy trust;
  final Map<String, String> socketHeaders;
  final WsConnector? connector;
  late final Sync sync;

  /// Server keys: LegacyGroupKeys until TRUST's KeyRunner replaces it (at session start, once it holds the keys).
  late GroupKeys keys;

  /// After a sign-out (here, from another device, or a revoked session) the account's secrets and local data are
  /// wiped (the SecureStore, every database row); this then closes the database and deletes its file (the app's
  /// opener knows the file). Called with the reason.
  final Future<void> Function(String reason)? onSignedOut;

  _Me? _me;
  String _username = '';
  StreamSubscription<ApiError>? _apiSignedOut;
  StreamSubscription<RealtimeEvent>? _events;
  bool _wiping = false;
  final _peerPq = <String, String>{};
  final log = <String>[];
  RealtimeSocket? socket;
  int _serverOffset = 0;

  String? get userId => _me?.id;
  String get username => _username;

  _Me get _self => _me ?? (throw AccountError('signed_out', 'not signed in'));

  int get _now => DateTime.now().millisecondsSinceEpoch + _serverOffset;

  /// The server's clock, as /bootstrap's serverNow set it (ms since the epoch).
  int get serverNowMs => _now;

  static T _crypto<T>(T Function() f) {
    try {
      return f();
    } catch (e) {
      throw AccountError('crypto', '$e');
    }
  }

  // ------------------------------------------------------------------------------------------- sign-up, sign-in

  /// app.js regForm.onsubmit: Argon2id keys, a new identity, the robot check, then the keys' set-up. [code] is the
  /// registration code when the server asks for one; [onStep] names the steps for the set-up screen.
  Future<String> register(
    String username,
    String password, {
    String code = '',
    void Function(SignInStep)? onStep,
  }) async {
    onStep?.call(SignInStep.keys);
    final salt = p.newKdfSalt();
    final keys = await p.accountKeys(username: username, password: password, kdf: 'argon2id', salt: salt);
    final id = _crypto(() => p.createIdentity(wrapKey: keys.wrapKey));
    final config = await api.get('/config');
    final terms = config['termsVersion'];
    final res = await api.register({
      'username': username,
      'authKey': keys.authKey,
      'kdfSalt': salt,
      'publicKey': id.publicKey,
      'encPrivateKey': id.encPrivateKey,
      'code': code,
      'acceptTos': terms is num && terms > 0 ? terms : 1,
    });
    api.takeToken(res);
    await _signedIn(
      () => _finish(
        username,
        id.identityPkcs8,
        id.pqSeed,
        _PwCtx(keys.authKey, keys.wrapKey, id.encPrivateKey),
        onStep: onStep,
      ),
    );
    return _self.id;
  }

  /// app.js loginForm.onsubmit, with the one-time upgrade of a PBKDF2 account to Argon2id (POST /me/password,
  /// keepSessions, with the sign-in's step-up ticket). [totp]: a two-factor code (the first try without one
  /// answers need_2fa).
  Future<SignInResult> login(
    String username,
    String password, {
    String? totp,
    String? backupCode,
    void Function(SignInStep)? onStep,
  }) async {
    onStep?.call(SignInStep.keys);
    final params = await api.get('/auth/params?username=${Uri.encodeQueryComponent(username)}');
    final kdf = params['kdf'] as String? ?? 'argon2id';
    final keys = await p.accountKeys(username: username, password: password, kdf: kdf, salt: params['salt'] as String?);
    final res = await api.login(username, keys.authKey, totp: totp, backupCode: backupCode);
    var upgraded = false;
    await _signedIn(() async {
      final enc = res['encPrivateKey'] as String? ?? '';
      final opened = _crypto(() => p.openIdentity(wrapKey: keys.wrapKey, encPrivateKey: enc));
      var ctx = _PwCtx(keys.authKey, keys.wrapKey, enc);
      if (kdf != 'argon2id') {
        onStep?.call(SignInStep.upgrade);
        final salt = p.newKdfSalt();
        final next = await p.accountKeys(username: username, password: password, kdf: 'argon2id', salt: salt);
        final enc2 = _crypto(
          () => p.rewrapPrivateKey(oldWrapKey: keys.wrapKey, newWrapKey: next.wrapKey, encPrivateKey: enc),
        );
        final up = await api.post('/me/password', {
          'oldAuthKey': keys.authKey,
          'newAuthKey': next.authKey,
          'encPrivateKey': enc2,
          'salt': salt,
          'keepSessions': true,
          'fromEnvelope': p.envelopeHash(encPrivateKey: enc),
          if (res['stepUpTicket'] is String) 'stepUpTicket': res['stepUpTicket'],
        });
        api.takeToken(up);
        ctx = _PwCtx(next.authKey, next.wrapKey, enc2);
        upgraded = true;
      }
      await _finish(username, opened.identityPkcs8, opened.pqSeed, ctx, onStep: onStep);
    });
    return SignInResult(_self.id, kdf, upgraded);
  }

  /// The steps after the server handed out a session token: if one fails, that session is signed out again (never
  /// left live in ApiClient with nothing on this device to show for it) and nothing is kept.
  Future<void> _signedIn(Future<void> Function() steps) async {
    try {
      await steps();
    } catch (_) {
      _me = null;
      try {
        await api.logout();
      } catch (_) {
        api.token = null;
      }
      rethrow;
    }
  }

  /// app.js finishLogin + secure.js proveOwnKeys + ensurePqKey (with the password, as right after signing in).
  Future<void> _finish(
    String username,
    Uint8List identity,
    Uint8List? pqSeed,
    _PwCtx ctx, {
    void Function(SignInStep)? onStep,
  }) async {
    _username = username;
    final boot = await api.get('/bootstrap');
    final me = Map<String, dynamic>.from(boot['me'] as Map);
    final uid = me['id'] as String;
    final publicKey = me['publicKey'] as String? ?? '';
    if (!p.canonicalKey(publicKey: publicKey) || !p.ownsPublicKey(identityPkcs8: identity, publicKey: publicKey)) {
      throw AccountError('own_keys', 'the server lists another identity key for this account');
    }
    String signPublicKey;
    Uint8List sign;
    final listedSign = me['signPublicKey'];
    final encSign = boot['encSignPrivateKey'];
    if (listedSign is String && encSign is String) {
      signPublicKey = listedSign;
      sign = _crypto(
        () => p.unwrapSigningKey(identityPkcs8: identity, publicKey: publicKey, encSignPrivateKey: encSign),
      );
    } else {
      final k = _crypto(() => p.createSigningKey(identityPkcs8: identity, publicKey: publicKey));
      final ch = await api.post('/me/sign-key/challenge');
      final nonce = ch['nonce'] as String;
      final up = _crypto(
        () => p.signKeyUpload(
          identityPkcs8: identity,
          signPkcs8: k.signPkcs8,
          userId: uid,
          publicKey: publicKey,
          signPublicKey: k.signPublicKey,
          serverPublicKey: ch['serverPublicKey'] as String,
          nonce: nonce,
        ),
      );
      await api.post('/me/sign-key', {
        'signPublicKey': k.signPublicKey,
        'encSignPrivateKey': k.encSignPrivateKey,
        'nonce': nonce,
        'keyProof': up.keyProof,
        'signature': up.signature,
      });
      signPublicKey = k.signPublicKey;
      sign = k.signPkcs8;
    }
    if (!p.signsFor(signPublicKey: signPublicKey, signPkcs8: sign, userId: uid)) {
      throw AccountError('own_keys', 'the signing key does not match the one listed');
    }
    // The post-quantum key before anything is kept here: a failure leaves nothing half-applied on this device.
    final listedPq = me['pqPublicKey'];
    if (pqSeed == null || listedPq is! String) onStep?.call(SignInStep.upgrade);
    final seed = await _ensurePq(me, _Me(uid, publicKey, identity, pqSeed, signPublicKey, sign), ctx);
    _me = _Me(uid, publicKey, identity, seed, signPublicKey, sign);
    trust.openAccount(uid, identity);
    trust.pinSelf(uid, publicKey, signPublicKey);
    await secure.write(SecureKeys.identity, identity);
    await secure.write(SecureKeys.signing, sign);
    if (seed != null) await secure.write(SecureKeys.pqSeed, seed);
    if (api.token != null) await secure.writeText(SecureKeys.token, api.token!);
    if (boot['serverNow'] is num) {
      _serverOffset = (boot['serverNow'] as num).toInt() - DateTime.now().millisecondsSinceEpoch;
    }
    onStep?.call(SignInStep.loading);
    await sync.applyBootstrap(boot);
  }

  /// Opens this account again from what this device kept (the app's next start): the token and keys from the
  /// SecureStore, checked against the account's listed keys as at sign-in. With the server reachable, /bootstrap
  /// refreshes the database; without it ([offline] true afterwards) the account opens from the database alone and the
  /// caller connects later. Throws AccountError('no_session') when nothing usable is kept.
  Future<({bool offline})> resume() async {
    final token = await secure.readText(SecureKeys.token);
    final identity = await secure.read(SecureKeys.identity);
    final sign = await secure.read(SecureKeys.signing);
    final pqSeed = await secure.read(SecureKeys.pqSeed);
    if (token == null || identity == null || sign == null) throw AccountError('no_session', 'nothing kept');
    api.token = token;
    Map<String, dynamic>? boot;
    try {
      boot = await api.get('/bootstrap');
    } on ApiError catch (e) {
      if (e.signedOut) {
        await _wipe(e.code ?? 'expired');
        rethrow;
      }
      if (e.kind != ApiErrorKind.network && e.kind != ApiErrorKind.maintenance && e.kind != ApiErrorKind.server) {
        rethrow;
      }
    }
    final me = boot == null ? null : Map<String, dynamic>.from(boot['me'] as Map);
    final uid = me?['id'] as String? ?? await db.getMeta('me');
    if (uid == null) throw AccountError('no_session', 'no account id');
    final row = await (db.select(db.users)..where((t) => t.id.equals(uid))).getSingleOrNull();
    final publicKey = me?['publicKey'] as String? ?? row?.publicKey ?? '';
    final signPublicKey = me?['signPublicKey'] as String? ?? row?.signPublicKey ?? '';
    if (!p.canonicalKey(publicKey: publicKey) || !p.ownsPublicKey(identityPkcs8: identity, publicKey: publicKey)) {
      throw AccountError('own_keys', 'the server lists another identity key for this account');
    }
    if (!p.signsFor(signPublicKey: signPublicKey, signPkcs8: sign, userId: uid)) {
      throw AccountError('own_keys', 'the signing key does not match the one listed');
    }
    _username = me?['username'] as String? ?? row?.username ?? '';
    _me = _Me(uid, publicKey, identity, pqSeed, signPublicKey, sign);
    trust.openAccount(uid, identity);
    trust.pinSelf(uid, publicKey, signPublicKey);
    if (boot != null) {
      if (boot['serverNow'] is num) {
        _serverOffset = (boot['serverNow'] as num).toInt() - DateTime.now().millisecondsSinceEpoch;
      }
      await sync.applyBootstrap(boot);
    } else {
      _serverOffset = int.tryParse(await db.getMeta('serverOffset') ?? '') ?? 0;
    }
    return (offline: boot == null);
  }

  /// secure.js ensurePqKey with the password (as right after signing in). Returns the seed this device holds from
  /// now on.
  ///  - The server lists this account's key (signed by its proven signing key) and the envelope's seed fits it: done.
  ///  - Nothing listed and the envelope has a seed (a new account, an interrupted first start): it is published.
  ///  - Otherwise (an envelope from before the post-quantum key, or a listed key the envelope's seed doesn't fit,
  ///    or one this account didn't sign): the one-time upgrade. A new seed goes into the envelope (addPqToEnvelope)
  ///    and its key is published together with the new envelope (encPrivateKey, fromEnvelope), replacing the
  ///    listed one: the server takes a replacement only with a new envelope.
  Future<Uint8List?> _ensurePq(Map<String, dynamic> meRow, _Me m, _PwCtx ctx) async {
    final listed = meRow['pqPublicKey'] as String?;
    final listedMine =
        listed != null &&
        p.verifyPqKey(
              signPublicKeys: [m.signPublicKey],
              userId: m.id,
              publicKey: m.publicKey,
              pqPublicKey: listed,
              signature: meRow['pqSig'] as String? ?? '',
            ) !=
            null;
    final envSeed = m.pqSeed;
    final envPub = envSeed == null ? null : _crypto(() => p.pqPublicKey(pqSeed: envSeed));
    if (listedMine && envPub != null && envPub == listed) return envSeed;
    String sign(String pq) =>
        _crypto(() => p.signPqKey(signPkcs8: m.sign, userId: m.id, publicKey: m.publicKey, pqPublicKey: pq));
    if (listed == null && envSeed != null && envPub != null) {
      await api.post('/me/pq-key', {'pqPublicKey': envPub, 'pqSig': sign(envPub), 'authKey': ctx.authKey});
      return envSeed;
    }
    final up = _crypto(() => p.addPqToEnvelope(wrapKey: ctx.wrapKey, encPrivateKey: ctx.encPrivateKey));
    final pq = _crypto(() => p.pqPublicKey(pqSeed: up.pqSeed));
    await api.post('/me/pq-key', {
      'pqPublicKey': pq,
      'pqSig': sign(pq),
      'authKey': ctx.authKey,
      'encPrivateKey': up.encPrivateKey,
      'fromEnvelope': p.envelopeHash(encPrivateKey: ctx.encPrivateKey),
      if (listed != null) 'replace': true,
    });
    return up.pqSeed;
  }

  /// The password's keys for a step-up, from the password typed for it (the KDF and salt from GET /auth/params).
  Future<p.AccountKeys> _keysFor(String password) async {
    final params = await api.get('/auth/params?username=${Uri.encodeQueryComponent(_username)}');
    return p.accountKeys(
      username: _username,
      password: password,
      kdf: params['kdf'] as String? ?? 'argon2id',
      salt: params['salt'] as String?,
    );
  }

  // ------------------------------------------------------------------------------------- two-factor, step-up

  /// Settings, Two-factor: set-up with the password, then a code from the secret ([codeFor] turns the secret into
  /// the current code). The session's token is replaced (and the realtime connection follows it).
  Future<({String secret, int backupCodes})> enable2fa(
    String password,
    Future<String> Function(String secret) codeFor,
  ) async {
    _self;
    final keys = await _keysFor(password);
    final s = await api.post('/me/2fa/setup', {'authKey': keys.authKey});
    final secret = (s['secret'] as String).replaceAll(RegExp(r'\s'), '');
    final e = await api.post('/me/2fa/enable', {'code': await codeFor(secret)});
    api.takeToken(e);
    if (api.token != null) await secure.writeText(SecureKeys.token, api.token!);
    return (secret: secret, backupCodes: (e['backupCodes'] as List?)?.length ?? 0);
  }

  /// Step-up: the password-locked key needs the password and, with two-factor on, a fresh code. Opens the envelope
  /// it hands back and checks it is this account's. Returns the step-up ticket (null without two-factor).
  Future<({bool opened, String? ticket})> stepUp(String password, {String? totp}) async {
    _self;
    // The server checks the password typed now (auth-6): a wrong one is refused there, before any code is spent.
    final keys = await _keysFor(password);
    final r = await api.post('/me/keys/wrapped', StepUp(keys.authKey, totp: totp).body());
    final opened = _crypto(() => p.openIdentity(wrapKey: keys.wrapKey, encPrivateKey: r['encPrivateKey'] as String));
    return (opened: opened.publicKey == _self.publicKey, ticket: r['stepUpTicket'] as String?);
  }

  /// A8 (settings.js askPassword): the password typed now must open this account's key, with a two-factor code when
  /// on. Returns the proof the next sensitive request carries (the password's authKey and the step-up ticket, which
  /// stands in for the code once within 5 minutes). Throws AccountError('bad_password') when the key does not open.
  Future<({String authKey, String? ticket})> stepUpProof(String password, {String? code}) async {
    _self;
    final keys = await _keysFor(password);
    final c = code?.replaceAll(RegExp(r'\s'), '');
    final body = <String, dynamic>{'authKey': keys.authKey};
    if (c != null && c.isNotEmpty) body[RegExp(r'^\d{6}$').hasMatch(c) ? 'totp' : 'backupCode'] = c;
    final r = await api.post('/me/keys/wrapped', body);
    try {
      final opened = p.openIdentity(wrapKey: keys.wrapKey, encPrivateKey: r['encPrivateKey'] as String);
      if (opened.publicKey != _self.publicKey) throw AccountError('bad_password', 'not this account');
    } on AccountError {
      rethrow;
    } catch (_) {
      throw AccountError('bad_password', 'the key did not open');
    }
    return (authKey: keys.authKey, ticket: r['stepUpTicket'] as String?);
  }

  /// Signs out on the server, then wipes this account from the device (see [_wipe]).
  Future<void> logout() async {
    await _stopSocket();
    try {
      await api.logout();
    } finally {
      await _wipe('signed_out');
    }
  }

  /// DELETE /me succeeded: this device's copy (keys, token, database) goes now, not when a later request happens to
  /// answer account_deleted (the connection may drop, or the app be killed, before that).
  Future<void> deletedHere() async {
    await _stopSocket();
    api.token = null;
    await _wipe('account_deleted');
  }

  /// The session ended without this device asking (a 401 / signed_out answer, or the realtime rules said so).
  Future<void> _signedOutHere(String reason) async {
    if (_me == null) return;
    await _stopSocket();
    api.token = null;
    await _wipe(reason);
  }

  /// As the web wipes the device's keys on sign-out: the private keys, the post-quantum seed, the token and the
  /// database key leave the SecureStore, every database row goes, then [onSignedOut] closes and deletes the file.
  Future<void> _wipe(String reason) async {
    if (_wiping) return;
    _wiping = true;
    try {
      _me = null;
      _peerPq.clear();
      keys.clear();
      // Everything but the database's own key: the (now emptied) database file stays keyed with it, and a new key
      // would leave the next sign-in unable to open that file.
      final dbKey = await secure.read(SecureKeys.databaseKey);
      await secure.clear();
      if (dbKey != null) await secure.write(SecureKeys.databaseKey, dbKey);
      try {
        await sync.idle;
        await db.wipe();
      } catch (e) {
        log.add('wipe: $e');
      }
      await onSignedOut?.call(reason);
    } finally {
      _wiping = false;
    }
  }

  Future<void> _stopSocket() async {
    final sub = _events;
    _events = null;
    await sub?.cancel();
    final s = socket;
    socket = null;
    await s?.close();
  }

  // ------------------------------------------------------------------------------------------------ realtime

  /// Connects (and keeps reconnecting by conn.js's rules). Server events go through the sync reducers, then to
  /// [onEvent] listeners via [RealtimeSocket.events].
  RealtimeSocket connect() {
    // One connection per account: an earlier one is stopped first (its events no longer reach the reducers).
    final old = socket;
    final oldSub = _events;
    socket = null;
    _events = null;
    if (oldSub != null) unawaited(oldSub.cancel());
    if (old != null) unawaited(old.close());
    final s = RealtimeSocket(
      base: api.base,
      token: () => api.token,
      tokenChanges: api.tokens,
      connector: connector,
      headers: socketHeaders,
    );
    var first = true;
    // Sync applies events one at a time, in arrival order (its own queue): nothing here awaits.
    _events = s.events.listen((e) {
      switch (e) {
        case ServerEvent():
          unawaited(sync.apply(e.name, e.data).then<void>((_) {}, onError: (Object err) => log.add('${e.name}: $err')));
        case Connected():
          // app.js loads /bootstrap on every connect: the server doesn't replay what happened while this device was
          // away (new key epochs, keys wrapped for it, servers, members). The first connect follows a sign-in's.
          if (first) {
            first = false;
          } else {
            unawaited(
              sync
                  .resync(() => api.get('/bootstrap'))
                  .then<void>((_) {}, onError: (Object err) => log.add('resync: $err')),
            );
          }
        case SignedOut(:final reason):
          unawaited(_signedOutHere(reason));
        default:
      }
    });
    s.start();
    socket = s;
    return s;
  }

  // ------------------------------------------------------------------------------------------- server keys

  Future<PinnedKeys?> keysOf(String userId) async {
    final k = trust.keysOf(userId);
    if (k != null) return k;
    final u = await api.get('/users/$userId');
    final pk = u['publicKey'];
    if (pk is String) trust.see(userId, pk, u['signPublicKey'] as String?);
    return trust.keysOf(userId);
  }

  /// A server's key state (kept for the headless client and tests; the sync reducers call [keys]).
  Future<void> takeKeyState(Map<String, dynamic> st) => keys.onKeyState(st);

  Future<Uint8List?> groupKey(String serverId, int epoch) async => keys.key(serverId, epoch);

  Future<int> keyEpoch(String serverId) async =>
      keys.currentEpoch(serverId) ??
      (await (db.select(db.servers)..where((t) => t.id.equals(serverId))).getSingleOrNull())?.keyEpoch ??
      0;

  /// POST /invites/:code/join, then a fresh /bootstrap (as the web does). Returns the server and its first text
  /// channel.
  Future<({String serverId, String? channelId})> join(String code) async {
    final s = await api.post('/invites/${Uri.encodeComponent(code)}/join');
    await sync.applyBootstrap(await api.get('/bootstrap'));
    String? general;
    for (final c in (s['channels'] as List? ?? const [])) {
      if (c is Map && c['type'] == 'text') {
        general = c['id'] as String;
        break;
      }
    }
    return (serverId: s['id'] as String, channelId: general);
  }

  // ------------------------------------------------------------------------------------------------ channels

  /// Encrypts a channel message's payload (built by cindrly-render's build_payload; MESSAGES) with the server's
  /// current key and this account's signing key (c2). The caller POSTs it.
  Future<({String ciphertext, int epoch})> sealChannel(String channelId, String payloadJson) async {
    final ch = await (db.select(db.channels)..where((t) => t.id.equals(channelId))).getSingleOrNull();
    if (ch == null) throw AccountError('no_channel', channelId);
    final epoch = await keyEpoch(ch.serverId);
    final raw = keys.key(ch.serverId, epoch) ?? (throw AccountError('no_key', 'no key for epoch $epoch'));
    final me = _self;
    final ct = _crypto(
      () => p.encryptC2(
        raw: raw,
        channelId: channelId,
        epoch: BigInt.from(epoch),
        authorId: me.id,
        signPkcs8: me.sign,
        payloadJson: payloadJson,
      ),
    );
    return (ciphertext: ct, epoch: epoch);
  }

  Future<({String messageId, int epoch})> channelSend(String channelId, String text) async {
    final payload = p.messagePayload(text: text, atMs: _now.toDouble());
    final sealed = await sealChannel(channelId, payload);
    final m = await api.post('/channels/$channelId/messages', {'ciphertext': sealed.ciphertext, 'epoch': sealed.epoch});
    return (messageId: m['id'] as String, epoch: sealed.epoch);
  }

  /// spec §2.4: an unknown format is never tried (and never falls back to anything).
  static Opened? _unknownFormat(String ct) {
    final k = r.classifyCiphertext(text: ct);
    return k.class_ == r.CiphertextClass.unknown ? Opened.unknownFormat(k.prefix ?? '') : null;
  }

  @override
  Future<Opened?> openChannel(Map<String, dynamic> m) async {
    final ct = m['ciphertext'] as String? ?? '';
    try {
      final unknown = _unknownFormat(ct);
      if (unknown != null) return unknown;
      final epoch = p.c2Epoch(text: ct);
      if (epoch == null) return const Opened.failed();
      final raw = keys.key(m['serverId'] as String? ?? '', epoch.toInt());
      // No key for that epoch (yet): not opened; MESSAGES reopens it when the key arrives.
      if (raw == null) return null;
      final author = m['authorId'] as String? ?? '';
      final sign = (await keysOf(author))?.signPublicKey;
      final o = p.decryptC2(
        raw: raw,
        channelId: m['channelId'] as String? ?? '',
        authorId: author,
        authorSignPublicKeys: [?sign],
        text: ct,
      );
      final payload = jsonDecode(o.json) as Map<String, dynamic>;
      return Opened(
        payload['t'] as String?,
        'c2',
        verified: o.signedBy != null,
        bound: bound(payload, m),
        payloadJson: o.json,
      );
    } catch (e) {
      log.add('open ${m['id']}: $e');
      return const Opened.failed();
    }
  }

  // ----------------------------------------------------------------------------------------------------- DMs

  Future<String> dmOpen(String userId) async {
    final d = await api.post('/dms', {'userId': userId});
    await db.into(db.dms).insertOnConflictUpdate(DmsCompanion.insert(id: d['id'] as String, userId: userId));
    return d['id'] as String;
  }

  /// secure.js pqKeyOf: the peer's ML-KEM key, accepted only for their pinned identity key, with the fingerprint
  /// the server lists, signed by their pinned signing key.
  Future<String?> peerPq(String peer) async {
    final have = _peerPq[peer];
    if (have != null) return have;
    final k = await keysOf(peer);
    if (k == null || k.signPublicKey == null) return null;
    final r = await api.get('/users/$peer/pq-key');
    final pq = r['pqPublicKey'];
    final sig = r['pqSig'];
    if (pq is! String || sig is! String || r['publicKey'] != k.publicKey) return null;
    final fp = p.pqFingerprint(pqPublicKey: pq);
    final listed = (await (db.select(db.users)..where((t) => t.id.equals(peer))).getSingleOrNull())?.pq;
    if (fp == null || (listed != null && listed != fp)) return null;
    final ok = p.verifyPqKey(
      signPublicKeys: [k.signPublicKey!],
      userId: peer,
      publicKey: k.publicKey,
      pqPublicKey: pq,
      signature: sig,
    );
    if (ok == null) return null;
    _peerPq[peer] = pq;
    return pq;
  }

  /// Encrypts a DM payload in the format cindrly-crypto picks for this DM (d3 when both sides have post-quantum keys,
  /// and always once the DM has seen d3). The caller POSTs it.
  Future<({String ciphertext, String format})> sealDm(String dmId, String payloadJson) async {
    final dm = await (db.select(db.dms)..where((t) => t.id.equals(dmId))).getSingleOrNull();
    if (dm == null) throw AccountError('no_dm', dmId);
    final peerKeys = await keysOf(dm.userId) ?? (throw AccountError('no_keys', dm.userId));
    final pq = await peerPq(dm.userId);
    final me = _self;
    final format = p.dmWriteFormat(peerPqVerified: pq != null, ownPqSeed: me.pqSeed != null, dmSeenPq: dm.seenPq);
    final ct = _crypto(
      () => format == 'd3'
          ? p.encryptD3(
              dmId: dmId,
              myId: me.id,
              identityPkcs8: me.identity,
              publicKey: me.publicKey,
              pqSeed: me.pqSeed!,
              peerId: dm.userId,
              peerPublicKey: peerKeys.publicKey,
              peerPqPublicKey: pq!,
              payloadJson: payloadJson,
            )
          : p.encryptD2(
              dmId: dmId,
              myId: me.id,
              identityPkcs8: me.identity,
              peerPublicKey: peerKeys.publicKey,
              payloadJson: payloadJson,
            ),
    );
    if (format == 'd3') {
      await (db.update(db.dms)..where((t) => t.id.equals(dmId))).write(const DmsCompanion(seenPq: Value(true)));
    }
    return (ciphertext: ct, format: format);
  }

  Future<({String messageId, String format})> dmSend(String dmId, String text) async {
    final payload = p.messagePayload(text: text, atMs: _now.toDouble());
    final sealed = await sealDm(dmId, payload);
    final m = await api.post('/dms/$dmId/messages', {'ciphertext': sealed.ciphertext});
    return (messageId: m['id'] as String, format: sealed.format);
  }

  @override
  Future<Opened?> openDm(Map<String, dynamic> m) async {
    try {
      final unknown = _unknownFormat(m['ciphertext'] as String? ?? '');
      if (unknown != null) return unknown;
      final dmId = m['dmId'] as String? ?? '';
      final author = m['authorId'] as String? ?? '';
      final dm = await (db.select(db.dms)..where((t) => t.id.equals(dmId))).getSingleOrNull();
      final peer = dm?.userId ?? author;
      final a = await keysOf(author);
      final pk = await keysOf(peer);
      // Their keys are not known here (yet): not opened.
      if (a == null || pk == null) return null;
      final me = _self;
      final o = p.decryptDm(
        text: m['ciphertext'] as String? ?? '',
        dmId: dmId,
        authorId: author,
        myId: me.id,
        identityPkcs8: me.identity,
        publicKey: me.publicKey,
        pqSeed: me.pqSeed,
        authorPublicKeys: [a.publicKey],
        peerPublicKeys: [pk.publicKey],
      );
      final payload = jsonDecode(o.json) as Map<String, dynamic>;
      // Opened with the pinned key: trusted, so the binding counts (binding.js trustedBinding).
      return Opened(payload['t'] as String?, o.format, verified: true, bound: bound(payload, m), payloadJson: o.json);
    } catch (e) {
      log.add('open dm ${m['id']}: $e');
      return const Opened.failed();
    }
  }

  Future<void> close() async {
    await _stopSocket();
    await _apiSignedOut?.cancel();
    api.close();
  }
}

/// binding.js checkBinding, the parts a new message has: a 22-character unique id, the reply the server lists, and a
/// time within 10 minutes of the server's.
bool bound(Map<String, dynamic> payload, Map<String, dynamic> m) {
  final ts = (payload['ts'] as num?)?.toDouble() ?? 0;
  final at = (m['createdAt'] as num?)?.toDouble() ?? 0;
  final u = payload['u'];
  return u is String && u.length == 22 && payload['r'] == m['replyTo'] && (ts - at).abs() <= 10 * 60 * 1000;
}

/// Thrown errors in one shape for callers that report them (the headless client).
({String code, String message, int status, int? retryAfter, bool codeUsed}) describeError(Object e) {
  if (e is ApiError) {
    return (
      code: e.code ?? 'http',
      message: e.message,
      status: e.status,
      retryAfter: e.retryAfter,
      codeUsed: e.codeUsed,
    );
  }
  if (e is AccountError) return (code: e.code, message: e.message, status: 0, retryAfter: null, codeUsed: false);
  return (code: 'error', message: '$e', status: 0, retryAfter: null, codeUsed: false);
}

/// M3's server-key handling, kept until TRUST's KeyRunner implements [GroupKeys] over KeyStore: opens every wrapped
/// key handed to this account whose wrapper's pinned signing key signed it and whose key check matches (secure.js
/// applyState, the parts that don't need cindrly-keys). Keys stay in memory only.
class LegacyGroupKeys implements GroupKeys {
  LegacyGroupKeys(this.account);
  final Account account;
  final _keys = <String, Uint8List>{};
  final _epochs = <String, int>{};

  static String _k(String serverId, int epoch) => '$serverId@$epoch';

  @override
  int? currentEpoch(String serverId) => _epochs[serverId];

  @override
  Uint8List? key(String serverId, int epoch) => _keys[_k(serverId, epoch)];

  @override
  void clear() {
    _keys.clear();
    _epochs.clear();
  }

  @override
  Future<void> onKeyState(Map<String, dynamic> st) async {
    final a = account;
    final sid = st['serverId'] as String?;
    if (sid == null) return;
    final epoch = st['keyEpoch'];
    if (epoch is num) {
      _epochs[sid] = epoch.toInt();
      await (a.db.update(
        a.db.servers,
      )..where((t) => t.id.equals(sid))).write(ServersCompanion(keyEpoch: Value(epoch.toInt())));
    }
    final me = a._me;
    if (me == null) return;
    for (final k in (st['keys'] as List? ?? const [])) {
      final key = Map<String, dynamic>.from(k as Map);
      final e = (key['epoch'] as num).toInt();
      if (_keys.containsKey(_k(sid, e))) continue;
      final wrapper = key['wrapperId'] as String? ?? '';
      final wk = await a.keysOf(wrapper);
      if (wk?.signPublicKey == null) {
        a.log.add('$sid@$e: no signing key for wrapper $wrapper');
        continue;
      }
      try {
        final u = p.unwrapGroupKey(
          wrapped: key['wrapped'] as String,
          serverId: sid,
          epoch: BigInt.from(e),
          myId: me.id,
          identityPkcs8: me.identity,
          publicKey: me.publicKey,
          pqSeed: me.pqSeed,
          wrapperId: wrapper,
          wrapperSignPublicKeys: [wk!.signPublicKey!],
        );
        if (p.keyCheck(raw: u.raw, serverId: sid, epoch: BigInt.from(e)) != key['check']) {
          a.log.add('$sid@$e: key check failed');
          continue;
        }
        _keys[_k(sid, e)] = u.raw;
        a.log.add('$sid@$e: ${u.format} key from $wrapper');
      } catch (err) {
        a.log.add('$sid@$e: $err');
      }
    }
  }
}
