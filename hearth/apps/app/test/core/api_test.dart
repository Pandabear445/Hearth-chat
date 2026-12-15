// ApiClient against a scripted transport: the Bearer token, error mapping, the robot check (with the one retry on
// captcha_harder), the device note, step-up bodies, signed-out detection and retry delays.
import 'dart:convert';

import 'package:cindrly/core/api/api_client.dart';
import 'package:cindrly/core/api/api_error.dart';
import 'package:cindrly/core/api/transport.dart';
import 'package:flutter_test/flutter_test.dart';

class Req {
  Req(this.method, this.url, this.headers, this.body);
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final Map<String, dynamic>? body;
}

class FakeTransport implements HttpTransport {
  final reqs = <Req>[];
  final replies = <HttpReply Function(Req)>[];

  @override
  Future<HttpReply> send(String method, Uri url, Map<String, String> headers, String? body) async {
    final r = Req(method, url, headers, body == null ? null : jsonDecode(body) as Map<String, dynamic>);
    reqs.add(r);
    if (replies.isEmpty) throw StateError('no reply scripted for $method $url');
    return replies.removeAt(0)(r);
  }

  void reply(int status, Object body, [Map<String, String> headers = const {}]) =>
      replies.add((_) => HttpReply(status, jsonEncode(body), headers));

  @override
  void close() {}
}

