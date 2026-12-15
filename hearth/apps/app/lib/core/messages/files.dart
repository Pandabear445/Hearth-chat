// Attachments (M4 spec M8): sending (prepare_image, per-file encryption, simple or resumable upload that survives a
// restart) and receiving (only `/uploads/` addresses clean_payload kept, on this session's origin; decrypted in
// memory). The bytes on this device's disk are only ever the encrypted blobs: an outgoing file waits as its
// ciphertext, and the download cache (256 MiB, as files.js makeUrlCache) keeps ciphertext too.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart';

import '../../app/contracts/ports.dart' show UserFacingError;
import '../../app/contracts/session.dart';
import '../../src/rust/api/media.dart' as media;
import '../../src/rust/api/render.dart' as render;
import '../api/api_error.dart';
import '../api/transport.dart';
import '../store/database.dart';
import 'models.dart';

/// One HTTP exchange with bytes (ApiClient's transport carries JSON text only).
class BlobReply {
  BlobReply(this.status, this.bytes, [this.headers = const {}]);
  final int status;
  final Uint8List bytes;
  final Map<String, String> headers;
  Map<String, dynamic> get json {
    try {
      final j = jsonDecode(utf8.decode(bytes));
      return j is Map<String, dynamic> ? j : const {};
    } catch (_) {
      return const {};
    }
  }
}

abstract class BlobTransport {
  /// [body] is sent as is with [contentType]; [onSent] reports bytes written so far.
  Future<BlobReply> send(
    String method,
    Uri url,
    Map<String, String> headers, {
    List<int>? body,
    String? contentType,
    void Function(int sent)? onSent,
  });
}

/// dart:io over the session's own (pinned) HttpClient.
class IoBlobTransport implements BlobTransport {
  IoBlobTransport(this.client, {this.timeout = const Duration(minutes: 5)});
  final HttpClient client;
  final Duration timeout;

  @override
  Future<BlobReply> send(
    String method,
    Uri url,
    Map<String, String> headers, {
    List<int>? body,
    String? contentType,
    void Function(int sent)? onSent,
  }) async {
    try {
      return await _send(method, url, headers, body: body, contentType: contentType, onSent: onSent);
    } on IOException catch (_) {
      // A dropped connection (socket, HTTP, TLS) or a stall: the outbox keeps the message queued and goes again on
      // reconnect, as for any other request that never reached the server.
      throw ApiError(0, 'The connection dropped.', code: 'network');
    } on TimeoutException catch (_) {
      throw ApiError(0, 'The connection timed out.', code: 'network');
    }
  }

  Future<BlobReply> _send(
    String method,
    Uri url,
    Map<String, String> headers, {
    List<int>? body,
    String? contentType,
    void Function(int sent)? onSent,
  }) async {
    final req = await client.openUrl(method, url).timeout(timeout);
    headers.forEach(req.headers.set);
    if (body != null) {
      if (contentType != null) req.headers.set('content-type', contentType);
      req.contentLength = body.length;
      const step = 64 * 1024;
      try {
        for (var i = 0; i < body.length; i += step) {
          req.add(body.sublist(i, min(body.length, i + step)));
          onSent?.call(min(body.length, i + step));
        }
      } catch (e) {
        // Stopped part-way (cancelled through onSent, or the connection went): the request is dropped, not left open.
        req.abort(e);
        rethrow;
      }
    }
    final res = await req.close().timeout(timeout);
    final b = BytesBuilder(copy: false);
    await res.forEach(b.add).timeout(timeout);
    final h = <String, String>{};
    res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(','));
    return BlobReply(res.statusCode, b.takeBytes(), h);
  }
}

/// A transport for sessions whose HTTP layer cannot carry bytes (it says so instead of guessing).
class NoBlobTransport implements BlobTransport {
  const NoBlobTransport();
  @override
  Future<BlobReply> send(
    String method,
    Uri url,
    Map<String, String> headers, {
    List<int>? body,
    String? contentType,
    void Function(int sent)? onSent,
  }) async => throw ApiError(0, 'Files can’t be sent or opened from here.', code: 'network');
}

