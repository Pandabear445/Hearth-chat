// REST calls to the server's /api, as public/js/api.js and app.js make them: a Bearer token, JSON bodies, the
// server's error replies mapped to ApiError, the robot check (proof of work, solved by the Rust core) with one retry
// when the server asks for a harder one, the device note a sign-in hands back, and step-up bodies (password key plus
// a two-factor code or a step-up ticket).
import 'dart:async';
import 'dart:convert';

import 'api_error.dart';
import 'transport.dart';

/// Solves a robot check: the smallest nonce with SHA-256("salt:nonce") starting with [difficulty] zero bits.
/// The app passes the Rust core's solveCaptcha (cindrly-crypto captcha.rs).
typedef CaptchaSolver = Future<int> Function(String salt, int difficulty);

/// Stores the device note per username (the server hands one back on sign-in; sending it next time skips the
/// "new device" e-mail). The app keeps it in the secure store.
abstract class DeviceNotes {
  Future<String?> read(String username);
  Future<void> write(String username, String note);
}

class MemoryDeviceNotes implements DeviceNotes {
  final _m = <String, String>{};
  @override
  Future<String?> read(String username) async => _m[username.toLowerCase()];
  @override
  Future<void> write(String username, String note) async => _m[username.toLowerCase()] = note;
}

class ApiClient {
  ApiClient(
    Uri base, {
    HttpTransport? transport,
    required this.solveCaptcha,
    DeviceNotes? deviceNotes,
    Map<String, String>? headers,
    this.allowInsecure = false,
  }) : base = _trim(base),
       transport = transport ?? IoTransport(),
       deviceNotes = deviceNotes ?? MemoryDeviceNotes(),
       headers = headers ?? {} {
    requireSecureBase(this.base, allowInsecure: allowInsecure);
  }

  /// Plain http to a host that isn't this machine (a debug build only; see [requireSecureBase]).
  final bool allowInsecure;

  final Uri base;
  final HttpTransport transport;
  final CaptchaSolver solveCaptcha;
  final DeviceNotes deviceNotes;

  /// Sent with every request (the tests set X-Forwarded-For).
  final Map<String, String> headers;

  String? _token;
  final _tokens = StreamController<String?>.broadcast();
  final _signedOut = StreamController<ApiError>.broadcast();

  String? get token => _token;

  /// The session token changed (sign-in, 2FA set-up and password changes hand back a new one). The realtime
  /// connection listens so it reconnects with the new token (conn.js tokenMoved).
  Stream<String?> get tokens => _tokens.stream;

  /// A request came back 401 / signed_out: this device's session is over.
  Stream<ApiError> get signedOut => _signedOut.stream;

  set token(String? t) {
    if (t == _token) return;
    _token = t;
    _tokens.add(t);
  }

  static Uri _trim(Uri u) {
    final s = u.toString();
    return Uri.parse(s.endsWith('/') ? s.substring(0, s.length - 1) : s);
  }

  Uri url(String path) => Uri.parse('$base/api$path');

  Future<Map<String, dynamic>> get(String path) async => _obj(await request('GET', path));
  Future<Map<String, dynamic>> post(String path, [Object? body]) async =>
      _obj(await request('POST', path, body ?? const {}));
  Future<Map<String, dynamic>> patch(String path, Object body) async => _obj(await request('PATCH', path, body));
  Future<Object?> delete(String path) => request('DELETE', path);

  static Map<String, dynamic> _obj(Object? v) => v is Map<String, dynamic> ? v : <String, dynamic>{'value': v};

  /// One request; the decoded JSON reply, or an [ApiError].
  Future<Object?> request(String method, String path, [Object? body]) async {
    final h = <String, String>{...headers, 'accept': 'application/json'};
    if (_token != null) h['authorization'] = 'Bearer $_token';
    HttpReply r;
    try {
      r = await transport.send(method, url(path), h, body == null ? null : jsonEncode(body));
    } on TimeoutException {
      throw ApiError(0, 'The server did not answer.', code: 'network');
    } catch (e) {
      throw ApiError(0, 'Could not reach the server.', code: 'network');
    }
    Object? data;
    if (r.body.isNotEmpty) {
      try {
        data = jsonDecode(r.body);
      } catch (_) {
        data = null;
      }
    }
    if (r.status >= 200 && r.status < 300) return data;
    throw _error(r, data, path);
  }

