// Runs the same checks with the socket_io_client package and with Cindrly's own client (app/lib/core/realtime)
// against server.mjs, and prints one line per check. docs/native-design/socketio-decision.md records the results.
//   node server.mjs 47917 &   dart run bin/probe.dart http://127.0.0.1:47917
import 'dart:async';
import 'dart:typed_data';

import 'package:cindrly/core/realtime/socket.dart' as own;
import 'package:socket_io_client/socket_io_client.dart' as io;

Future<T?> within<T>(Future<T> f, [int ms = 4000]) => f
    .then<T?>((v) => v)
    .timeout(Duration(milliseconds: ms), onTimeout: () => null);

void report(String who, String check, Object? result) =>
    print('${who.padRight(16)} ${check.padRight(44)} $result');

bool sameBytes(Object? got, List<int> want) {
  List<int>? b;
  if (got is ByteBuffer) b = got.asUint8List();
  if (got is List) b = got.cast<int>();
  return b != null &&
      b.length == want.length &&
      List.generate(want.length, (i) => b![i] == want[i]).every((x) => x);
}

Future<void> package(String base) async {
  const who = 'socket_io_client';
  // Wrong token: does connect_error carry the server's message?
  {
    final s = io.io(
      base,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': 'bad'})
          .enableForceNew()
          .disableAutoConnect()
          .disableReconnection()
          .build(),
    );
    final c = Completer<Object?>();
    s.onConnectError((e) => c.isCompleted ? null : c.complete(e));
    s.connect();
    final e = await within(c.future);
    report(who, 'refusal message (unauthorized)', e is Map ? e['message'] : e);
    s.dispose();
  }
  final s = io.io(
    base,
    io.OptionBuilder()
        .setTransports(['websocket'])
        .setAuth({'token': 'good-a'})
        .setExtraHeaders({'x-forwarded-for': '198.18.9.9'})
        .enableForceNew()
        .disableAutoConnect()
        .setReconnectionDelay(200)
        .build(),
  );
  final hello = Completer<Object?>();
  var connects = 0;
  final reasons = <Object?>[];
  final connected = StreamController<int>.broadcast();
  s.onConnect((_) => connected.add(++connects));
  s.onDisconnect((r) => reasons.add(r));
  s.on('hello', (d) => hello.isCompleted ? null : hello.complete(d));
  s.connect();
  report(
    who,
    'connects with auth token',
    await within(connected.stream.first) != null,
  );
  final h = await within(hello.future);
  report(
    who,
    'receives binary attachment',
    h is Map && sameBytes(h['bin'], [1, 2, 3, 255]),
  );
  final ack = Completer<Object?>();
  s.emitWithAck('echo', {
    'b': Uint8List.fromList([7, 8, 9]),
  }, ack: (d) => ack.complete(d));
  final a = await within(ack.future);
  report(
    who,
    'sends binary + ack round trip',
    a is Map && sameBytes(a['b'], [7, 8, 9]),
  );
  final seen = Completer<Object?>();
  s.emitWithAck('seen', null, ack: (d) => seen.complete(d));
  final sv = await within(seen.future);
  report(
    who,
    'extra headers on websocket (X-Forwarded-For)',
    sv is List && sv.isNotEmpty ? (sv.last as Map)['xff'] : sv,
  );
  // Transport close: reconnects by itself?
  var next = connected.stream.first;
  s.emit('drop');
  report(who, 'reconnects after transport close', await within(next) != null);
  // Server disconnect: socket.io clients do not reconnect on their own (the app must).
  next = connected.stream.first;
  s.emit('kick');
  final back = await within(next, 3000);
  report(
    who,
    'after io server disconnect',
    back != null ? 'reconnected by itself' : 'stays down (app reconnects)',
  );
  if (back == null) {
    s.connect();
    await within(connected.stream.first);
  }
  // Token rotation: the next handshake must carry the new token.
  next = connected.stream.first;
  s.emit('rotate');
  await Future<void>.delayed(const Duration(milliseconds: 300));
  s.auth = {'token': 'good-a2'};
  s.connect();
  report(who, 'reconnects with a rotated token', await within(next) != null);
  report(who, 'disconnect reasons seen', reasons);
  s.dispose();
}

Future<void> ours(String base) async {
  const who = 'own client';
  var token = 'bad';
  final tokens = StreamController<String?>.broadcast();
  final s = own.RealtimeSocket(
    base: Uri.parse(base),
    token: () => token,
    tokenChanges: tokens.stream,
    headers: const {'x-forwarded-for': '198.18.9.9'},
    tokenWait: const Duration(seconds: 2),
  );
  final events = <own.RealtimeEvent>[];
  final ev = StreamController<own.RealtimeEvent>.broadcast();
  s.events.listen((e) {
    events.add(e);
    ev.add(e);
  });
  Future<T?> nextOf<T>([int ms = 4000]) =>
      within(ev.stream.firstWhere((e) => e is T).then((e) => e as T), ms);
  final refused = nextOf<own.Refused>();
  s.start();
  report(who, 'refusal message (unauthorized)', (await refused)?.message);
  final up = nextOf<own.Connected>();
  final hello = within(
    ev.stream.firstWhere((e) => e is own.ServerEvent && e.name == 'hello'),
  );
  token = 'good-b';
  tokens.add(token);
  report(who, 'connects with auth token', await up != null);
  final h = (await hello) as own.ServerEvent?;
  report(
    who,
    'receives binary attachment',
    h != null && sameBytes((h.data as Map)['bin'], [1, 2, 3, 255]),
  );
  final a = await within(
    s.emitAck('echo', [
      {
        'b': Uint8List.fromList([7, 8, 9]),
      },
    ]),
  );
  report(
    who,
    'sends binary + ack round trip',
    a != null && sameBytes((a.first as Map)['b'], [7, 8, 9]),
  );
  final sv = await within(s.emitAck('seen', []));
  report(
    who,
    'extra headers on websocket (X-Forwarded-For)',
    ((sv?.first as List?)?.last as Map?)?['xff'],
  );
  var next = nextOf<own.Connected>(8000);
  s.emit('drop');
  report(who, 'reconnects after transport close', await next != null);
  next = nextOf<own.Connected>(8000);
  s.emit('kick');
  report(
    who,
    'after io server disconnect',
    await next != null ? 'reconnected by itself (2 s)' : 'stays down',
  );
  next = nextOf<own.Connected>(8000);
  s.emit('rotate');
  await Future<void>.delayed(const Duration(milliseconds: 300));
  token = 'good-b2';
  tokens.add(token);
  report(who, 'reconnects with a rotated token', await next != null);
  report(
    who,
    'disconnect reasons seen',
    events.whereType<own.Dropped>().map((d) => d.reason).toList(),
  );
  await s.close();
}

Future<void> main(List<String> args) async {
  final base = args.isEmpty ? 'http://127.0.0.1:47917' : args.first;
  // The package throws from inside its own close path (an uncaught async error that would end an app's isolate);
  // catch it here so the run goes on, and report it.
  final crashes = <String>[];
  await runZonedGuarded(() => package(base), (e, _) => crashes.add('${e.runtimeType}: $e'));
  report('socket_io_client', 'uncaught errors from the package', crashes.isEmpty ? 'none' : crashes.toSet().toList());
  await ours(base);
}