/// A file picked in the composer, before it is sent.
class PickedFile {
  PickedFile({required this.name, required this.type, required this.bytes, this.alt = '', this.spoiler = false});
  final String name;
  final String type;
  final Uint8List bytes;
  String alt;
  bool spoiler;

  /// What the bytes are, whatever the platform called them ("image/jpg", octet-stream for a HEIC…).
  late final String? sniffed = sniffImage(bytes);

  /// A picture cindrly-image cleans (metadata removed, resized): sent as one, by its bytes.
  bool get isImage => const {'image/png', 'image/jpeg', 'image/webp', 'image/gif'}.contains(sniffed);

  /// A photo format this app can't clean (HEIC/HEIF, AVIF, TIFF): it goes as a file with its location and camera
  /// details, so the composer says so before it is sent.
  bool get keepsMetadata => const {'image/heic', 'image/avif', 'image/tiff'}.contains(sniffed);
}

/// The picture type the first bytes show (the same magic numbers as cindrly-image's kind_of, plus the formats it
/// can't clean), or null.
String? sniffImage(List<int> b) {
  bool at(int o, List<int> m) {
    if (b.length < o + m.length) return false;
    for (var i = 0; i < m.length; i++) {
      if (b[o + i] != m[i]) return false;
    }
    return true;
  }

  if (at(0, const [0xff, 0xd8, 0xff])) return 'image/jpeg';
  if (at(0, const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) return 'image/png';
  if (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)) return 'image/webp';
  if (at(0, 'GIF87a'.codeUnits) || at(0, 'GIF89a'.codeUnits)) return 'image/gif';
  if (at(0, const [0x49, 0x49, 0x2a, 0x00]) || at(0, const [0x4d, 0x4d, 0x00, 0x2a])) return 'image/tiff';
  if (at(4, 'ftyp'.codeUnits) && b.length >= 12) {
    final brand = String.fromCharCodes(b.sublist(8, 12));
    if (const {'avif', 'avis'}.contains(brand)) return 'image/avif';
    if (const {'heic', 'heix', 'hevc', 'hevx', 'heim', 'heis', 'mif1', 'msf1'}.contains(brand)) return 'image/heic';
  }
  return null;
}

/// files.js CHUNKED_ABOVE.
const chunkedAbove = 8 * 1024 * 1024;

/// files.js makeUrlCache's budget, for the ciphertext kept on disk.
const cacheBudget = 256 * 1024 * 1024;

class Files {
  Files(this.s, this.transport, this.dirOf, {Random? random}) : _random = random ?? Random.secure();
  final Session s;
  final BlobTransport transport;

  /// This account's own folder (outgoing blobs, download cache), found on first use.
  final Future<Directory> Function() dirOf;
  Directory? _dir;
  final Random _random;

  Map<String, String> get _auth => {
    if (s.api.token != null) 'authorization': 'Bearer ${s.api.token}',
    ...s.api.headers,
  };

  String _id() => List.generate(20, (_) => '0123456789abcdefghijklmnopqrstuvwxyz'[_random.nextInt(36)]).join();

  Future<Directory> _sub(String name) async {
    final d = Directory('${(_dir ??= await dirOf()).path}/$name');
    await d.create(recursive: true);
    return d;
  }

  // ------------------------------------------------------------------------------------------------ sending

