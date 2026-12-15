// What MESSAGES' tests share: the Rust core (render, payloads, images and file sealing are the real cindrly-render
// and cindrly-image, loaded from core/target), a session with MESSAGES registered, and fakes for the seams that need
// keys or a network (the sealer, the opener, the byte transport).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/api/transport.dart';
import 'package:cindrly/core/crypto/rust_core.dart';
import 'package:cindrly/core/messages/files.dart';
import 'package:cindrly/core/messages/outbox.dart';
import 'package:cindrly/core/messages/service.dart';
import 'package:cindrly/core/store/database.dart';
import 'package:cindrly/core/sync/sync.dart';
import 'package:cindrly/features/messages/links.dart';
import 'package:cindrly/features/messages/register.dart';
import 'package:cindrly/src/rust/api/render.dart' as r;
import 'package:drift/drift.dart' show Value;

import '../support/harness.dart';

/// The built Rust core: CINDRLY_FFI_LIB, else core/target/{release,debug} (CI builds it before flutter test).
String rustLibPath() {
  final env = Platform.environment['CINDRLY_FFI_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final name = Platform.isMacOS
      ? 'libcindrly_ffi.dylib'
      : Platform.isWindows
      ? 'cindrly_ffi.dll'
      : 'libcindrly_ffi.so';
  for (final p in ['../core/target/release/$name', '../core/target/debug/$name']) {
    if (File(p).existsSync()) return p;
  }
  throw StateError('MESSAGES tests need the Rust core: run `cargo build -p cindrly_ffi` in hearth/apps/core');
}

Future<void> loadRust() => initRustCore(libraryPath: rustLibPath());

/// Seals as `c2:` + base64 of the payload (no keys in widget tests; the app seals through Account).
class FakeSealer implements MessageSealer {
  final sealed = <String>[];
  static String seal(String payload) => 'c2:${base64Encode(utf8.encode(payload))}';
  @override
  Future<({String ciphertext, int epoch})> sealChannel(String channelId, String payloadJson) async {
    sealed.add(payloadJson);
    return (ciphertext: seal(payloadJson), epoch: 1);
  }

  @override
  Future<({String ciphertext, String format})> sealDm(String dmId, String payloadJson) async {
    sealed.add(payloadJson);
    return (ciphertext: seal(payloadJson), format: 'd3');
  }
}

/// Opens what FakeSealer sealed; `c9:` is a format this app does not read; anything else does not open.
class FakeOpener implements MessageOpener {
  Opened _open(String ct) {
    if (ct.startsWith('c9:')) return const Opened.unknownFormat('c9:');
    if (!ct.startsWith('c2:')) return const Opened.failed();
    try {
      final json = utf8.decode(base64Decode(ct.substring(3)));
      final p = jsonDecode(json) as Map<String, dynamic>;
      return Opened(p['t'] as String?, 'c2', verified: true, payloadJson: json);
    } catch (_) {
      return const Opened.failed();
    }
  }

  @override
  Future<Opened?> openChannel(Map<String, dynamic> m) async => _open(m['ciphertext'] as String? ?? '');
  @override
  Future<Opened?> openDm(Map<String, dynamic> m) async => _open(m['ciphertext'] as String? ?? '');
}

class BlobReq {
  BlobReq(this.method, this.url, this.body);
  final String method;
  final Uri url;
  final List<int>? body;
}

class FakeBlobs implements BlobTransport {
  BlobReply Function(BlobReq r)? route;
  final reqs = <BlobReq>[];
  @override
  Future<BlobReply> send(
    String method,
    Uri url,
    Map<String, String> headers, {
    List<int>? body,
    String? contentType,
    void Function(int sent)? onSent,
  }) async {
    final q = BlobReq(method, url, body);
    reqs.add(q);
    if (body != null) onSent?.call(body.length);
    return route?.call(q) ?? BlobReply(404, Uint8List.fromList(utf8.encode('{"error":"Not found."}')));
  }
}

BlobReply blobJson(int status, Object body) => BlobReply(status, Uint8List.fromList(utf8.encode(jsonEncode(body))));

class OpenedLinks implements LinkOpener {
  final opened = <Uri>[];
  @override
  Future<void> open(Uri url) async => opened.add(url);
}

class MessagesWorld {
  MessagesWorld(this.world, this.s, this.http, this.blobs, this.sealer, this.links);
  final TestWorld world;
  final AppSession s;
  final FakeTransport http;
  final FakeBlobs blobs;
  final FakeSealer sealer;
  final OpenedLinks links;
  MessagesService get svc => s.service<MessagesService>();

  static const serverId = 's1';
  static const channelId = 'c1';
  static const dmId = 'd1';

  /// A session with MESSAGES registered, a server "Ember Hall" with #general and two people, and a DM with Ash.
  static Future<MessagesWorld> create({ConnectionStatus connection = ConnectionStatus.online, Directory? dir}) async {
    final world = TestWorld.create();
    final s = await world.addAccount(connection: connection);
    final blobs = FakeBlobs();
    final folder = dir ?? Directory.systemTemp.createTempSync('cindrly-msg');
    messagesDir = (_) async => folder;
    messagesBlobs = (_) => blobs;
    registerMessages(s);
    final links = OpenedLinks();
    s.provide<LinkOpener>(links);
    s.sync.opener = FakeOpener();
    final sealer = FakeSealer();
    s.service<MessagesService>().outbox.sealer = sealer;
    final db = s.db;
    await db.into(db.servers).insert(ServersCompanion.insert(id: serverId, name: 'Ember Hall'));
    await db
        .into(db.channels)
        .insert(
          ChannelsCompanion.insert(id: channelId, serverId: serverId, name: 'general', topic: const Value('Say hello')),
        );
    for (final (id, name, display) in [
      ('u_robin', 'robin', 'Robin'),
      ('u_ash', 'ash', 'Ash'),
      ('u_kit', 'kit', 'Kit'),
    ]) {
      await db.into(db.users).insert(UsersCompanion.insert(id: id, username: Value(name), displayName: Value(display)));
      await db.into(db.members).insert(MembersCompanion.insert(serverId: serverId, userId: id));
    }
    await db.into(db.dms).insert(DmsCompanion.insert(id: dmId, userId: 'u_ash'));
    return MessagesWorld(world, s, s.api.transport as FakeTransport, blobs, sealer, links);
  }

  /// A server message as GET /channels/:id/messages or message:new carries it, sealed by FakeSealer from a payload
  /// cindrly-render builds.
  static Map<String, dynamic> channelRow(
    String id,
    String text, {
    String author = 'u_ash',
    required int at,
    String? replyTo,
    int? expiresAt,
    List<Map<String, dynamic>>? files,
    String? ciphertext,
    String? nonce,
    List<Map<String, dynamic>> reactions = const [],
    Map<String, dynamic>? extra,
  }) {
    final payload = r.buildPayload(
      input: r.PayloadInput(
        text: text,
        replyTo: replyTo,
        filesJson: files == null ? null : jsonEncode(files),
        nowMs: at.toDouble(),
      ),
    );
    final p = jsonDecode(payload) as Map<String, dynamic>;
    if (extra != null) p.addAll(extra);
    return {
      'id': id,
      'channelId': channelId,
      'serverId': serverId,
      'authorId': author,
      'ciphertext': ciphertext ?? FakeSealer.seal(jsonEncode(p)),
      'epoch': 1,
      'replyTo': ?replyTo,
      'createdAt': at,
      'editedAt': null,
      'expiresAt': ?expiresAt,
      'reactions': reactions,
      'nonce': ?nonce,
    };
  }

  Future<void> dispose() async {
    await world.dispose();
  }
}

/// A server id the way the server makes them (time-ordered): newId() in server/db.js.
String sid(int ms, [int n = 0]) => '${ms.toRadixString(36).padLeft(9, '0')}${n.toRadixString(16).padLeft(10, '0')}';
