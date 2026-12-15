// cindrly headless: the native app's protocol core (apps/app/lib/core: REST, Socket.IO, sync, the SQLCipher store,
// the Rust core through the same generated bridge) as a command-line test client, no Flutter UI.
//
//   dart run bin/headless.dart --server http://127.0.0.1:PORT [--forwarded-for 198.18.1.1] [--lib libcindrly_ffi.so]
//
// The same JSON-lines protocol and command set as the Rust test bot (apps/core/crates/cindrly-bot), so one driver
// (apps/tools/interop) runs both: one command per line on stdin, one reply per line on stdout.
//   {"id": 1, "cmd": "register", "username": "u", "password": "p"}  ->  {"id": 1, "ok": true, "userId": "..."}
//   on failure                                                      ->  {"id": 1, "ok": false, "code": "...", "error": "..."}
// The Rust library: --lib, else $CINDRLY_FFI_LIB, else apps/core/target/release/libcindrly_ffi.so.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cindrly/core/account/account.dart';
import 'package:cindrly/core/api/api_client.dart';
import 'package:cindrly/core/crypto/rust_core.dart';
import 'package:cindrly/core/realtime/socket.dart';
import 'package:cindrly/core/store/database.dart';
import 'package:cindrly/core/store/secure_store.dart';
import 'package:cindrly/src/rust/api/proto.dart' as p;
import 'package:cindrly_headless/totp.dart';

class Headless {
  Headless(this.server, this.headers);
  final Uri server;
  final Map<String, String> headers;

  late Account account;
  final totp = <String, TotpSource>{};
  final inbox = <ServerEvent>[];
  var connects = 0;
  final drops = <String>[];
  String? signedOut;
  StreamSubscription<RealtimeEvent>? _sub;
  final _changed = StreamController<void>.broadcast();

  /// A fresh account on this "device": its own SecureStore, and a database keyed from it (SQLCipher, as the app's
  /// file one; in memory here).
  Future<Account> _newAccount() async {
    final secure = InMemorySecureStore();
    return Account(
      api: ApiClient(server, solveCaptcha: rustCaptchaSolver, headers: headers),
      db: CindrlyDatabase.memory(await secure.databaseKey()),
      secure: secure,
      socketHeaders: headers,
    );
  }

  Future<void> init() async => account = await _newAccount();

  /// What Sync stored for a message (the reducers' result, not the raw event): conversation, body, format and
  /// whether it was trusted (verified and bound).
  Future<Map<String, dynamic>?> _stored(String conversationId, String? text) async {
    final db = account.db;
    final rows = await (db.select(db.messages)..where((t) => t.conversationId.equals(conversationId))).get();
    for (final m in rows) {
      if (m.body == null || (text != null && m.body != text)) continue;
      return {
        'text': m.body,
        'format': m.format,
        // (The database keeps "trusted": the signature or pinned key checked out AND the binding matched.)
        'verified': m.verified,
        'bound': m.verified,
        'authorId': m.authorId,
        'messageId': m.id,
        'epoch': m.epoch,
      };
    }
    return null;
  }

  Future<String> _code(String username, String? given) async {
    if (given != 'auto') return given!;
    final s = totp[username.toLowerCase()];
    if (s == null) throw AccountError('no_secret', 'two-factor was not set up by this client');
    return s.next();
  }

  /// Waits until [done] returns a value, re-checking whenever an event arrives (and every 200 ms).
  Future<T> _until<T>(FutureOr<T?> Function() done, int timeoutMs, String what) async {
    final until = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (true) {
      final v = await done();
      if (v != null) return v;
      if (signedOut != null) throw AccountError('signed_out', signedOut!);
      final left = until.difference(DateTime.now());
      if (left <= Duration.zero) throw AccountError('timeout', what);
      await Future.any([
        _changed.stream.first,
        Future<void>.delayed(left < const Duration(milliseconds: 200) ? left : const Duration(milliseconds: 200)),
      ]);
    }
  }