void main() {
  late FakeTransport t;
  late ApiClient api;
  final solved = <(String, int)>[];

  setUp(() {
    t = FakeTransport();
    solved.clear();
    api = ApiClient(
      Uri.parse('https://chat.example/'),
      transport: t,
      solveCaptcha: (salt, d) async {
        solved.add((salt, d));
        return 4242;
      },
      headers: {'x-forwarded-for': '198.18.0.1'},
    );
  });

  test('requests go to /api with the Bearer token and the extra headers', () async {
    t.reply(200, {'ok': true});
    api.token = 'f' * 64;
    expect(await api.get('/bootstrap'), {'ok': true});
    final r = t.reqs.single;
    expect(r.url.toString(), 'https://chat.example/api/bootstrap');
    expect(r.headers['authorization'], 'Bearer ${'f' * 64}');
    expect(r.headers['x-forwarded-for'], '198.18.0.1');
  });

  test('errors map to ApiError with code, Retry-After and codeUsed', () async {
    t.reply(429, {'error': 'Too many attempts.', 'code': 'rate_limited'}, {'retry-after': '42'});
    final e = await api.post('/x').then<ApiError?>((_) => null, onError: (Object e) => e as ApiError);
    expect(e!.status, 429);
    expect(e.code, 'rate_limited');
    expect(e.retryAfter, 42);
    expect(e.kind, ApiErrorKind.rateLimited);

    t.reply(401, {'error': 'The code is not right.', 'code': 'bad_2fa', 'codeUsed': true});
    final e2 = await api.post('/x').then<ApiError?>((_) => null, onError: (Object e) => e as ApiError);
    expect(e2!.codeUsed, isTrue);
    expect(e2.kind, ApiErrorKind.twoFactor);

    expect(ApiError.classify(503, 'maintenance'), ApiErrorKind.maintenance);
    expect(ApiError.classify(403, 'suspended'), ApiErrorKind.blocked);
    expect(ApiError.classify(400, null), ApiErrorKind.refused);
    expect(ApiError.classify(502, null), ApiErrorKind.server);
    expect(ApiError.classify(0, null), ApiErrorKind.network);
    expect(ApiError.classify(401, 'need_2fa'), ApiErrorKind.twoFactor);
  });

  test('a 401 from a sign-in route is a wrong password, not a lost session', () async {
    api.token = 'a' * 64;
    final out = <ApiError>[];
    final sub = api.signedOut.listen(out.add);
    t.reply(401, {'error': 'Wrong username or password.'});
    final e = await api
        .post('/auth/login', {'username': 'a'})
        .then<ApiError?>((_) => null, onError: (Object e) => e as ApiError);
    expect(e!.kind, ApiErrorKind.password);
    expect(e.signedOut, isFalse);
    t.reply(401, {'error': 'Not signed in.'});
    final e2 = await api.get('/me').then<ApiError?>((_) => null, onError: (Object e) => e as ApiError);
    expect(e2!.kind, ApiErrorKind.signedOut);
    // Logging out is not a sign-in: a 401 there means the session was already gone.
    expect(ApiError.classify(401, null), ApiErrorKind.signedOut);
    expect(ApiError.classify(401, null, authRoute: true), ApiErrorKind.password);
    await Future<void>.delayed(Duration.zero);
    expect(out, hasLength(1));
    await sub.cancel();
  });

  test('cleartext servers are refused unless loopback or explicitly allowed', () {
    for (final ok in [
      'https://chat.example/',
      'wss://chat.example/',
      'http://localhost:47001/',
      'http://127.0.0.1:1/',
    ]) {
      expect(() => requireSecureBase(Uri.parse(ok)), returnsNormally, reason: ok);
    }
    for (final bad in ['http://chat.example/', 'ws://10.0.0.2/', 'http://127.evil.example/', 'ftp://chat.example/']) {
      expect(() => requireSecureBase(Uri.parse(bad)), throwsArgumentError, reason: bad);
    }
    expect(() => requireSecureBase(Uri.parse('http://chat.example/'), allowInsecure: true), returnsNormally);
    expect(
      () => ApiClient(Uri.parse('http://chat.example/'), transport: t, solveCaptcha: (_, _) async => 0),
      throwsArgumentError,
    );
  });

  test('no answer is a network error', () async {
    t.replies.add((_) => throw const SocketExceptionLike());
    await expectLater(api.get('/x'), throwsA(isA<ApiError>().having((e) => e.kind, 'kind', ApiErrorKind.network)));
  });

  test('an expired session (401 signed_out) is announced once per request', () async {
    api.token = 'a' * 64;
    final out = <ApiError>[];
    final sub = api.signedOut.listen(out.add);
    t.reply(401, {'error': 'Not signed in.', 'code': 'signed_out'});
    await expectLater(api.get('/bootstrap'), throwsA(isA<ApiError>()));
    await Future<void>.delayed(Duration.zero);
    expect(out.single.signedOut, isTrue);
    await sub.cancel();
  });

  test('sign-in solves the robot check, sends the device note, keeps the token and the new note', () async {
    await api.deviceNotes.write('Alice', 'note-1');
    t.reply(200, {'required': true, 'salt': 'ab' * 16, 'difficulty': 18, 'expires': 1, 'sig': 'sig'});
    t.reply(200, {
      'token': 't' * 64,
      'user': {'id': 'u1'},
      'encPrivateKey': 'e',
      'device': 'note-2',
    });
    final rotated = <String?>[];
    final sub = api.tokens.listen(rotated.add);
    await api.login('alice', 'k' * 64, totp: '123456');
    expect(t.reqs[0].url.toString(), 'https://chat.example/api/captcha?purpose=login');
    final body = t.reqs[1].body!;
    expect(body['captcha'], {'salt': 'ab' * 16, 'difficulty': 18, 'expires': 1, 'sig': 'sig', 'nonce': 4242});
    expect(body['device'], 'note-1');
    expect(body['totp'], '123456');
    expect(solved, [('ab' * 16, 18)]);
    expect(api.token, 't' * 64);
    expect(await api.deviceNotes.read('ALICE'), 'note-2');
    await Future<void>.delayed(Duration.zero);
    expect(rotated, ['t' * 64]);
    await sub.cancel();
  });

  test('captcha_harder: one more try with a new puzzle, then give up', () async {
    t.reply(200, {'required': true, 'salt': '01' * 16, 'difficulty': 18, 'expires': 1, 'sig': 's'});
    t.reply(400, {'error': 'harder', 'code': 'captcha_harder'});
    t.reply(200, {'required': true, 'salt': '02' * 16, 'difficulty': 20, 'expires': 1, 'sig': 's'});
    t.reply(200, {'token': 'x' * 64});
    await api.register({'username': 'bob'});
    expect(solved.map((s) => s.$2), [18, 20]);

    t.reply(200, {'required': false});
    t.reply(400, {'error': 'harder', 'code': 'captcha_harder'});
    t.reply(200, {'required': false});
    t.reply(400, {'error': 'harder', 'code': 'captcha_harder'});
    await expectLater(api.register({'username': 'bob'}), throwsA(isA<ApiError>()));
  });

  test('captcha off: no solving, no captcha field', () async {
    t.reply(200, {'required': false});
    t.reply(200, {'token': 'x' * 64});
    await api.login('a', 'k');
    expect(t.reqs[1].body!.containsKey('captcha'), isFalse);
    expect(solved, isEmpty);
  });

  test('logout forgets the token even when the server is unreachable', () async {
    api.token = 'a' * 64;
    t.replies.add((_) => throw const SocketExceptionLike());
    await expectLater(api.logout(), throwsA(isA<ApiError>()));
    expect(api.token, isNull);
  });

  test('step-up bodies', () {
    expect(const StepUp('k').body(), {'authKey': 'k'});
    expect(const StepUp('k', totp: '123456').body(), {'authKey': 'k', 'totp': '123456'});
    expect(const StepUp('k', ticket: 'tk').body('oldAuthKey'), {'oldAuthKey': 'k', 'stepUpTicket': 'tk'});
  });

  test('retry delays: Retry-After wins, else exponential with jitter, capped', () {
    expect(retryDelay(ApiError(429, 'x', retryAfter: 7), 5, 0.3), const Duration(seconds: 7));
    final e = ApiError(0, 'x');
    expect(retryDelay(e, 0, 1), const Duration(seconds: 1));
    expect(retryDelay(e, 0, 0), const Duration(milliseconds: 500));
    expect(retryDelay(e, 3, 1), const Duration(seconds: 8));
    expect(retryDelay(e, 20, 1), const Duration(seconds: 60));
  });
}

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}
