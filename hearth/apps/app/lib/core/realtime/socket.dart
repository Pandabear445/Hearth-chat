// The realtime connection: our own Socket.IO v4 client over dart:io's WebSocket (docs/native-design/
// socketio-decision.md says why not the socket_io_client package), with the token in the handshake's auth, the
// server's ping deadline, binary attachments, acknowledgements, and conn.js's reconnect and sign-out rules
// (rules.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../api/transport.dart' show requireSecureBase;
import 'packet.dart';
import 'rules.dart';

/// What the connection reports.
sealed class RealtimeEvent {
  const RealtimeEvent();
}

class Connected extends RealtimeEvent {
  const Connected();
}

/// The server refused the connection: 'unauthorized', 'maintenance', 'too_many_connections', 'rate_limited'.
class Refused extends RealtimeEvent {
  const Refused(this.message);
  final String message;
}

/// An event from the server.
class ServerEvent extends RealtimeEvent {
  const ServerEvent(this.name, this.args);
  final String name;
  final List<Object?> args;
  Object? get data => args.isEmpty ? null : args.first;
}

/// The connection closed: 'io server disconnect', 'transport close', 'transport error' or 'ping timeout'.
class Dropped extends RealtimeEvent {
  const Dropped(this.reason, this.next);
  final String reason;
  final Next next;
}

/// The rules say this device is signed out. The connection stops; the app drops the session.
class SignedOut extends RealtimeEvent {
  const SignedOut(this.reason);
  final String reason;
}

/// A WebSocket, reduced to what the client needs (tests pass a fake).
abstract class WsChannel {
  Stream<Object> get incoming; // String or List<int>
  void add(Object frame);
  Future<void> close();
}

typedef WsConnector = Future<WsChannel> Function(Uri url, Map<String, String> headers);

class _IoWs implements WsChannel {
  _IoWs(this.ws);
  final WebSocket ws;
  @override
  Stream<Object> get incoming => ws.cast<Object>();
  @override
  void add(Object frame) => ws.add(frame);
  @override
  Future<void> close() => ws.close();
}

/// dart:io WebSocket. [client] can carry certificate pinning (the same HttpClient set-up as REST).
WsConnector ioConnector({HttpClient? client}) =>
    (url, headers) async => _IoWs(await WebSocket.connect(url.toString(), headers: headers, customClient: client));

Uri socketUrl(Uri base) {
  final s = base.toString().replaceAll(RegExp(r'/+$'), '');
  final ws = s.startsWith('https://') ? 'wss://${s.substring(8)}' : s.replaceFirst('http://', 'ws://');
  return Uri.parse('$ws/socket.io/?EIO=4&transport=websocket');
}

class _Ended {
  _Ended.closed() : kind = 'closed', reason = '', flooded = false, wasUp = false;
  _Ended.refused(this.reason) : kind = 'refused', flooded = false, wasUp = false;
  _Ended.revoked(this.reason) : kind = 'revoked', flooded = false, wasUp = true;
  _Ended.down(this.reason, this.flooded, this.wasUp) : kind = 'down';
  final String kind;
  final String reason;
  final bool flooded;
  final bool wasUp;
}

/// An emit waiting for the connection, with its acknowledgement id (if it asked for one).
class _Buffered {
  _Buffered(this.ack, this.packet);
  final int? ack;
  final Encoded packet;
}

/// Events that only mean something now (typing): never queued while disconnected. Presence is state (idle / back)
/// and is queued like everything else, as socket.io-client does for the web.
bool volatileEvent(String name) => name == 'typing';

/// How many emits wait for the connection at most; the oldest go first.
const maxSendBuffer = 200;

class RealtimeSocket {
  RealtimeSocket({
    required Uri base,
    required this.token,
    this.tokenChanges,
    WsConnector? connector,
    this.headers = const {},
    Future<void> Function(Duration)? sleep,
    Random? random,
    this.tokenWait = const Duration(seconds: 15),
    this.reconnect = true,
    bool allowInsecure = false,
  }) : url = socketUrl(base),
       connector = connector ?? ioConnector(),
       _sleep = sleep ?? Future<void>.delayed,
       _random = random ?? Random() {
    requireSecureBase(base, allowInsecure: allowInsecure);
  }

  final Uri url;

  /// The current session token (read at every (re)connect).
  final String? Function() token;

  /// Fires when the token changes (ApiClient.tokens): ends a wait for a rotated token at once.
  final Stream<String?>? tokenChanges;
  final WsConnector connector;
  final Map<String, String> headers;
  final Duration tokenWait;
  final bool reconnect;
  final Future<void> Function(Duration) _sleep;
  final Random _random;

