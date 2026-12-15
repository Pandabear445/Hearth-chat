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

  late Account account = _newAccount();
  final totp = <String, TotpSource>{};
  final inbox = <ServerEvent>[];
  var connects = 0;
  final drops = <String>[];
  String? signedOut;
  StreamSubscription<RealtimeEvent>? _sub;
  final _changed = StreamController<void>.broadcast();

  Account _newAccount() => Account(
    api: ApiClient(server, solveCaptcha: rustCaptchaSolver, headers: headers),
    db: CindrlyDatabase.memory(),
    secure: InMemorySecureStore(),
    socketHeaders: headers,
  );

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
        // An account as made before Argon2id (PBKDF2 keys salted with the username), left without its own keys;
        // the driver marks it kdf = 'pbkdf2' in the database.
        final keys = await p.accountKeys(username: s('username'), password: s('password'), kdf: 'pbkdf2');
        final id = p.createIdentity(wrapKey: keys.wrapKey);
        final r = await account.api.register({
          'username': s('username'),
          'authKey': keys.authKey,
          'kdfSalt': p.newKdfSalt(),
          'publicKey': id.publicKey,
          'encPrivateKey': id.encPrivateKey,
          'code': '',
          'acceptTos': 1,
        });
        await account.api.logout();
        return {'userId': (r['user'] as Map)['id']};
      case 'login':
        final code = opt('totp') == null ? null : await _code(s('username'), opt('totp'));
        final r = await account.login(s('username'), s('password'), totp: code);
        return {'userId': r.userId, 'kdf': r.kdf, 'upgraded': r.upgraded};
      case 'logout':
        await _sub?.cancel();
        _sub = null;
        await account.logout();
        // A fresh database per sign-in, as a device that signed out drops its local data.
        final old = account;
        account = _newAccount();
        await old.db.close();
        return {};
      case 'enable_2fa':
        final r = await account.enable2fa((secret) {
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
        return _until(
          () async {
            for (final e in List.of(inbox)) {
              final m = e.data;
              if (e.name != 'message:new' || m is! Map || m['channelId'] != s('channelId')) continue;
              final msg = Map<String, dynamic>.from(m);
              final o = await account.openChannel(msg);
              if (o == null) continue;
              if (opt('text') != null && o.text != opt('text')) continue;
              inbox.remove(e);
              return {
                'text': o.text,
                'verified': o.verified,
                'bound': o.bound,
                'authorId': msg['authorId'],
                'messageId': msg['id'],
                'epoch': msg['epoch'],
              };
            }
            return null;
          },
          timeout,
          'no such channel message',
        );
      case 'dm_open':
        return {'dmId': await account.dmOpen(s('userId'))};
      case 'dm_send':
        final r = await account.dmSend(s('dmId'), s('text'));
        return {'messageId': r.messageId, 'format': r.format};
      case 'wait_dm':
        return _until(
          () async {
            for (final e in List.of(inbox)) {
              final d = e.data;
              if (e.name != 'dm:message' || d is! Map || (d['dm'] as Map?)?['id'] != s('dmId')) continue;
              final msg = Map<String, dynamic>.from(d['message'] as Map);
              final o = await account.openDm(msg);
              if (o == null) continue;
              if (opt('text') != null && o.text != opt('text')) continue;
              inbox.remove(e);
              return {
                'text': o.text,
                'format': o.format,
                'verified': o.verified,
                'bound': o.bound,
                'authorId': msg['authorId'],
                'messageId': msg['id'],
              };
            }
            return null;
          },
          timeout,
          'no such DM',
        );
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
