// The Socket.IO client against a scripted fake server: wire format, binary attachments, acknowledgements, the auth
// handshake, and conn.js's reconnect / sign-out rules (token expiry, re-auth with a rotated token, session:revoked,
// flood and rate-limit backoff).
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cindrly/core/realtime/packet.dart';
import 'package:cindrly/core/realtime/rules.dart';
import 'package:cindrly/core/realtime/socket.dart';
import 'package:flutter_test/flutter_test.dart';

/// One fake WebSocket connection; the test plays the server.
class FakeWs implements WsChannel {
  FakeWs(this.url, this.headers);
  final Uri url;
  final Map<String, String> headers;
  final _in = StreamController<Object>();
  final sent = <Object>[];
  final _sentCtl = StreamController<Object>.broadcast();
  bool closed = false;

  @override
  Stream<Object> get incoming => _in.stream;

  @override
  void add(Object frame) {
    sent.add(frame);
    _sentCtl.add(frame);
  }

  @override
  Future<void> close() async {
    closed = true;
    if (!_in.isClosed) await _in.close();
  }

  void serverSends(Object frame) => _in.add(frame);
  void serverCloses() => _in.close();

  Future<Object> nextSent() => _sentCtl.stream.first;

  /// open, then wait for the client's CONNECT and return its auth.
  Future<Map> handshake({int pingInterval = 10000, int pingTimeout = 8000}) async {
    final next = nextSent();
    serverSends(
      '0${jsonEncode({'sid': 'x', 'upgrades': [], 'pingInterval': pingInterval, 'pingTimeout': pingTimeout, 'maxPayload': 1000000})}',
    );
    final c = await next as String;
    expect(c.startsWith('40'), isTrue, reason: c);
    return jsonDecode(c.substring(2)) as Map;
  }

  void accept() => serverSends('40{"sid":"s1"}');
  void refuse(String m) => serverSends('44${jsonEncode({'message': m})}');
  void event(String name, [Object? data]) => serverSends('42${jsonEncode([name, ?data])}');
}

class Harness {
  Harness() {
    socket = RealtimeSocket(
      base: Uri.parse('https://chat.example:8443/'),
      token: () => token,
      tokenChanges: tokens.stream,
      connector: (url, headers) async {
        final ws = FakeWs(url, headers);
        conns.add(ws);
        newConn.add(ws);
        return ws;
      },
      headers: const {'x-test': '1'},
      sleep: (d) async => sleeps.add(d),
      random: Random(1),
      tokenWait: const Duration(milliseconds: 300),
    );
    socket.events.listen(events.add);
  }

  String? token = 'a' * 64;
  final tokens = StreamController<String?>.broadcast();
  final conns = <FakeWs>[];
  final newConn = StreamController<FakeWs>.broadcast();
  final sleeps = <Duration>[];
  final events = <RealtimeEvent>[];
  late final RealtimeSocket socket;

  Future<FakeWs> start() {
    final f = newConn.stream.first;
    socket.start();
    return f;
  }

  Future<FakeWs> nextConn() => newConn.stream.first;

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));
}