  final _events = StreamController<RealtimeEvent>.broadcast();
  Stream<RealtimeEvent> get events => _events.stream;

  bool _closed = false;
  bool _running = false;
  bool _up = false;
  WsChannel? _ws;
  Completer<_Ended>? _end;
  Completer<void>? _wake;
  final _sendBuffer = <_Buffered>[];

  /// Emits waiting for the connection (tests read it).
  int get buffered => _sendBuffer.length;
  final _acks = <int, Completer<List<Object?>>>{};
  var _nextId = 0;

  bool get connected => _up;

  /// Starts connecting (and reconnecting by the rules) until [close] or a sign-out.
  void start() {
    if (_running || _closed) return;
    _running = true;
    unawaited(_loop());
  }

  /// Sends now, or once connected. Typing is dropped while disconnected (stale by then).
  void emit(String name, [List<Object?> args = const []]) {
    if (!_up && volatileEvent(name)) return;
    _send(encodePacket(SioType.event, [name, ...args]));
  }

  /// Emits and waits for the server's acknowledgement (its callback's arguments).
  Future<List<Object?>> emitAck(String name, List<Object?> args, {Duration timeout = const Duration(seconds: 10)}) {
    final id = ++_nextId;
    final c = Completer<List<Object?>>();
    _acks[id] = c;
    _send(encodePacket(SioType.event, [name, ...args], id: id), ack: id);
    return c.future.timeout(
      timeout,
      onTimeout: () {
        _acks.remove(id);
        // The caller saw it fail (and may try again): never sent late (socket.io-client drops it from its buffer).
        _sendBuffer.removeWhere((b) => b.ack == id);
        throw TimeoutException('no acknowledgement for $name');
      },
    );
  }

  void _send(Encoded e, {int? ack}) {
    if (_up && _ws != null) {
      _write(e);
    } else {
      if (_sendBuffer.length >= maxSendBuffer) {
        final dropped = _sendBuffer.removeAt(0);
        final c = dropped.ack == null ? null : _acks.remove(dropped.ack);
        if (c != null && !c.isCompleted) c.completeError(StateError('dropped while disconnected'));
      }
      _sendBuffer.add(_Buffered(ack, e));
    }
  }

