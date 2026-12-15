// What the message list shows for one stored message (M4 spec §5.4): the Messages row with its cleaned payload read
// once. Everything here came out of cindrly-render's clean_payload (or the outbox's own build_payload), so a field
// that is present is one the web would show too.
import 'dart:convert';

import '../store/database.dart';
import '../sync/registry.dart' show asInt, asList, asMap, asStr;

/// One attachment (attachments.js cleanFiles): its `/uploads/` address, file key, name, type, size, picture size,
/// thumbnail, alt text and spoiler flag.
class FileRef {
  const FileRef({
    required this.url,
    required this.name,
    required this.type,
    required this.size,
    this.key,
    this.w,
    this.h,
    this.thumbUrl,
    this.thumbKey,
    this.alt,
    this.spoiler = false,
  });

  factory FileRef.fromJson(Map<String, dynamic> f) {
    final th = asMap(f['th']);
    return FileRef(
      url: asStr(f['url']) ?? '',
      name: asStr(f['name']) ?? '',
      type: asStr(f['type']) ?? '',
      size: asInt(f['size']) ?? 0,
      key: asStr(f['k']),
      w: asInt(f['w']),
      h: asInt(f['h']),
      thumbUrl: asStr(th['url']),
      thumbKey: asStr(th['k']),
      alt: asStr(f['alt']),
      spoiler: f['sp'] == 1,
    );
  }

  final String url, name, type;
  final int size;
  final String? key;
  final int? w, h;
  final String? thumbUrl, thumbKey;
  final String? alt;
  final bool spoiler;

  /// web mediaKind: pictures shown inline (SVG never is: it is sent and shown as a file).
  bool get isImage => const {'image/png', 'image/jpeg', 'image/gif', 'image/webp'}.contains(type.toLowerCase());
  bool get isAudio => type.toLowerCase().startsWith('audio/');
}

/// A link preview card the sender's app made (linkpreview.js; kept by clean_links: only for a URL the text links,
/// with its picture inline as base64, never fetched).
class LinkCard {
  const LinkCard({
    required this.url,
    required this.title,
    required this.desc,
    required this.site,
    this.image,
    this.imageW,
    this.imageH,
  });
  final String url, title, desc, site;
  final String? image;
  final int? imageW, imageH;
}

/// A poll (`p`): shown with its question and "Vote in a newer app" (polls are P1).
class PollInfo {
  const PollInfo(this.question, this.options);
  final String question;
  final List<String> options;
}

class Reaction {
  const Reaction(this.emoji, this.userIds);
  final String emoji;
  final List<String> userIds;
  bool mine(String me) => userIds.contains(me);
}

/// How a row reads: opened, could not be opened, needs a newer app, or (own) not sent yet / failed to send.
enum MessageState { ok, failed, unknownFormat, sending, sendFailed }

class MessageView {
  MessageView(this.row) : _p = _payload(row.payload);

  final Message row;
  final Map<String, dynamic> _p;

  static Map<String, dynamic> _payload(String? json) {
    if (json == null) return const {};
    try {
      return asMap(jsonDecode(json));
    } catch (_) {
      return const {};
    }
  }

  String get id => row.id;
  String get conversationId => row.conversationId;
  String get authorId => row.authorId;
  String? get serverId => row.serverId;
  bool get isDm => row.kind == 'd';
  DateTime get createdAt => DateTime.fromMillisecondsSinceEpoch(row.createdAt);
  bool get edited => row.editedAt != null;
  String? get replyTo => row.replyTo;
  String? get threadId => row.threadId;

  MessageState get state => switch (row.state) {
    'failed' => MessageState.failed,
    'unknownFormat' => MessageState.unknownFormat,
    'sendFailed' => MessageState.sendFailed,
    _ when row.pending => MessageState.sending,
    _ => MessageState.ok,
  };

  /// Opened and readable (the text and files below are worth showing).
  bool get readable => state == MessageState.ok || state == MessageState.sending || state == MessageState.sendFailed;

  /// Still waiting to be opened (no key for its epoch yet): drawn as "could not be decrypted" until it does.
  bool get unopened => state == MessageState.ok && row.payload == null && row.body == null;

  String get text => asStr(_p['t']) ?? row.body ?? '';

  /// A legacy (server-readable) or bot message: tagged "not end-to-end encrypted".
  bool get legacy => _p['legacy'] == 1 || row.format == 'legacy';

  List<FileRef> get files => [
    for (final f in asList(_p['f']))
      if (asStr(asMap(f)['url']) != null) FileRef.fromJson(asMap(f)),
  ];

  List<LinkCard> get links => [
    for (final l in asList(_p['l']))
      LinkCard(
        url: asStr(asMap(l)['url']) ?? '',
        title: asStr(asMap(l)['title']) ?? '',
        desc: asStr(asMap(l)['desc']) ?? '',
        site: asStr(asMap(l)['site']) ?? '',
        image: asStr(asMap(asMap(l)['img'])['data']),
        imageW: asInt(asMap(asMap(l)['img'])['w']),
        imageH: asInt(asMap(asMap(l)['img'])['h']),
      ),
  ];

  PollInfo? get poll {
    final p = asMap(_p['p']);
    if (p.isEmpty) return null;
    return PollInfo(asStr(p['q']) ?? '', [
      for (final o in asList(p['o'])) asStr(o) ?? asStr(asMap(o)['t']) ?? '',
    ]);
  }

  /// A comment on one photo of the message it replies to (`ph`): shown as a normal reply.
  bool get photoComment => _p['ph'] is Map;

  /// Scheduled by its sender (`sch`), and when it was due (binding `ts`).
  bool get scheduled => row.sch;
  DateTime? get scheduledFor {
    final ts = asInt(asMap(_p['b'])['ts']);
    return scheduled && ts != null && ts > 0 ? DateTime.fromMillisecondsSinceEpoch(ts) : null;
  }

  /// The disappearing deadline (server clock ms), the earlier of the server's and the payload's own.
  int? get expiresAt => row.expiresAt;

  /// The binding/version payload (`b`), kept for edits.
  String? get payloadJson => row.payload;

  List<Reaction> get reactions {
    try {
      return [
        for (final e in asList(jsonDecode(row.reactions)))
          Reaction(asStr(asMap(e)['emoji']) ?? '', asList(asMap(e)['userIds']).whereType<String>().toList()),
      ];
    } catch (_) {
      return const [];
    }
  }

  bool get bindingMismatch => row.bindingFlag == 'mismatch';
}