void main() {
  group('packets', () {
    test('event with an ack id round trips', () {
      final e = encodePacket(SioType.event, [
        'message:new',
        {'id': 'm1'},
      ], id: 7);
      expect(e.text, '427["message:new",{"id":"m1"}]');
      expect(e.binaries, isEmpty);
      final p = decodePacket(e.text.substring(1))!;
      expect(p.type, SioType.event);
      expect(p.id, 7);
      expect(p.data, [
        'message:new',
        {'id': 'm1'},
      ]);
    });

    test('binary attachments become placeholders and come back', () {
      final bytes = Uint8List.fromList([1, 2, 3, 250]);
      final e = encodePacket(SioType.event, [
        'upload',
        {'chunk': bytes, 'n': 1},
      ]);
      expect(e.text, '451-["upload",{"chunk":{"_placeholder":true,"num":0},"n":1}]');
      expect(e.binaries.single, bytes);
      final p = decodePacket(e.text.substring(1))!;
      expect(p.type, SioType.binaryEvent);
      expect(p.attachments, 1);
      final data = putBinaries(p.data, e.binaries) as List;
      expect((data[1] as Map)['chunk'], bytes);
    });

    test('namespaces, connect errors and malformed packets', () {
      expect(decodePacket('2/admin,3["x"]')!.id, 3);
      expect((decodePacket('4{"message":"unauthorized"}')!.data as Map)['message'], 'unauthorized');
      expect(decodePacket('0')!.data, isNull);
      expect(decodePacket('9[]'), isNull);
      expect(decodePacket('2[oops'), isNull);
      expect(decodePacket('5x-[]'), isNull);
    });

    test('socket url', () {
      expect(socketUrl(Uri.parse('https://a.b/')).toString(), 'wss://a.b/socket.io/?EIO=4&transport=websocket');
      expect(
        socketUrl(Uri.parse('http://127.0.0.1:47001')).toString(),
        'ws://127.0.0.1:47001/socket.io/?EIO=4&transport=websocket',
      );
    });
  });

  group('rules (conn.js)', () {
    test('backoff: 1 s doubling to 5 s, jitter ±50 %', () {
      expect(backoff(0, 0.5), const Duration(seconds: 1));
      expect(backoff(1, 0.5), const Duration(seconds: 2));
      expect(backoff(2, 0.5), const Duration(seconds: 4));
      expect(backoff(3, 0.5), const Duration(seconds: 5));
      expect(backoff(30, 0.5), const Duration(seconds: 5));
      expect(backoff(0, 0), const Duration(milliseconds: 500));
      expect(backoff(0, 1), const Duration(milliseconds: 1500));
      expect(backoff(9, 1), const Duration(seconds: 5));
    });

    test('only the server signs a device out', () {
      expect(onRevoked('logged_out'), const SignOut('logged_out'));
      expect(onRevoked('password_changed'), const SignOut('password_changed'));
      expect(onRevoked('expired'), const SignOut('expired'));
      expect(onRevoked('token_rotated'), const AwaitToken());
      expect(onConnectError('unauthorized'), const AwaitToken());
      for (final m in ['maintenance', 'too_many_connections', 'rate_limited', 'xyz']) {
        expect(onConnectError(m), const Reconnect(Duration(seconds: 10)));
      }
    });

    test('drops: 2 s after the server drops us, 10 s after a flood, backoff otherwise', () {
      expect(
        onDisconnect('io server disconnect', flooded: false, attempt: 3, jitter: 0.5),
        const Reconnect(Duration(seconds: 2)),
      );
      expect(
        onDisconnect('io server disconnect', flooded: true, attempt: 0, jitter: 0.5),
        const Reconnect(Duration(seconds: 10)),
      );
      expect(
        onDisconnect('ping timeout', flooded: false, attempt: 1, jitter: 0.5),
        const Reconnect(Duration(seconds: 2)),
      );
      expect(
        onDisconnect('transport close', flooded: true, attempt: 0, jitter: 0.5),
        const Reconnect(Duration(seconds: 1)),
      );
    });

    test('a rotated token resumes; an expired one (no new token) signs out', () {
      expect(afterTokenWait('old', 'new', 'token_rotated'), const Reconnect(Duration.zero));
      expect(afterTokenWait('old', 'old', 'unauthorized'), const SignOut('unauthorized'));
      expect(afterTokenWait('old', null, 'unauthorized'), const SignOut('unauthorized'));
      expect(afterTokenWait('old', '', 'token_rotated'), const SignOut('token_rotated'));
    });
  });

  group('socket', () {
    test('handshake sends the token in auth, answers pings, delivers events and acks', () async {
      final h = Harness();
      final ws = await h.start();
      expect(ws.url.toString(), 'wss://chat.example:8443/socket.io/?EIO=4&transport=websocket');
      expect(ws.headers['x-test'], '1');
      expect(await ws.handshake(), {'token': 'a' * 64});
      ws.accept();
      await h.settle();
      expect(h.events.whereType<Connected>(), hasLength(1));

      ws.serverSends('2');
      await h.settle();
      expect(ws.sent.last, '3');

      ws.event('message:new', {'id': 'm1'});
      // A binary event in two frames.
      ws.serverSends('451-["file",{"b":{"_placeholder":true,"num":0}}]');
      ws.serverSends(Uint8List.fromList([9, 8]));
      await h.settle();
      final got = h.events.whereType<ServerEvent>().toList();
      expect(got.map((e) => e.name), ['message:new', 'file']);
      expect((got[1].data as Map)['b'], [9, 8]);

      final ack = h.socket.emitAck('typing', [
        {'channelId': 'c1'},
      ]);
      await h.settle();
      expect(ws.sent.last, '421["typing",{"channelId":"c1"}]');
      ws.serverSends('431[{"ok":true}]');
      expect(await ack, [
        {'ok': true},
      ]);
      await h.socket.close();
      expect(ws.sent.last, '41');
    });

    test('emits made while offline go out after (re)connecting', () async {
      final h = Harness();
      h.socket.emit('presence:idle', [
        {'idle': true},
      ]);
      final ws = await h.start();
      await ws.handshake();
      expect(ws.sent.where((f) => f is String && f.startsWith('42')), isEmpty);
      ws.accept();
      await h.settle();
      expect(ws.sent.last, '42["presence:idle",{"idle":true}]');
      await h.socket.close();
    });

    test('offline: typing is dropped, the buffer is capped oldest first, a timed-out ack is never sent late', () async {
      final h = Harness();
      h.socket.emit('typing', [
        {'channelId': 'c1'},
      ]);
      expect(h.socket.buffered, 0);
      // An ack that times out while offline leaves the buffer: the caller saw it fail and may retry.
      await expectLater(
        h.socket.emitAck('message:send', ['late'], timeout: const Duration(milliseconds: 5)),
        throwsA(isA<TimeoutException>()),
      );
      expect(h.socket.buffered, 0);
      // The oldest goes first when full, and its ack fails rather than hanging.
      final first = h.socket.emitAck('first', [], timeout: const Duration(seconds: 30));
      final firstErr = expectLater(first, throwsA(isA<StateError>()));
      for (var i = 0; i < maxSendBuffer; i++) {
        h.socket.emit('n', [i]);
      }
      expect(h.socket.buffered, maxSendBuffer);
      await firstErr;
      final ws = await h.start();
      await ws.handshake();
      ws.accept();
      await h.settle();
      final out = ws.sent.whereType<String>().where((f) => f.startsWith('42')).toList();
      expect(out, hasLength(maxSendBuffer));
      expect(out.first, '42["n",0]');
      expect(out.last, '42["n",${maxSendBuffer - 1}]');
      expect(out.any((f) => f.contains('late') || f.contains('typing') || f.contains('first')), isFalse);
      // Connected, typing goes out.
      h.socket.emit('typing', [
        {'channelId': 'c1'},
      ]);
      expect(ws.sent.last, '42["typing",{"channelId":"c1"}]');
      await h.socket.close();
    });

    test('session:revoked signs out (no reconnect)', () async {
      final h = Harness();
      final ws = await h.start();
      await ws.handshake();
      ws.accept();
      ws.event('session:revoked', {'reason': 'password_changed'});
      await h.settle();
      expect(h.events.whereType<SignedOut>().single.reason, 'password_changed');
      expect(h.conns, hasLength(1));
      expect(ws.closed, isTrue);
    });

    test('token_rotated: reconnects with the new token, signs nobody out', () async {
      final h = Harness();
      final ws = await h.start();
      await ws.handshake();
      ws.accept();
      final next = h.nextConn();
      ws.event('session:revoked', {'reason': 'token_rotated'});
      await h.settle();
      h.token = 'b' * 64;
      h.tokens.add(h.token);
      final ws2 = await next;
      expect(await ws2.handshake(), {'token': 'b' * 64});
      ws2.accept();
      await h.settle();
      expect(h.events.whereType<SignedOut>(), isEmpty);
      expect(h.events.whereType<Connected>(), hasLength(2));
      await h.socket.close();
    });

    test('expired token: unauthorized and no new token within the wait signs out', () async {
      final h = Harness();
      final ws = await h.start();
      await ws.handshake();
      ws.refuse('unauthorized');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(h.events.whereType<Refused>().single.message, 'unauthorized');
      expect(h.events.whereType<SignedOut>().single.reason, 'unauthorized');
      expect(h.conns, hasLength(1));
    });

    test('unauthorized, then the app signs in again: socket re-auths with the new token', () async {
      final h = Harness();
      final ws = await h.start();
      await ws.handshake();
      final next = h.nextConn();
      ws.refuse('unauthorized');
      await h.settle();
      h.token = 'c' * 64;
      final ws2 = await next;
      expect(await ws2.handshake(), {'token': 'c' * 64});
      ws2.accept();
      await h.settle();
      expect(h.events.whereType<SignedOut>(), isEmpty);
      await h.socket.close();
    });

    test('rate_limited / maintenance refusals retry after 10 s', () async {
      final h = Harness();
      final ws = await h.start();
      await ws.handshake();
      var next = h.nextConn();
      ws.refuse('rate_limited');
      final ws2 = await next;
      expect(h.sleeps, [const Duration(seconds: 10)]);
      await ws2.handshake();
      next = h.nextConn();
      ws2.refuse('maintenance');
      await next;
      expect(h.sleeps, [const Duration(seconds: 10), const Duration(seconds: 10)]);
      await h.socket.close();
    });

    test('server drop after flood waits 10 s, plain server drop 2 s, lost connection backs off', () async {
      final h = Harness();
      final ws = await h.start();
      await ws.handshake();
      ws.accept();
      var next = h.nextConn();
      ws.event('flood');
      ws.serverSends('41');
      final ws2 = await next;
      expect(h.sleeps.last, const Duration(seconds: 10));
      expect(h.events.whereType<Dropped>().last.reason, 'io server disconnect');

      await ws2.handshake();
      ws2.accept();
      next = h.nextConn();
      ws2.serverSends('41');
      final ws3 = await next;
      expect(h.sleeps.last, const Duration(seconds: 2));

      // Never connects: transport closes three times in a row -> 1 s, 2 s, 4 s (±50 %).
      for (var i = 0; i < 3; i++) {
        next = h.nextConn();
        (i == 0 ? ws3 : h.conns.last).serverCloses();
        await next;
      }
      final backs = h.sleeps.sublist(2).map((d) => d.inMilliseconds).toList();
      expect(backs[0], inInclusiveRange(500, 1500));
      expect(backs[1], inInclusiveRange(1000, 3000));
      expect(backs[2], inInclusiveRange(2000, 5000));
      expect(h.events.whereType<Dropped>().skip(2).map((e) => e.reason).toSet(), {'transport close'});
      await h.socket.close();
    });

    test('ping timeout when the server goes quiet', () async {
      final h = Harness();
      final ws = await h.start();
      final next = h.nextConn();
      await ws.handshake(pingInterval: 30, pingTimeout: 20);
      ws.accept();
      await next;
      expect(h.events.whereType<Dropped>().single.reason, 'ping timeout');
      await h.socket.close();
    });

    test('close stops reconnecting', () async {
      final h = Harness();
      final ws = await h.start();
      await ws.handshake();
      ws.accept();
      await h.settle();
      await h.socket.close();
      await h.settle();
      expect(h.conns, hasLength(1));
      expect(ws.closed, isTrue);
    });
  });
}
