// One signed-in account on this device: sign-up and sign-in (Argon2id, the one-time PBKDF2 upgrade, the robot check,
// two-factor), step-up, the account's own keys (signing key, post-quantum key), the realtime connection, server keys,
// c2 channel messages and d3 DMs, as public/js/app.js and secure.js do them. Every cryptographic step is a Rust core
// call (src/rust/api/proto.dart, the same functions the Rust test bot uses). Pure Dart: the headless client
// (apps/tools/headless) runs this without Flutter.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, BooleanExpressionOperators;

import '../../src/rust/api/proto.dart' as p;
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
  }) : trust = trust ?? KeysTrustPolicy() {
    sync = Sync(db, this.trust, opener: this, onKeyState: takeKeyState);
  }

  final ApiClient api;
  final CindrlyDatabase db;
  final SecureStore secure;
  final TrustPolicy trust;
  final Map<String, String> socketHeaders;
  final WsConnector? connector;
  late final Sync sync;

  _Me? _me;
  String _username = '';
  String? _authKey;
  final _peerPq = <String, String>{};
  final log = <String>[];
  RealtimeSocket? socket;
  int _serverOffset = 0;

  String? get userId => _me?.id;
  String get username => _username;

  _Me get _self => _me ?? (throw AccountError('signed_out', 'not signed in'));

  int get _now => DateTime.now().millisecondsSinceEpoch + _serverOffset;

  static T _crypto<T>(T Function() f) {
    try {
      return f();
    } catch (e) {
      throw AccountError('crypto', '$e');
    }
  }

  // ------------------------------------------------------------------------------------------- sign-up, sign-in

  /// app.js regForm.onsubmit: Argon2id keys, a new identity, the robot check, then the keys' set-up.
  Future<String> register(String username, String password) async {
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
      'code': '',
      'acceptTos': terms is num && terms > 0 ? terms : 1,
    });
    await _finish(username, res, id.identityPkcs8, id.pqSeed, keys.authKey);
    return _self.id;
  }

  /// app.js loginForm.onsubmit, with the one-time upgrade of a PBKDF2 account to Argon2id (POST /me/password,
  /// keepSessions, with the sign-in's step-up ticket). [totp]: a two-factor code (the first try without one
  /// answers need_2fa).
  Future<SignInResult> login(String username, String password, {String? totp, String? backupCode}) async {
    final params = await api.get('/auth/params?username=${Uri.encodeQueryComponent(username)}');
    final kdf = params['kdf'] as String? ?? 'argon2id';
    final keys = await p.accountKeys(username: username, password: password, kdf: kdf, salt: params['salt'] as String?);
    final res = await api.login(username, keys.authKey, totp: totp, backupCode: backupCode);
    final enc = res['encPrivateKey'] as String? ?? '';
    final opened = _crypto(() => p.openIdentity(wrapKey: keys.wrapKey, encPrivateKey: enc));
    var authKey = keys.authKey;
    var upgraded = false;
    if (kdf != 'argon2id') {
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
      authKey = next.authKey;
      upgraded = true;
    }
    await _finish(username, null, opened.identityPkcs8, opened.pqSeed, authKey);
    return SignInResult(_self.id, kdf, upgraded);
  }

  /// app.js finishLogin + secure.js proveOwnKeys + ensurePqKey (with the password, as right after signing in).
  Future<void> _finish(
    String username,
    Map<String, dynamic>? res,
    Uint8List identity,
    Uint8List? pqSeed,
    String authKey,
  ) async {
    if (res != null) api.takeToken(res);
    _username = username;
    _authKey = authKey;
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
    _me = _Me(uid, publicKey, identity, pqSeed, signPublicKey, sign);
    trust.openAccount(uid, identity);
    trust.pinSelf(uid, publicKey, signPublicKey);
    await secure.write(SecureKeys.identity, identity);
    await secure.write(SecureKeys.signing, sign);
    if (pqSeed != null) await secure.write(SecureKeys.pqSeed, pqSeed);
    if (api.token != null) await secure.writeText(SecureKeys.token, api.token!);
    await _ensurePq(me, authKey);
    if (boot['serverNow'] is num) {
      _serverOffset = (boot['serverNow'] as num).toInt() - DateTime.now().millisecondsSinceEpoch;
    }
    await sync.applyBootstrap(boot);
  }

  /// secure.js ensurePqKey: publish this account's ML-KEM key if the server doesn't list the one this device holds.
  Future<void> _ensurePq(Map<String, dynamic> meRow, String authKey) async {
    final m = _self;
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
    final seed = m.pqSeed;
    if (listedMine && seed != null && _crypto(() => p.pqPublicKey(pqSeed: seed)) == listed) return;
    if (seed == null) throw AccountError('need_password', 'no post-quantum seed in this account\'s envelope');
    final pq = _crypto(() => p.pqPublicKey(pqSeed: seed));
    final sig = _crypto(() => p.signPqKey(signPkcs8: m.sign, userId: m.id, publicKey: m.publicKey, pqPublicKey: pq));
    await api.post('/me/pq-key', {
      'pqPublicKey': pq,
      'pqSig': sig,
      'authKey': authKey,
      if (listed != null) 'replace': true,
    });
  }

  // ------------------------------------------------------------------------------------- two-factor, step-up

  /// Settings, Two-factor: set-up with the password, then a code from the secret ([codeFor] turns the secret into
  /// the current code). The session's token is replaced (and the realtime connection follows it).
  Future<({String secret, int backupCodes})> enable2fa(Future<String> Function(String secret) codeFor) async {
    final s = await api.post('/me/2fa/setup', {'authKey': _authKey});
    final secret = (s['secret'] as String).replaceAll(RegExp(r'\s'), '');
    final e = await api.post('/me/2fa/enable', {'code': await codeFor(secret)});
    api.takeToken(e);
    if (api.token != null) await secure.writeText(SecureKeys.token, api.token!);
    return (secret: secret, backupCodes: (e['backupCodes'] as List?)?.length ?? 0);
  }

  /// Step-up: the password-locked key needs the password and, with two-factor on, a fresh code. Opens the envelope
  /// it hands back and checks it is this account's. Returns the step-up ticket (null without two-factor).
  Future<({bool opened, String? ticket})> stepUp(String password, {String? totp}) async {
    final r = await api.post('/me/keys/wrapped', StepUp(_authKey ?? '', totp: totp).body());
    final keys = await p.accountKeys(
      username: _username,
      password: password,
      kdf: r['kdf'] as String? ?? 'argon2id',
      salt: r['kdfSalt'] as String?,
    );
    final opened = _crypto(() => p.openIdentity(wrapKey: keys.wrapKey, encPrivateKey: r['encPrivateKey'] as String));
    return (opened: opened.publicKey == _self.publicKey, ticket: r['stepUpTicket'] as String?);
  }

  Future<void> logout() async {
    await socket?.close();
    socket = null;
    try {
      await api.logout();
    } finally {
      _me = null;
      _authKey = null;
      await secure.delete(SecureKeys.token);
    }
  }

  // ------------------------------------------------------------------------------------------------ realtime

  /// Connects (and keeps reconnecting by conn.js's rules). Server events go through the sync reducers, then to
  /// [onEvent] listeners via [RealtimeSocket.events].
  RealtimeSocket connect() {
    final s = RealtimeSocket(
      base: api.base,
      token: () => api.token,
      tokenChanges: api.tokens,
      connector: connector,
      headers: socketHeaders,
    );
    s.events.listen((e) async {
      if (e is ServerEvent) {
        try {
          await sync.apply(e.name, e.data);
        } catch (err) {
          log.add('${e.name}: $err');
        }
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

  /// A server's key state: open every wrapped key handed to this account whose wrapper's pinned signing key signed
  /// it and whose key check matches (secure.js applyState, the parts that don't need cindrly-keys).
  Future<void> takeKeyState(Map<String, dynamic> st) async {
    final sid = st['serverId'] as String?;
    if (sid == null) return;
    final epoch = st['keyEpoch'];
    if (epoch is num) {
      await (db.update(
        db.servers,
      )..where((t) => t.id.equals(sid))).write(ServersCompanion(keyEpoch: Value(epoch.toInt())));
    }
    final me = _me;
    if (me == null) return;
    for (final k in (st['keys'] as List? ?? const [])) {
      final key = Map<String, dynamic>.from(k as Map);
      final e = (key['epoch'] as num).toInt();
      if (await groupKey(sid, e) != null) continue;
      final wrapper = key['wrapperId'] as String? ?? '';
      final wk = await keysOf(wrapper);
      if (wk?.signPublicKey == null) {
        log.add('$sid@$e: no signing key for wrapper $wrapper');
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
          log.add('$sid@$e: key check failed');
          continue;
        }
        await db
            .into(db.groupKeys)
            .insertOnConflictUpdate(GroupKeysCompanion.insert(serverId: sid, epoch: e, raw: u.raw, wrapperId: wrapper));
        log.add('$sid@$e: ${u.format} key from $wrapper');
      } catch (err) {
        log.add('$sid@$e: $err');
      }
    }
  }

  Future<Uint8List?> groupKey(String serverId, int epoch) async => (await (db.select(
    db.groupKeys,
  )..where((t) => t.serverId.equals(serverId) & t.epoch.equals(epoch))).getSingleOrNull())?.raw;

  Future<int> keyEpoch(String serverId) async =>
      (await (db.select(db.servers)..where((t) => t.id.equals(serverId))).getSingleOrNull())?.keyEpoch ?? 0;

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

  Future<({String messageId, int epoch})> channelSend(String channelId, String text) async {
    final ch = await (db.select(db.channels)..where((t) => t.id.equals(channelId))).getSingleOrNull();
    if (ch == null) throw AccountError('no_channel', channelId);
    final epoch = await keyEpoch(ch.serverId);
    final raw = await groupKey(ch.serverId, epoch) ?? (throw AccountError('no_key', 'no key for epoch $epoch'));
    final me = _self;
    final payload = p.messagePayload(text: text, atMs: _now.toDouble());
    final ct = _crypto(
      () => p.encryptC2(
        raw: raw,
        channelId: channelId,
        epoch: BigInt.from(epoch),
        authorId: me.id,
        signPkcs8: me.sign,
        payloadJson: payload,
      ),
    );
    final m = await api.post('/channels/$channelId/messages', {'ciphertext': ct, 'epoch': epoch});
    return (messageId: m['id'] as String, epoch: epoch);
  }

  @override
  Future<Opened?> openChannel(Map<String, dynamic> m) async {
    try {
      final ct = m['ciphertext'] as String? ?? '';
      final epoch = p.c2Epoch(text: ct);
      if (epoch == null) return null;
      final raw = await groupKey(m['serverId'] as String? ?? '', epoch.toInt());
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
      return Opened(payload['t'] as String?, 'c2', verified: o.signedBy != null, bound: bound(payload, m));
    } catch (e) {
      log.add('open ${m['id']}: $e');
      return null;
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

  Future<({String messageId, String format})> dmSend(String dmId, String text) async {
    final dm = await (db.select(db.dms)..where((t) => t.id.equals(dmId))).getSingleOrNull();
    if (dm == null) throw AccountError('no_dm', dmId);
    final peerKeys = await keysOf(dm.userId) ?? (throw AccountError('no_keys', dm.userId));
    final pq = await peerPq(dm.userId);
    final me = _self;
    final format = p.dmWriteFormat(peerPqVerified: pq != null, ownPqSeed: me.pqSeed != null, dmSeenPq: dm.seenPq);
    final payload = p.messagePayload(text: text, atMs: _now.toDouble());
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
              payloadJson: payload,
            )
          : p.encryptD2(
              dmId: dmId,
              myId: me.id,
              identityPkcs8: me.identity,
              peerPublicKey: peerKeys.publicKey,
              payloadJson: payload,
            ),
    );
    if (format == 'd3') {
      await (db.update(db.dms)..where((t) => t.id.equals(dmId))).write(const DmsCompanion(seenPq: Value(true)));
    }
    final m = await api.post('/dms/$dmId/messages', {'ciphertext': ct});
    return (messageId: m['id'] as String, format: format);
  }

  @override
  Future<Opened?> openDm(Map<String, dynamic> m) async {
    try {
      final dmId = m['dmId'] as String? ?? '';
      final author = m['authorId'] as String? ?? '';
      final dm = await (db.select(db.dms)..where((t) => t.id.equals(dmId))).getSingleOrNull();
      final peer = dm?.userId ?? author;
      final a = await keysOf(author);
      final pk = await keysOf(peer);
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
      return Opened(payload['t'] as String?, o.format, verified: true, bound: bound(payload, m));
    } catch (e) {
      log.add('open dm ${m['id']}: $e');
      return null;
    }
  }

  Future<void> close() async {
    await socket?.close();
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