  Future<Map<String, dynamic>> run(Map<String, dynamic> c) async {
    String s(String k) => c[k] as String? ?? '';
    String? opt(String k) => c[k] as String?;
    final timeout = (c['timeoutMs'] as num?)?.toInt() ?? 30000;
    switch (c['cmd']) {
      case 'register':
        return {'userId': await account.register(s('username'), s('password'))};
      case 'register_legacy':
        // An account as made before Argon2id and before the post-quantum key (PBKDF2 keys salted with the username,
        // an envelope with no ML-KEM seed), left without its own keys; with twoFactor, two-factor is turned on first.
        // The driver marks it kdf = 'pbkdf2' in the database.
        final keys = await p.accountKeys(username: s('username'), password: s('password'), kdf: 'pbkdf2');
        final id = p.createLegacyIdentity(wrapKey: keys.wrapKey);
        final r = await account.api.register({
          'username': s('username'),
          'authKey': keys.authKey,
          'kdfSalt': p.newKdfSalt(),
          'publicKey': id.publicKey,
          'encPrivateKey': id.encPrivateKey,
          'code': '',
          'acceptTos': 1,
        });
        String? secret;
        if (c['twoFactor'] == true) {
          final setup = await account.api.post('/me/2fa/setup', {'authKey': keys.authKey});
          secret = (setup['secret'] as String).replaceAll(RegExp(r'\s'), '');
          final src = TotpSource(secret);
          totp[s('username').toLowerCase()] = src;
          account.api.takeToken(await account.api.post('/me/2fa/enable', {'code': await src.next()}));
        }
        await account.api.logout();
        return {'userId': (r['user'] as Map)['id'], 'secret': ?secret};
      case 'login':
        final code = opt('totp') == null ? null : await _code(s('username'), opt('totp'));
        final r = await account.login(s('username'), s('password'), totp: code);
        return {'userId': r.userId, 'kdf': r.kdf, 'upgraded': r.upgraded};
      case 'logout':
        await _sub?.cancel();
        _sub = null;
        await account.logout();
        // What logout left behind: no rows, and no secret but the database's own key.
        var rows = 0;
        for (final t in account.db.allTables) {
          rows += (await account.db.select(t).get()).length;
        }
        final secrets = (account.secure as InMemorySecureStore).keys.where((k) => k != SecureKeys.databaseKey).toList();
        // A fresh store and database per sign-in, as on another device.
        final old = account;
        account = await _newAccount();
        await old.db.close();
        return {'rowsLeft': rows, 'secretsLeft': secrets};
      case 'enable_2fa':
        final r = await account.enable2fa(s('password'), (secret) {
          final src = TotpSource(secret);
          totp[account.username.toLowerCase()] = src;
          return src.next();
        });
        return {'secret': r.secret, 'backupCodes': r.backupCodes};
      case 'step_up':
        final code = opt('totp') == null ? null : await _code(account.username, opt('totp'));
        final r = await account.stepUp(s('password'), totp: code);
        return {'opened': r.opened, 'ticket': r.ticket != null};
      case 'connect':
        await _sub?.cancel();
        final sock = account.connect();
        _sub = sock.events.listen((e) {
          switch (e) {
            case Connected():
              connects++;
            case Dropped(:final reason):
              drops.add(reason);
            case Refused(:final message):
              drops.add('refused: $message');
            case SignedOut(:final reason):
              signedOut = reason;
            case ServerEvent():
              inbox.add(e);
          }
          _changed.add(null);
        });
        final before = connects;
        await _until(() => connects > before ? true : null, timeout, 'no connection');
        return {'connected': true};
      case 'join':
        final r = await account.join(s('code'));
        return {'serverId': r.serverId, 'channelId': r.channelId};
      case 'wait_key':
        final e = await _until(
          () async {
            final e = await account.keyEpoch(s('serverId'));
            return e > 0 && await account.groupKey(s('serverId'), e) != null ? e : null;
          },
          timeout,
          'no key for ${s('serverId')}: ${account.log.join('; ')}',
        );
        return {'epoch': e};
      case 'channel_send':
        final r = await account.channelSend(s('channelId'), s('text'));
        return {'messageId': r.messageId, 'epoch': r.epoch};
      case 'wait_channel':
        // What the reducers stored (Sync over the live events), not a fresh open of the raw event.
        return _until(
          () => _stored(s('channelId'), opt('text')),
          timeout,
          'no such channel message stored: ${account.log.join('; ')}',
        );
      case 'dm_open':
        return {'dmId': await account.dmOpen(s('userId'))};
      case 'dm_send':
        final r = await account.dmSend(s('dmId'), s('text'));
        return {'messageId': r.messageId, 'format': r.format};
      case 'wait_dm':
        return _until(() => _stored(s('dmId'), opt('text')), timeout, 'no such DM stored: ${account.log.join('; ')}');
      case 'db_user':
        // The user row Sync stored (bootstrap, user:update).
        final u = await (account.db.select(account.db.users)..where((t) => t.id.equals(s('userId')))).getSingleOrNull();
        return {'displayName': u?.displayName, 'username': u?.username};
      case 'revoke_from_elsewhere':
        // "Signed out from another device": a second session of this account (its own sign-in) revokes this one
        // through the server's API (DELETE /me/sessions/:id), which emits session:revoked {reason: 'revoked'}.
        final other = ApiClient(server, solveCaptcha: rustCaptchaSolver, headers: headers);
        try {
          final username = account.username;
          final params = await other.get('/auth/params?username=${Uri.encodeQueryComponent(username)}');
          final keys = await p.accountKeys(
            username: username,
            password: s('password'),
            kdf: params['kdf'] as String? ?? 'argon2id',
            salt: params['salt'] as String?,
          );
          final code = opt('totp') == null ? null : await _code(username, opt('totp'));
          await other.login(username, keys.authKey, totp: code);
          final list = await other.get('/me/sessions');
          var n = 0;
          for (final x in (list['active'] as List? ?? const [])) {
            if (x is Map && x['current'] != true) {
              await other.delete('/me/sessions/${x['id']}');
              n++;
            }
          }
          await other.logout();
          return {'revoked': n};
        } finally {
          other.close();
        }
      case 'emit_ack':
        final sock = account.socket ?? (throw AccountError('not_connected', 'connect first'));
        try {
          return {
            'ack': await sock.emitAck(s('event'), [c['data']], timeout: Duration(milliseconds: timeout)),
          };
        } on TimeoutException {
          throw AccountError('timeout', 'no acknowledgement');
        }
      case 'flood':
        final sock = account.socket ?? (throw AccountError('not_connected', 'connect first'));
        final n = (c['count'] as num?)?.toInt() ?? 400;
        for (var i = 0; i < n; i++) {
          sock.emit('presence:idle', [
            {'idle': false},
          ]);
        }
        return {'sent': n};
      case 'wait_connects':
        final n = (c['count'] as num?)?.toInt() ?? 1;
        await _until(() => connects >= n ? true : null, timeout, '$connects connects, drops: $drops');
        return {'connects': connects, 'drops': drops};
      case 'wait_signed_out':
        try {
          await _until(() => null, timeout, 'still signed in');
        } on AccountError catch (e) {
          if (e.code != 'signed_out') rethrow;
          return {'reason': e.message, 'drops': drops};
        }
        throw AccountError('timeout', 'still signed in');
      case 'summary':
        return {
          'userId': account.userId,
          'connects': connects,
          'drops': drops,
          'log': account.log,
          'unhandled': account.sync.unhandled,
        };
      default:
        throw AccountError('unknown_command', 'unknown command ${c['cmd']}');
    }
  }
}

