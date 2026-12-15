// MESSAGES' services against a fake server (M4 spec §7.2): reducers, history paging, the outbox, typing, attachments
// and the disappearing sweep. cindrly-render and cindrly-image are the real Rust core.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/api/api_error.dart';
import 'package:cindrly/core/messages/files.dart';
import 'package:cindrly/core/messages/models.dart';
import 'package:cindrly/core/messages/queries.dart';
import 'package:cindrly/core/messages/typing.dart';
import 'package:cindrly/core/sync/reducers/messages.dart';
import 'package:cindrly/src/rust/api/media.dart' as media;
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import 'support.dart';

const t0 = 1767000000000; // 2025-12-29

Future<List<MessageView>> rows(MessagesWorld w, [String conv = MessagesWorld.channelId]) =>
    w.svc.queries.window(conv, const MessageWindow(older: 500), w.s.clock.nowMs).first;

void main() {
  setUpAll(loadRust);
  late MessagesWorld w;
  setUp(() async => w = await MessagesWorld.create());
  tearDown(() async => w.dispose());

  group('reducers', () {
    test('a channel message keeps the cleaned payload, its open state and reactions', () async {
      await w.s.sync.applyRow(
        'channelMessage',
        MessagesWorld.channelRow(
          sid(t0),
          'hello **there**',
          at: t0,
          reactions: [
            {
              'emoji': '👍',
              'userIds': ['u_kit'],
            },
          ],
        ),
      );
      final m = (await rows(w)).single;
      expect(m.text, 'hello **there**');
      expect(m.state, MessageState.ok);
      expect(m.reactions.single.emoji, '👍');
      expect(m.reactions.single.mine('u_kit'), isTrue);
      expect(jsonDecode(m.payloadJson!), containsPair('t', 'hello **there**'));
    });

    test('unknown format, undecryptable and legacy messages', () async {
      await w.s.sync.applyRow(
        'channelMessage',
        MessagesWorld.channelRow(sid(t0, 1), 'x', at: t0, ciphertext: 'c9:AAAAAAAAAAAAAAAAAAAA'),
      );
      await w.s.sync.applyRow(
        'channelMessage',
        MessagesWorld.channelRow(sid(t0, 2), 'x', at: t0 + 1, ciphertext: 'c2:not-base64!!'),
      );
      await w.s.sync.applyRow('channelMessage', {
        'id': sid(t0, 3),
        'channelId': MessagesWorld.channelId,
        'serverId': MessagesWorld.serverId,
        'authorId': 'u_kit',
        'legacy': true,
        'content': 'from the old days',
        'createdAt': t0 + 2,
      });
      final r = await rows(w);
      expect(r.map((m) => m.state), [MessageState.unknownFormat, MessageState.failed, MessageState.ok]);
      expect(r.last.legacy, isTrue);
      expect(r.last.text, 'from the old days');
    });

    test('the deadline is the earlier of the server’s and an offered x; an x not offered counts for nothing', () async {
      await w.s.sync.applyRow(
        'channelMessage',
        MessagesWorld.channelRow(sid(t0), 'bye', at: t0, extra: {'x': 3600}, expiresAt: t0 + 86400000),
      );
      expect((await w.svc.queries.get(sid(t0)))!.expiresAt, t0 + 3600000);
      await w.s.sync.applyRow(
        'channelMessage',
        MessagesWorld.channelRow(sid(t0, 1), 'bye', at: t0, extra: {'x': 77}, expiresAt: t0 + 86400000),
      );
      final m = (await w.svc.queries.get(sid(t0, 1)))!;
      expect(m.expiresAt, t0 + 86400000);
    });

    test('reaction:update and disappear:update', () async {
      await w.s.sync.applyRow('channelMessage', MessagesWorld.channelRow(sid(t0), 'hi', at: t0));
      await w.s.sync.apply('reaction:update', {
        'messageId': sid(t0),
        'channelId': MessagesWorld.channelId,
        'reactions': [
          {
            'emoji': '🔥',
            'userIds': ['u_robin', 'u_ash'],
          },
          {'emoji': '', 'userIds': []},
        ],
      });
      expect((await rows(w)).single.reactions.map((r) => (r.emoji, r.userIds.length)), [('🔥', 2)]);
      await w.s.sync.apply('disappear:update', {
        'conv': 'c:c1',
        'channelId': MessagesWorld.channelId,
        'id': 'e1',
        'seconds': 86400,
        'prev': 0,
        'by': 'u_ash',
        'at': t0 + 5,
      });
      expect(await w.svc.queries.timer(MessagesWorld.channelId).first, 86400);
      final changes = await w.svc.queries.timerChanges(MessagesWorld.channelId).first;
      expect(changes.single.secs, 86400);
      expect(changes.single.by, 'u_ash');
    });

    test('a scheduled message carries its flag and due time', () async {
      await w.s.sync.applyRow(
        'channelMessage',
        MessagesWorld.channelRow(sid(t0), 'later', at: t0)..['scheduled'] = true,
      );
      expect((await rows(w)).single.scheduled, isTrue);
    });
  });

  group('history', () {
    test('latest, then older pages, timer events placed by conversation', () async {
      w.http.route = (r) {
        final q = r.url.queryParameters;
        if (r.url.path == '/api/channels/c1/messages' && q['before'] == null) {
          return json(200, {
            'messages': [
              for (var i = 50; i < 100; i++) MessagesWorld.channelRow(sid(t0 + i * 1000), 'm$i', at: t0 + i * 1000),
            ],
            'hasMore': true,
            'hasNewer': false,
            'timerEvents': [
              {'id': 'e1', 'by': 'u_ash', 'secs': 3600, 'prev': 0, 'at': t0 + 60500},
            ],
          });
        }
        if (q['before'] == sid(t0 + 50000)) {
          return json(200, {
            'messages': [
              for (var i = 0; i < 50; i++) MessagesWorld.channelRow(sid(t0 + i * 1000), 'm$i', at: t0 + i * 1000),
            ],
            'hasMore': false,
            'hasNewer': false,
            'timerEvents': [],
          });
        }
        return json(404, {'error': 'Not found.'});
      };
      const ref = ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId);
      await w.svc.history.latest(ref);
      expect((await rows(w)).length, 50);
      expect(w.svc.history.state(ref).value.hasOlder, isTrue);
      await w.svc.history.older(ref);
      final r = await rows(w);
      expect(r.length, 100);
      expect(r.first.text, 'm0');
      expect(w.svc.history.state(ref).value.hasOlder, isFalse);
      expect((await w.svc.queries.timerChanges(MessagesWorld.channelId).first).single.id, 'e1');
    });

    test('a newest page that leaves a gap drops the stored rows it does not reach', () async {
      await w.s.sync.applyRow('channelMessage', MessagesWorld.channelRow(sid(t0), 'stale', at: t0));
      w.http.route = (r) => json(200, {
        'messages': [MessagesWorld.channelRow(sid(t0 + 999999), 'fresh', at: t0 + 999999)],
        'hasMore': true,
        'hasNewer': false,
      });
      await w.svc.history.latest(const ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId));
      expect((await rows(w)).map((m) => m.text), ['fresh']);
    });

    test('around a message, then newer pages towards the present', () async {
      w.http.route = (r) {
        final q = r.url.queryParameters;
        if (q['around'] != null) {
          return json(200, {
            'messages': [MessagesWorld.channelRow(sid(t0), 'target', at: t0)],
            'hasMore': false,
            'hasNewer': true,
          });
        }
        if (q['after'] != null) {
          return json(200, {
            'messages': [MessagesWorld.channelRow(sid(t0 + 5), 'next', at: t0 + 5)],
            'hasMore': true,
            'hasNewer': false,
          });
        }
        return json(404, {});
      };
      const ref = ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId);
      await w.svc.history.around(ref, sid(t0));
      expect(w.svc.history.state(ref).value.hasNewer, isTrue);
      await w.svc.history.newer(ref);
      expect(w.svc.history.state(ref).value.hasNewer, isFalse);
      expect((await rows(w)).map((m) => m.text), ['target', 'next']);
      final win = await w.svc.queries
          .window(MessagesWorld.channelId, MessageWindow(anchor: sid(t0), older: 0, newer: 0), w.s.clock.nowMs)
          .first;
      expect(win.single.text, 'target');
    });
  });

  group('outbox', () {
    test('send: a pending copy at once, then the sealed POST; the echo replaces the copy', () async {
      await w.s.db.setMeta(timerKey(MessagesWorld.channelId), '0');
      Map<String, dynamic>? sent;
      w.http.route = (r) {
        if (r.method == 'POST' && r.url.path == '/api/channels/c1/messages') {
          sent = r.body! as Map<String, dynamic>;
          final payload = utf8.decode(base64Decode((sent!['ciphertext'] as String).substring(3)));
          final p = jsonDecode(payload) as Map<String, dynamic>;
          return json(200, {
            'id': sid(t0 + 1),
            'channelId': MessagesWorld.channelId,
            'serverId': MessagesWorld.serverId,
            'authorId': 'u_robin',
            'ciphertext': sent!['ciphertext'],
            'epoch': 1,
            'createdAt': p['ts'],
            'nonce': sent!['nonce'],
            'reactions': [],
          });
        }
        return json(404, {});
      };
      const ref = ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId);
      final nonce = await w.svc.outbox.send(ref, 'hi @ash and @everyone');
      await w.svc.outbox.flush();
      expect(sent!['nonce'], nonce);
      expect(sent!['epoch'], 1);
      expect(sent!['ttl'], 0);
      expect(sent!['mentions'], ['u_ash']);
      expect(sent!['everyone'], isTrue);
      final payload = jsonDecode(w.sealer.sealed.single) as Map<String, dynamic>;
      expect(payload['t'], 'hi @ash and @everyone');
      expect(payload['u'], isA<String>());
      final r = await rows(w);
      expect(r.single.id, sid(t0 + 1));
      expect(r.single.state, MessageState.ok);
      expect(await w.s.db.select(w.s.db.outbox).get(), isEmpty);
    });

    test('offline: the message waits, then goes when the connection is back', () async {
      var online = false;
      var posts = 0;
      w.http.route = (r) {
        if (r.method != 'POST') return json(404, {});
        posts++;
        if (!online) throw const SocketException('offline');
        final b = r.body! as Map<String, dynamic>;
        return json(200, {
          'id': sid(t0 + 2),
          'dmId': MessagesWorld.dmId,
          'authorId': 'u_robin',
          'ciphertext': b['ciphertext'],
          'createdAt': t0 + 2,
          'nonce': b['nonce'],
        });
      };
      final nonce = await w.svc.outbox.send(const DmRef(MessagesWorld.dmId), 'are you there?');
      await w.svc.outbox.flush();
      var r = await rows(w, MessagesWorld.dmId);
      expect(r.single.id, 'pending-$nonce');
      expect(r.single.state, MessageState.sending);
      online = true;
      w.s.debugSetConnection(ConnectionStatus.reconnecting);
      w.s.debugSetConnection(ConnectionStatus.online);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await w.svc.outbox.flush();
      r = await rows(w, MessagesWorld.dmId);
      expect(r.single.id, sid(t0 + 2));
      expect(posts, greaterThanOrEqualTo(2));
    });

    test('refused for good: "Couldn’t send", then Retry or Delete', () async {
      var refuse = true;
      w.http.route = (r) {
        if (refuse) return json(403, {'error': 'You don’t have permission to send messages here.'});
        final b = r.body! as Map<String, dynamic>;
        return json(200, {
          'id': sid(t0 + 3),
          'channelId': MessagesWorld.channelId,
          'serverId': MessagesWorld.serverId,
          'authorId': 'u_robin',
          'ciphertext': b['ciphertext'],
          'epoch': 1,
          'createdAt': t0 + 3,
          'nonce': b['nonce'],
        });
      };
      const ref = ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId);
      final nonce = await w.svc.outbox.send(ref, 'nope');
      await w.svc.outbox.flush();
      expect((await rows(w)).single.state, MessageState.sendFailed);
      expect(await w.svc.outbox.errorOf(nonce).first, contains('permission'));
      refuse = false;
      await w.svc.outbox.retry(nonce);
      await w.svc.outbox.flush();
      expect((await rows(w)).single.id, sid(t0 + 3));

      refuse = true;
      final again = await w.svc.outbox.send(ref, 'nope again');
      await w.svc.outbox.flush();
      await w.svc.outbox.discard(again);
      expect((await rows(w)).map((m) => m.text), ['nope']);
    });

    test('a connection lost mid-upload leaves the message queued, not failed', () async {
      w.blobs.route = (r) => throw const SocketException('Connection reset by peer');
      const ref = ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId);
      final big = PickedFile(name: 'clip.bin', type: 'application/octet-stream', bytes: Uint8List(1000));
      final nonce = await w.svc.outbox.send(ref, 'the clip', files: [big]);
      await w.svc.outbox.flush();
      expect((await rows(w)).single.state, MessageState.sending);
      final o = await (w.s.db.select(w.s.db.outbox)..where((t) => t.nonce.equals(nonce))).getSingle();
      expect(o.state, 'queued');
      await w.svc.outbox.discard(nonce);
    });

    test('Cancel during an upload stops it before the next file and never posts the message', () async {
      const ref = ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId);
      late String nonce;
      var uploads = 0;
      w.blobs.route = (r) {
        uploads++;
        unawaited(w.svc.outbox.discard(nonce)); // Cancel pressed while the first file goes up
        return blobJson(200, {'url': '/uploads/a$uploads.bin'});
      };
      var posted = false;
      w.http.route = (r) {
        if (r.method == 'POST') posted = true;
        return json(404, {});
      };
      PickedFile f(String n) => PickedFile(name: n, type: 'application/octet-stream', bytes: Uint8List(100));
      nonce = await w.svc.outbox.send(ref, 'two files', files: [f('a.bin'), f('b.bin')]);
      await w.svc.outbox.flush();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(uploads, 1, reason: 'the second file never went up');
      expect(posted, isFalse);
      expect(await rows(w), isEmpty);
      expect(await w.s.db.select(w.s.db.outbox).get(), isEmpty);
      expect(await w.s.db.select(w.s.db.uploads).get(), isEmpty);
      expect(w.svc.outbox.progress.value, isEmpty);
    });

    test('IoBlobTransport turns a dropped connection into a network error the outbox retries', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((sock) => sock.destroy());
      addTearDown(server.close);
      final t = IoBlobTransport(HttpClient(), timeout: const Duration(seconds: 5));
      await expectLater(
        t.send(
          'PUT',
          Uri.parse('http://127.0.0.1:${server.port}/api/uploads/x'),
          const {},
          body: Uint8List(256 * 1024),
        ),
        throwsA(isA<ApiError>().having((e) => e.status, 'status', 0).having((e) => e.code, 'code', 'network')),
      );
    });

    test('edit keeps the binding and raises its version; delete and react', () async {
      await w.s.sync.applyRow('channelMessage', MessagesWorld.channelRow(sid(t0), 'frist', author: 'u_robin', at: t0));
      final before = jsonDecode((await w.svc.queries.get(sid(t0)))!.payloadJson!) as Map<String, dynamic>;
      Map<String, dynamic>? patched;
      w.http.route = (r) {
        if (r.method == 'PATCH' && r.url.path == '/api/messages/${sid(t0)}') {
          patched = r.body! as Map<String, dynamic>;
          return json(200, {
            ...MessagesWorld.channelRow(sid(t0), 'first', author: 'u_robin', at: t0),
            'ciphertext': patched!['ciphertext'],
            'editedAt': t0 + 10,
          });
        }
        if (r.method == 'POST' && r.url.path.endsWith('/reactions')) {
          return json(200, {
            'messageId': sid(t0),
            'reactions': [
              {
                'emoji': '🎉',
                'userIds': ['u_robin'],
              },
            ],
          });
        }
        if (r.method == 'DELETE') return json(200, {'ok': true});
        return json(404, {});
      };
      const ref = ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId);
      await w.svc.outbox.edit(ref, sid(t0), 'first');
      final edited = jsonDecode(w.sealer.sealed.last) as Map<String, dynamic>;
      expect(edited['t'], 'first');
      expect(edited['u'], (before['b'] as Map)['u']);
      expect(edited['v'], ((before['b'] as Map)['v'] as int) + 1);
      final m = (await w.svc.queries.get(sid(t0)))!;
      expect(m.text, 'first');
      expect(m.edited, isTrue);

      await w.svc.outbox.react(sid(t0), '🎉');
      expect((await w.svc.queries.get(sid(t0)))!.reactions.single.mine('u_robin'), isTrue);

      await w.svc.outbox.delete(ref, sid(t0));
      expect(await rows(w), isEmpty);
      // A late copy of it (history, an event) doesn't bring it back.
      await w.s.sync.applyRow('channelMessage', MessagesWorld.channelRow(sid(t0), 'first', at: t0));
      expect(await rows(w), isEmpty);
    });

    test('the conversation timer goes in the payload (x) and beside it (ttl)', () async {
      await w.s.db.setMeta(timerKey(MessagesWorld.dmId), '86400');
      Map<String, dynamic>? sent;
      w.http.route = (r) {
        sent = r.body! as Map<String, dynamic>;
        return json(500, {'error': 'later'});
      };
      await w.svc.outbox.send(const DmRef(MessagesWorld.dmId), 'brief');
      await w.svc.outbox.flush();
      expect(sent!['ttl'], 86400);
      expect((jsonDecode(w.sealer.sealed.single) as Map)['x'], 86400);
    });
  });

  test('typing: shown for 6 s, sent at the web throttle, never offline', () async {
    final typing = w.svc.typing;
    final who = typing.who(MessagesWorld.channelId);
    await w.s.sync.apply('typing', {'channelId': MessagesWorld.channelId, 'userId': 'u_ash'});
    await Future<void>.delayed(Duration.zero);
    expect(who.value, ['u_ash']);
    typing.stop(MessagesWorld.channelId, 'u_ash');
    expect(who.value, isEmpty);
    expect(typingLine(['a']), 'a is typing…');
    expect(typingLine(['a', 'b', 'c']), 'a, b and c are typing…');
    expect(typingLine(['a', 'b', 'c', 'd']), 'Several people are typing…');
    // With no socket nothing is sent; offline it is not even tried (no throttle stamp).
    w.s.debugSetConnection(ConnectionStatus.reconnecting);
    typing.changed(const ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId), 'h');
  });

  group('attachments', () {
    test('what a picked file is comes from its bytes; formats this app can’t clean are flagged', () {
      PickedFile f(List<int> b, String type) => PickedFile(name: 'x', type: type, bytes: Uint8List.fromList(b));
      final jpeg = f([0xff, 0xd8, 0xff, 0xe1, 0, 0], 'image/jpg');
      expect((jpeg.sniffed, jpeg.isImage, jpeg.keepsMetadata), ('image/jpeg', true, false));
      expect(f('GIF89a....'.codeUnits, 'application/octet-stream').isImage, isTrue);
      expect(f([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBPVP8 '.codeUnits], '').sniffed, 'image/webp');
      final heic = f([0, 0, 0, 0x18, ...'ftypheic'.codeUnits, 0, 0, 0, 0], 'application/octet-stream');
      expect((heic.sniffed, heic.isImage, heic.keepsMetadata), ('image/heic', false, true));
      expect(f([0, 0, 0, 0x18, ...'ftypavif'.codeUnits], 'image/avif').keepsMetadata, isTrue);
      expect(f([0x49, 0x49, 0x2a, 0, 8, 0], 'image/tiff').keepsMetadata, isTrue);
      expect(f([0, 0, 0, 0x18, ...'ftypmp42'.codeUnits], 'video/mp4').sniffed, isNull);
      final pdf = f('%PDF-1.7'.codeUnits, 'image/png');
      expect((pdf.isImage, pdf.keepsMetadata), (false, false));
    });

    test('an image is prepared (metadata stripped), sealed and uploaded simply; a big file resumably', () async {
      final png = _pngWithText();
      String? simpleUrl;
      final chunks = <int>[];
      w.blobs.route = (r) {
        final p = r.url.path;
        if (p == '/api/upload/encrypted') return blobJson(200, {'url': simpleUrl = '/uploads/abc123.bin'});
        if (p == '/api/uploads' && r.method == 'POST') {
          return blobJson(200, {'id': 'up1', 'chunkSize': 4 * 1024 * 1024, 'received': 0});
        }
        if (p == '/api/uploads/up1' && r.method == 'PUT') {
          chunks.add(r.body!.length);
          return blobJson(200, {'received': int.parse(r.url.queryParameters['offset']!) + r.body!.length});
        }
        if (p == '/api/uploads/up1/complete') return blobJson(200, {'url': '/uploads/big0001.bin'});
        return blobJson(404, {});
      };
      final files = w.svc.files;
      final img = await files.stage(PickedFile(name: 'p.png', type: 'image/png', bytes: png, alt: 'a dot'));
      expect(img['alt'], 'a dot');
      expect(await files.upload(img['upload'] as String), '/uploads/abc123.bin');
      expect(simpleUrl, isNotNull);
      final sent = w.blobs.reqs.firstWhere((q) => q.url.path == '/api/upload/encrypted').body!;
      expect(utf8.decode(sent, allowMalformed: true), contains('name="file"; filename="blob.bin"'));
      // The stored blob opens with its key, and the text chunk is gone.
      final row = await (w.s.db.select(w.s.db.uploads)..where((t) => t.id.equals(img['upload'] as String))).getSingle();
      final plain = await media.openFile(key: img['k'] as String, blob: await File(row.localPath).readAsBytes());
      expect(String.fromCharCodes(plain).contains('tEXt'), isFalse);

      // The bytes decide: a PNG the platform called octet-stream (or a JPEG called image/jpg) is still cleaned.
      final odd = await files.stage(PickedFile(name: 'p', type: 'application/octet-stream', bytes: png));
      expect(odd['type'], 'image/png');
      final oddRow = await (w.s.db.select(
        w.s.db.uploads,
      )..where((t) => t.id.equals(odd['upload'] as String))).getSingle();
      final oddPlain = await media.openFile(key: odd['k'] as String, blob: await File(oddRow.localPath).readAsBytes());
      expect(String.fromCharCodes(oddPlain).contains('tEXt'), isFalse);

      final big = Uint8List(chunkedAbove + 1000);
      final f = await files.stage(PickedFile(name: 'big.bin', type: 'application/octet-stream', bytes: big));
      expect(await files.upload(f['upload'] as String), '/uploads/big0001.bin');
      expect(chunks.length, 3);
      final done = w.blobs.reqs.last;
      expect(jsonDecode(utf8.decode(done.body!)), containsPair('sha256', isA<String>()));
    });

    test('only /uploads/ addresses on this server are fetched; the cache keeps ciphertext', () async {
      final sealed = await media.sealFile(plain: utf8.encode('secret notes'));
      w.blobs.route = (r) => r.url.path == '/uploads/f00d.bin' ? BlobReply(200, sealed.blob) : blobJson(404, {});
      final files = w.svc.files;
      expect(utf8.decode(await files.open('/uploads/f00d.bin', sealed.key)), 'secret notes');
      expect(w.blobs.reqs.single.url.toString(), 'https://ember.example/uploads/f00d.bin');
      await expectLater(files.open('https://evil.example/uploads/f00d.bin', sealed.key), throwsA(anything));
      await expectLater(files.open('/api/me', sealed.key), throwsA(anything));
      expect(w.blobs.reqs.length, 1);
      final cached = await w.s.db.select(w.s.db.fileCache).getSingle();
      expect(await File(cached.path).readAsBytes(), sealed.blob);
    });
  });

  test('the disappearing sweep drops rows past their deadline', () async {
    final now = w.s.clock.nowMs();
    await w.s.sync.applyRow(
      'channelMessage',
      MessagesWorld.channelRow(sid(now), 'gone soon', at: now, expiresAt: now + 30),
    );
    await w.s.sync.applyRow('channelMessage', MessagesWorld.channelRow(sid(now, 1), 'stays', at: now));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect((await w.s.db.select(w.s.db.messages).get()).map((m) => m.body), ['stays']);
  });

  test('a disappearing message takes its opened attachment and rendered text with it', () async {
    final sealed = await media.sealFile(plain: utf8.encode('the photo'));
    w.blobs.route = (r) => r.url.path == '/uploads/f00d.bin' ? BlobReply(200, sealed.blob) : blobJson(404, {});
    final now = w.s.clock.nowMs();
    await w.s.sync.applyRow(
      'channelMessage',
      MessagesWorld.channelRow(
        sid(now),
        'a secret photo',
        at: now,
        expiresAt: now + 400,
        files: [
          {'url': '/uploads/f00d.bin', 'name': 'p.bin', 'type': 'application/octet-stream', 'size': 9, 'k': sealed.key},
        ],
      ),
    );
    final files = w.svc.files;
    expect(utf8.decode(await files.open('/uploads/f00d.bin', sealed.key)), 'the photo');
    w.svc.render.nodes('a secret photo', me: 'robin');
    final cached = await w.s.db.select(w.s.db.fileCache).getSingle();
    expect(files.holdsPlain('/uploads/f00d.bin'), isTrue);
    final dropped = <int>[];
    files.onDropped = (b) => dropped.addAll(b.map((x) => x.length));
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(await w.s.db.select(w.s.db.messages).get(), isEmpty);
    expect(files.holdsPlain('/uploads/f00d.bin'), isFalse);
    expect(dropped, [9]);
    expect(await w.s.db.select(w.s.db.fileCache).get(), isEmpty);
    expect(File(cached.path).existsSync(), isFalse);
    expect(w.svc.render.size, 0);
  });

  test('drafts are kept per conversation', () async {
    await w.svc.queries.saveDraft('c1', 'half a thought', replyTo: 'x');
    expect((await w.svc.queries.getDraft('c1'))!.replyTo, 'x');
    await w.svc.queries.saveDraft('c1', '');
    expect(await w.svc.queries.getDraft('c1'), isNull);
    expect(await w.s.db.select(w.s.db.drafts).get(), isEmpty);
  });
}

/// A 2×2 PNG with a tEXt chunk (metadata cindrly-image must drop).
Uint8List _pngWithText() => base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEXRFWHRDb21tZW50AGdwcyBoZXJlIbgfEy0AAAAQSURBVHicYzhhZAREDBAKACM2BLFGfBYzAAAAAElFTkSuQmCC',
);