  void _write(Encoded e) {
    _ws!.add(e.text);
    for (final b in e.binaries) {
      _ws!.add(b);
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final ws = _ws;
    if (ws != null && _up) ws.add('41');
    await ws?.close();
    _finish(_Ended.closed());
    _wake?.complete();
    for (final c in _acks.values) {
      if (!c.isCompleted) c.completeError(StateError('closed'));
    }
    _acks.clear();
    if (!_running) await _events.close();
  }

  void _finish(_Ended e) {
    final c = _end;
    if (c != null && !c.isCompleted) c.complete(e);
  }

  void _emitEvent(RealtimeEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  Future<void> _loop() async {
    var attempt = 0;
    try {
      while (!_closed) {
        final used = token();
        final ended = await _session(used ?? '');
        if (_closed || ended.kind == 'closed') break;
        Next next;
        switch (ended.kind) {
          case 'refused':
            _emitEvent(Refused(ended.reason));
            next = onConnectError(ended.reason);
          case 'revoked':
            next = onRevoked(ended.reason);
          default:
            if (ended.wasUp) attempt = 0;
            next = onDisconnect(ended.reason, flooded: ended.flooded, attempt: attempt, jitter: _random.nextDouble());
            // Only the backoff counts attempts (socket.io-client resets it on every successful connect).
            if (ended.reason != 'io server disconnect') attempt++;
            _emitEvent(Dropped(ended.reason, next));
        }
        if (next is AwaitToken) {
          await _waitForToken(used);
          next = afterTokenWait(used, token(), ended.kind == 'revoked' ? ended.reason : 'unauthorized');
        }
        if (next is SignOut) {
          _emitEvent(SignedOut(next.reason));
          break;
        }
        if (!reconnect) break;
        final wait = (next as Reconnect).after;
        if (wait > Duration.zero) await _interruptibleSleep(wait);
      }
    } finally {
      _running = false;
      _up = false;
      await _events.close();
    }
  }

  Future<void> _interruptibleSleep(Duration d) async {
    _wake = Completer<void>();
    await Future.any([_sleep(d), _wake!.future]);
    _wake = null;
  }

  Future<void> _waitForToken(String? refused) async {
    final deadline = DateTime.now().add(tokenWait);
    final changes = tokenChanges;
    while (!_closed && DateTime.now().isBefore(deadline)) {
      final t = token();
      if (t != null && t.isNotEmpty && t != refused) return;
      final left = deadline.difference(DateTime.now());
      final step = left < const Duration(milliseconds: 100) ? left : const Duration(milliseconds: 100);
      if (changes != null) {
        await Future.any([changes.first.catchError((_) => null), Future<void>.delayed(step)]);
      } else {
        await Future<void>.delayed(step);
      }
    }
  }

  Future<_Ended> _session(String tok) async {
    _end = Completer<_Ended>();
    final end = _end!;
    var flooded = false;
    Timer? ping;
    var pingWindow = const Duration(seconds: 45);
    SioPacket? pending;
    final bins = <Uint8List>[];
    void armPing() {
      ping?.cancel();
      ping = Timer(pingWindow, () => _finish(_Ended.down('ping timeout', flooded, _up)));
    }

    void handle(SioPacket p) {
      final args = p.data is List ? List<Object?>.from(p.data as List) : const <Object?>[];
      switch (p.type) {
        case SioType.event:
        case SioType.binaryEvent:
          if (args.isEmpty || args.first is! String) return;
          final name = args.first as String;
          final rest = args.sublist(1);
          if (p.id != null) _ws?.add(encodePacket(SioType.ack, const [], id: p.id).text);
          if (name == 'flood') flooded = true;
          _emitEvent(ServerEvent(name, rest));
          if (name == 'session:revoked') {
            final d = rest.isNotEmpty ? rest.first : null;
            final reason = d is Map && d['reason'] is String ? d['reason'] as String : 'revoked';
            _finish(_Ended.revoked(reason));
          }
        case SioType.ack:
        case SioType.binaryAck:
          final c = p.id == null ? null : _acks.remove(p.id);
          if (c != null && !c.isCompleted) c.complete(args);
      }
    }

    WsChannel ws;
    try {
      ws = await connector(url, headers);
    } catch (e) {
      return _Ended.down('transport error', false, false);
    }
    if (_closed) {
      await ws.close();
      return _Ended.closed();
    }
    _ws = ws;
    armPing();
    final sub = ws.incoming.listen(
      (frame) {
        if (frame is List<int>) {
          if (pending == null) return;
          bins.add(frame is Uint8List ? frame : Uint8List.fromList(frame));
          if (bins.length < pending!.attachments) return;
          final p = pending!;
          pending = null;
          handle(SioPacket(p.type, putBinaries(p.data, List.of(bins)), id: p.id));
          bins.clear();
          return;
        }
        final text = frame as String;
        if (text.isEmpty) return;
        switch (text[0]) {
          case '0':
            try {
              final o = jsonDecode(text.substring(1)) as Map;
              pingWindow = Duration(
                milliseconds:
                    ((o['pingInterval'] as num?) ?? 25000).toInt() + ((o['pingTimeout'] as num?) ?? 20000).toInt(),
              );
            } catch (_) {}
            armPing();
            ws.add(encodePacket(SioType.connect, {'token': tok}).text);
          case '2':
            armPing();
            ws.add('3');
          case '1':
            _finish(_Ended.down('transport close', flooded, _up));
          case '4':
            final p = decodePacket(text.substring(1));
            if (p == null) return;
            switch (p.type) {
              case SioType.connect:
                _up = true;
                _emitEvent(const Connected());
                final queued = List.of(_sendBuffer);
                _sendBuffer.clear();
                for (final b in queued) {
                  _write(b.packet);
                }
              case SioType.connectError:
                final d = p.data;
                _finish(_Ended.refused(d is Map && d['message'] is String ? d['message'] as String : 'error'));
              case SioType.disconnect:
                _finish(_Ended.down('io server disconnect', flooded, _up));
              case SioType.binaryEvent:
              case SioType.binaryAck:
                if (p.attachments > 0) {
                  pending = p;
                  bins.clear();
                } else {
                  handle(p);
                }
              default:
                handle(p);
            }
        }
      },
      onError: (Object _) => _finish(_Ended.down('transport error', flooded, _up)),
      onDone: () => _finish(_Ended.down('transport close', flooded, _up)),
      cancelOnError: true,
    );
    final result = await end.future;
    ping?.cancel();
    await sub.cancel();
    _up = false;
    _ws = null;
    if (result.kind != 'closed') {
      try {
        await ws.close();
      } catch (_) {}
    }
    return result;
  }
}