  /// Prepares one picked file for a message: images through prepare_image (resize, metadata stripped, thumbnail),
  /// then each blob sealed with its own key and written (encrypted) to disk, with an Uploads row so the upload
  /// carries on after a restart. Returns the file's entry for the message, with `upload`/`thumbUpload` ids in place
  /// of the addresses it gets once uploaded.
  Future<Map<String, dynamic>> stage(PickedFile f) async {
    var bytes = f.bytes;
    var type = f.type;
    int? w, h;
    media.Thumb? thumb;
    if (f.isImage) {
      final p = await media.prepareImage(bytes: bytes, mime: f.sniffed!);
      bytes = p.bytes;
      type = p.mime;
      w = p.w;
      h = p.h;
      thumb = p.thumb;
    }
    final main = await _stageBlob(bytes);
    final th = thumb == null ? null : await _stageBlob(thumb.bytes);
    return {
      'upload': main.$1,
      'k': main.$2,
      'name': _nameFor(f.name, type, f.type),
      'type': type,
      'size': bytes.length,
      'w': ?w,
      'h': ?h,
      if (th != null) 'thumbUpload': th.$1,
      if (th != null) 'thumbK': th.$2,
      if (f.alt.trim().isNotEmpty) 'alt': f.alt.trim(),
      if (f.spoiler) 'sp': 1,
    };
  }

  /// A re-encoded picture keeps its name with the new type's extension.
  static String _nameFor(String name, String type, String was) {
    if (type == was) return name;
    final ext = type == 'image/png' ? 'png' : 'jpg';
    final dot = name.lastIndexOf('.');
    return '${dot > 0 ? name.substring(0, dot) : name}.$ext';
  }

  Future<(String, String)> _stageBlob(Uint8List plain) async {
    final sealed = await media.sealFile(plain: plain);
    final id = _id();
    final file = File('${(await _sub('outgoing')).path}/$id.bin');
    await file.writeAsBytes(sealed.blob, flush: true);
    await s.db
        .into(s.db.uploads)
        .insert(
          UploadsCompanion.insert(
            id: id,
            localPath: file.path,
            size: sealed.blob.length,
            sha256: Value(sealed.sha256),
            key: Value(sealed.key),
          ),
        );
    return (id, sealed.key);
  }

