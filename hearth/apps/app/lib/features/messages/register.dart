// MESSAGES's entry point (M4 spec §8.3). Called once per session from lib/app/bootstrap.dart, after LISTS: builds
// the session's MessagesService (history, outbox, typing, attachments, the disappearing sweep) and registers the
// conversation pane for channels, DMs, group chats and jumps to a message. The pane reads TRUST through
// TrustPort / ContentFilterPort, the composer gates, header slots and decorators, and LISTS through ListsActions.
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/contracts/contracts.dart';
import '../../core/messages/files.dart';
import '../../core/messages/service.dart';
import 'conversation.dart';
import 'links.dart';

/// Where an account's encrypted outgoing blobs and download cache live: inside the account's own folder (next to its
/// database), so signing out, a revoked session or a deleted account takes them with it. Tests set a temporary one.
Future<Directory> Function(Session s) messagesDir = (s) async {
  final base = await getApplicationSupportDirectory();
  return Directory('${base.path}/accounts/${s.accountKey}/messages');
};

/// The byte transport for attachments. The session's own pinned client by default; tests hand a fake.
BlobTransport Function(Session s) messagesBlobs = (s) => blobTransportFor(s.api.transport);

void registerMessages(Session s) {
  final svc = MessagesService(s, blobs: messagesBlobs(s), dir: () => messagesDir(s));
  // Decoded pictures of attachments that disappeared leave Flutter's image cache too (Image.memory keys them by the
  // very buffer Files handed out).
  svc.files.onDropped = (freed) {
    for (final b in freed) {
      PaintingBinding.instance.imageCache.evict(MemoryImage(b), includeLive: true);
    }
  };
  s.provide<MessagesService>(svc);
  s.provide<LinkOpener>(const SystemLinkOpener());
  svc.start();
  s.onClose(svc.dispose);
  s.registries.panes.main(
    (l) => l is ChannelLocation || l is DmLocation || l is GroupLocation || l is MessageLocation,
    (context, l) {
      final (ref, jump) = switch (l) {
        ChannelLocation(:final ref) || DmLocation(:final ref) || GroupLocation(:final ref) => (ref, null),
        MessageLocation(:final conversation, :final messageId) => (conversation, messageId),
        _ => throw StateError('not a conversation: $l'),
      };
      return ConversationPane(key: ValueKey(ref), conversation: ref, jumpTo: jump);
    },
  );
}