Future<void> main(List<String> args) async {
  String? arg(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final server = arg('--server');
  if (server == null) {
    stderr.writeln('usage: headless --server http://127.0.0.1:PORT [--forwarded-for IP] [--lib libcindrly_ffi.so]');
    exit(2);
  }
  final here = File.fromUri(Platform.script).parent.path;
  final lib =
      arg('--lib') ?? Platform.environment['CINDRLY_FFI_LIB'] ?? '$here/../../../core/target/release/libcindrly_ffi.so';
  await initRustCore(libraryPath: lib);
  final ip = arg('--forwarded-for');
  final h = Headless(Uri.parse(server), {'x-forwarded-for': ?ip});
  await h.init();

  final lines = stdin.transform(utf8.decoder).transform(const LineSplitter());
  await for (final line in lines) {
    if (line.trim().isEmpty) continue;
    Map<String, dynamic> cmd;
    try {
      cmd = jsonDecode(line) as Map<String, dynamic>;
    } catch (e) {
      stdout.writeln(jsonEncode({'ok': false, 'code': 'bad_json', 'error': '$e'}));
      continue;
    }
    final id = cmd['id'];
    if (cmd['cmd'] == 'quit') {
      stdout.writeln(jsonEncode({'id': id, 'ok': true}));
      break;
    }
    Map<String, dynamic> reply;
    try {
      reply = {...await h.run(cmd), 'id': id, 'ok': true};
    } catch (e) {
      final d = describeError(e);
      reply = {
        'id': id,
        'ok': false,
        'code': d.code,
        'status': d.status,
        'error': d.message,
        'retryAfter': d.retryAfter,
        'codeUsed': d.codeUsed,
      };
    }
    stdout.writeln(jsonEncode(reply));
    await stdout.flush();
  }
  await h.account.close();
  exit(0);
}