  /// Uploads one staged blob (simple up to 8 MiB, resumable above), carrying on where an earlier try stopped.
  /// Returns its `/uploads/` address. The Uploads row's `serverId` holds the server's upload session while it runs
  /// and the address once done.
  Future<String> upload(String id, {void Function(double)? onProgress}) async {
    final u = await (s.db.select(s.db.uploads)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (u == null) throw const UserFacingError('The file to send is gone. Attach it again.');
    if (u.state == 'done' && u.serverId != null) return u.serverId!;
    final blob = await File(u.localPath).readAsBytes();
    final url = blob.length <= chunkedAbove ? await _simple(blob, onProgress) : await _resumable(u, blob, onProgress);
    await (s.db.update(s.db.uploads)..where((t) => t.id.equals(id))).write(
      UploadsCompanion(state: const Value('done'), serverId: Value(url), offset: Value(blob.length)),
    );
    return url;
  }

  Future<String> _simple(Uint8List blob, void Function(double)? onProgress) async {
    final boundary = 'cindrly${_id()}';
    final head = utf8.encode(
      '--$boundary\r\ncontent-disposition: form-data; name="file"; filename="blob.bin"\r\n'
      'content-type: application/octet-stream\r\n\r\n',
    );
    final tail = utf8.encode('\r\n--$boundary--\r\n');
    final body = Uint8List(head.length + blob.length + tail.length)
      ..setAll(0, head)
      ..setAll(head.length, blob)
      ..setAll(head.length + blob.length, tail);
    final r = await transport.send(
      'POST',
      s.api.url('/upload/encrypted'),
      _auth,
      body: body,
      contentType: 'multipart/form-data; boundary=$boundary',
      onSent: (n) => onProgress?.call(min(1, n / body.length)),
    );
    return _url(r);
  }

  Future<String> _resumable(Upload u, Uint8List blob, void Function(double)? onProgress) async {
    var session = u.serverId;
    var offset = 0;
    var chunk = 1024 * 1024;
    if (session != null) {
      final st = await transport.send('GET', s.api.url('/uploads/$session'), _auth);
      if (st.status == 200) {
        offset = (st.json['received'] as num?)?.toInt() ?? 0;
        chunk = (st.json['chunkSize'] as num?)?.toInt() ?? chunk;
      } else {
        session = null;
      }
    }
    if (session == null) {
      final r = await transport.send(
        'POST',
        s.api.url('/uploads'),
        _auth,
        body: utf8.encode(jsonEncode({'size': blob.length})),
        contentType: 'application/json',
      );
      _check(r);
      session = r.json['id'] as String;
      chunk = (r.json['chunkSize'] as num?)?.toInt() ?? chunk;
      offset = (r.json['received'] as num?)?.toInt() ?? 0;
      await (s.db.update(s.db.uploads)..where((t) => t.id.equals(u.id))).write(
        UploadsCompanion(serverId: Value(session), state: const Value('sending')),
      );
    }
    while (offset < blob.length) {
      final from = offset;
      final r = await transport.send(
        'PUT',
        s.api.url('/uploads/$session?offset=$from'),
        _auth,
        body: blob.sublist(from, min(blob.length, from + chunk)),
        contentType: 'application/octet-stream',
        onSent: (n) => onProgress?.call(min(1, (from + n) / blob.length)),
      );
      if (r.status == 409 && r.json['code'] == 'offset_mismatch') {
        offset = (r.json['received'] as num?)?.toInt() ?? offset;
        continue;
      }
      _check(r);
      offset = (r.json['received'] as num?)?.toInt() ?? from;
      await (s.db.update(s.db.uploads)..where((t) => t.id.equals(u.id))).write(UploadsCompanion(offset: Value(offset)));
    }
    final done = await transport.send(
      'POST',
      s.api.url('/uploads/$session/complete'),
      _auth,
      body: utf8.encode(jsonEncode({'sha256': u.sha256})),
      contentType: 'application/json',
    );
    return _url(done);
  }

  String _url(BlobReply r) {
    _check(r);
    final url = r.json['url'];
    if (url is! String || !render.safeAttachmentUrl(url: url)) {
      throw ApiError(502, 'The server answered the upload with something unexpected.');
    }
    return url;
  }

  static void _check(BlobReply r) {
    if (r.status >= 200 && r.status < 300) return;
    final j = r.json;
    throw ApiError(
      r.status,
      j['error'] is String ? j['error'] as String : 'Upload failed (${r.status}).',
      code: j['code'] is String ? j['code'] as String : null,
      retryAfter: int.tryParse(r.headers['retry-after'] ?? ''),
    );
  }

  /// Forgets staged uploads (sent, or the message was discarded): the encrypted copies on disk and the server's
  /// unfinished sessions.
  Future<void> forget(Iterable<String> ids) async {
    for (final id in ids) {
      final u = await (s.db.select(s.db.uploads)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (u == null) continue;
      if (u.state == 'sending' && u.serverId != null) {
        unawaited(transport.send('DELETE', s.api.url('/uploads/${u.serverId}'), _auth).then((_) {}, onError: (_) {}));
      }
      try {
        await File(u.localPath).delete();
      } catch (_) {}
      await (s.db.delete(s.db.uploads)..where((t) => t.id.equals(id))).go();
    }
  }

  // ---------------------------------------------------------------------------------------------- receiving

  final _plain = <String, Uint8List>{};
  int _plainBytes = 0;
  static const _plainBudget = 64 * 1024 * 1024;
  final _loading = <String, Future<Uint8List>>{};

  /// The decrypted bytes of an attachment (or its thumbnail). Only an address clean_payload kept is ever fetched,
  /// and only from this session's own server.
  Future<Uint8List> open(String url, String key, {void Function(double)? onProgress}) {
    final have = _plain.remove(url);
    if (have != null) return Future.value(_plain[url] = have);
    return _loading[url] ??= _open(url, key, onProgress).whenComplete(() {
      // Not `=> remove(...)`: that returns this very future, and whenComplete would wait for itself.
      _loading.remove(url);
    });
  }

  Future<Uint8List> _open(String url, String key, void Function(double)? onProgress) async {
    if (!render.safeAttachmentUrl(url: url)) {
      throw ApiError(400, 'That file isn’t on this server.');
    }
    final blob = await _cached(url) ?? await _download(url);
    final plain = await media.openFile(key: key, blob: blob);
    _plain[url] = plain;
    _plainBytes += plain.length;
    while (_plainBytes > _plainBudget && _plain.length > 1) {
      final first = _plain.keys.first;
      _plainBytes -= _plain.remove(first)!.length;
    }
    return plain;
  }

  Future<Uint8List> _download(String url) async {
    final r = await transport.send('GET', s.origin.resolve(url), _auth);
    if (r.status == 404 || r.status == 410) throw ApiError(r.status, 'This file is no longer available.', code: 'gone');
    _check(r);
    await _store(url, r.bytes);
    return r.bytes;
  }

  Future<Uint8List?> _cached(String url) async {
    final c = await (s.db.select(s.db.fileCache)..where((t) => t.url.equals(url))).getSingleOrNull();
    if (c == null) return null;
    try {
      final b = await File(c.path).readAsBytes();
      await (s.db.update(
        s.db.fileCache,
      )..where((t) => t.url.equals(url))).write(FileCacheCompanion(lastUsed: Value(s.clock.nowMs())));
      return b;
    } catch (_) {
      await (s.db.delete(s.db.fileCache)..where((t) => t.url.equals(url))).go();
      return null;
    }
  }

  Future<void> _store(String url, Uint8List blob) async {
    if (blob.length > cacheBudget ~/ 4) return;
    final f = File('${(await _sub('cache')).path}/${_id()}.bin');
    await f.writeAsBytes(blob);
    await s.db
        .into(s.db.fileCache)
        .insertOnConflictUpdate(
          FileCacheCompanion.insert(url: url, path: f.path, bytes: blob.length, lastUsed: s.clock.nowMs()),
        );
    // Over budget: the least recently used go first.
    final all = await (s.db.select(s.db.fileCache)..orderBy([(t) => OrderingTerm.asc(t.lastUsed)])).get();
    var total = all.fold<int>(0, (a, c) => a + c.bytes);
    for (final c in all) {
      if (total <= cacheBudget) break;
      if (c.url == url) continue;
      total -= c.bytes;
      try {
        await File(c.path).delete();
      } catch (_) {}
      await (s.db.delete(s.db.fileCache)..where((t) => t.url.equals(c.url))).go();
    }
  }

  /// Called with the decrypted buffers [drop] let go of, so the screens can drop their decoded pictures too.
  void Function(List<Uint8List> plain)? onDropped;

  /// A disappearing message's attachments are gone: their decrypted bytes leave memory and their ciphertext the
  /// download cache (file and row).
  Future<void> drop(Iterable<String> urls) async {
    final freed = <Uint8List>[];
    for (final url in urls.toSet()) {
      final p = _plain.remove(url);
      if (p != null) {
        _plainBytes -= p.length;
        freed.add(p);
      }
      final c = await (s.db.select(s.db.fileCache)..where((t) => t.url.equals(url))).getSingleOrNull();
      if (c == null) continue;
      try {
        await File(c.path).delete();
      } catch (_) {}
      await (s.db.delete(s.db.fileCache)..where((t) => t.url.equals(url))).go();
    }
    if (freed.isNotEmpty) onDropped?.call(freed);
  }

  /// Tests: whether the decrypted bytes of [url] are held in memory.
  bool holdsPlain(String url) => _plain.containsKey(url);

  /// Full-size bytes for an attachment entry.
  Future<Uint8List> openFile(FileRef f, {void Function(double)? onProgress}) => f.key == null
      ? Future.error(ApiError(400, 'This file has no key.'))
      : open(f.url, f.key!, onProgress: onProgress);

  /// The thumbnail when there is one, else the file itself.
  Future<Uint8List> openThumb(FileRef f) =>
      f.thumbUrl != null && (f.thumbKey ?? f.key) != null ? open(f.thumbUrl!, (f.thumbKey ?? f.key)!) : openFile(f);
}

/// Whether a transport can carry bytes for this session (the app's own; tests hand a fake).
BlobTransport blobTransportFor(HttpTransport t) =>
    t is IoTransport ? IoBlobTransport(t.client) : const NoBlobTransport();