  ApiError _error(HttpReply r, Object? data, String path) {
    final m = data is Map ? data : const {};
    final retry = int.tryParse(r.headers['retry-after'] ?? '');
    final e = ApiError(
      r.status,
      (m['error'] is String) ? m['error'] as String : 'Request failed (${r.status}).',
      code: m['code'] is String ? m['code'] as String : null,
      retryAfter: retry,
      codeUsed: m['codeUsed'] == true,
      // A 401 from sign-in itself (a wrong password) says nothing about a session.
      authRoute: path.startsWith('/auth/') && path != '/auth/logout',
    );
    if (e.signedOut && _token != null) _signedOut.add(e);
    return e;
  }

  // ------------------------------------------------------------------------------------------------ robot check

  /// GET /captcha and solve it; null when the server has the check off for [purpose].
  Future<Map<String, dynamic>?> captcha(String purpose) async {
    final c = await get('/captcha?purpose=${Uri.encodeQueryComponent(purpose)}');
    if (c['required'] != true) return null;
    final nonce = await solveCaptcha(c['salt'] as String, (c['difficulty'] as num).toInt());
    return {'salt': c['salt'], 'difficulty': c['difficulty'], 'expires': c['expires'], 'sig': c['sig'], 'nonce': nonce};
  }

  /// app.js harderOnce: POST with a solved robot check, once more with a new one if the server answers
  /// captcha_harder (it raises the difficulty while it is under attack).
  Future<Map<String, dynamic>> postWithCaptcha(String purpose, String path, Map<String, dynamic> body) async {
    ApiError? last;
    for (var i = 0; i < 2; i++) {
      final b = {...body};
      final c = await captcha(purpose);
      if (c != null) b['captcha'] = c;
      try {
        return await post(path, b);
      } on ApiError catch (e) {
        if (e.code != 'captcha_harder') rethrow;
        last = e;
      }
    }
    throw last!;
  }

  // ----------------------------------------------------------------------------------------------------- sign-in

  /// POST /auth/login with the robot check and the stored device note. [totp] or [backupCode] when two-factor is on
  /// (the first try without one answers need_2fa).
  Future<Map<String, dynamic>> login(String username, String authKey, {String? totp, String? backupCode}) async {
    final body = <String, dynamic>{'username': username, 'authKey': authKey};
    final note = await deviceNotes.read(username);
    if (note != null) body['device'] = note;
    if (totp != null) body['totp'] = totp;
    if (backupCode != null) body['backupCode'] = backupCode;
    final r = await postWithCaptcha('login', '/auth/login', body);
    if (r['device'] is String) await deviceNotes.write(username, r['device'] as String);
    token = r['token'] as String?;
    return r;
  }

  Future<Map<String, dynamic>> register(Map<String, dynamic> body) async {
    final r = await postWithCaptcha('register', '/auth/register', body);
    token = r['token'] as String?;
    return r;
  }

  /// Signs this session out. Always forgets the token, even if the server could not be reached.
  Future<void> logout() async {
    try {
      if (_token != null) await post('/auth/logout');
    } finally {
      token = null;
    }
  }

  /// Takes a rotated token from a reply that carries one (2FA set-up, password change).
  void takeToken(Map<String, dynamic> reply) {
    final t = reply['token'];
    if (t is String && t.isNotEmpty) token = t;
  }

  void close() {
    transport.close();
    _tokens.close();
    _signedOut.close();
  }
}

/// The proof a sensitive change needs (server stepUp): the password's authKey and, with two-factor on, a fresh code
/// or the ticket an earlier step-up handed back (it stands in for one code, once, within 5 minutes).
class StepUp {
  const StepUp(this.authKey, {this.totp, this.ticket});
  final String authKey;
  final String? totp;
  final String? ticket;

  Map<String, dynamic> body([String field = 'authKey']) => {
    field: authKey,
    if (totp != null) 'totp': totp,
    if (ticket != null) 'stepUpTicket': ticket,
  };
}

/// How long to wait before retrying after a refused or failed call: the server's Retry-After when it sent one, else
/// exponential (1 s doubling to [max]) with jitter in [0, 1).
Duration retryDelay(ApiError e, int attempt, double jitter, {Duration max = const Duration(seconds: 60)}) {
  if (e.retryAfter != null) return Duration(seconds: e.retryAfter!);
  final base = 1000 * (1 << attempt.clamp(0, 16));
  final ms = (base * (0.5 + jitter.clamp(0.0, 1.0) * 0.5)).round();
  return Duration(milliseconds: ms.clamp(0, max.inMilliseconds));
}
