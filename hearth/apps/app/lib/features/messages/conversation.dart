// The conversation pane (M4 spec M1, M2, M5): header, message list, composer. One per open conversation, keyed by it,
// so switching conversations starts a fresh controller (the draft is in the database).
import 'dart:async';

import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm;
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/shell/placeholders.dart' show PaneHeader;
import '../../core/store/database.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../composer/composer.dart';
import 'controller.dart';
import 'message_list.dart';

/// What the header and welcome show about a conversation, from the database.
class ConversationInfo {
  const ConversationInfo({required this.title, this.topic, this.serverName, this.userId, this.memberIds = const []});
  final String title;
  final String? topic;
  final String? serverName;

  /// A DM's other person.
  final String? userId;

  /// A group's people (for the stacked avatars).
  final List<String> memberIds;
}

Stream<ConversationInfo> conversationInfo(Session s, ConversationRef c) async* {
  switch (c) {
    case ChannelRef(:final serverId, :final channelId):
      final ch = s.db.select(s.db.channels)..where((t) => t.id.equals(channelId));
      await for (final row in ch.watchSingleOrNull()) {
        final srv = await (s.db.select(s.db.servers)..where((t) => t.id.equals(serverId))).getSingleOrNull();
        yield ConversationInfo(title: row?.name ?? 'channel', topic: row?.topic, serverName: srv?.name);
      }
    case GroupRef(:final serverId):
      final srv = s.db.select(s.db.servers)..where((t) => t.id.equals(serverId));
      await for (final row in srv.watchSingleOrNull()) {
        final members = await (s.db.select(s.db.members)..where((t) => t.serverId.equals(serverId))).get();
        final ids = [
          for (final m in members)
            if (m.userId != s.userId) m.userId,
        ];
        var title = row?.name ?? '';
        if (title.isEmpty) {
          final names = [for (final id in ids.take(3)) (await s.users.get(id))?.shownName ?? 'Someone'];
          title = names.isEmpty ? 'Group' : names.join(', ');
        }
        yield ConversationInfo(title: title, memberIds: ids);
      }
    case DmRef(:final dmId):
      final dm = await (s.db.select(s.db.dms)..where((t) => t.id.equals(dmId))).getSingleOrNull();
      final uid = dm?.userId;
      if (uid == null) {
        yield const ConversationInfo(title: 'Direct message');
        return;
      }
      await for (final u in s.users.watch(uid)) {
        yield ConversationInfo(title: u?.shownName ?? 'Unknown user', userId: uid);
      }
  }
}

class ConversationPane extends StatefulWidget {
  const ConversationPane({super.key, required this.conversation, this.jumpTo});
  final ConversationRef conversation;
  final String? jumpTo;

  @override
  State<ConversationPane> createState() => _ConversationPaneState();
}

class _ConversationPaneState extends State<ConversationPane> {
  ConversationController? _c;
  StreamSubscription<List<Channel>>? _channels;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    final s = SessionScope.of(context);
    final c = _c = ConversationController(s, widget.conversation);
    final serverId = switch (widget.conversation) {
      ChannelRef(:final serverId) || GroupRef(:final serverId) => serverId,
      DmRef() => null,
    };
    if (serverId != null) {
      _channels = (s.db.select(s.db.channels)..where((t) => t.serverId.equals(serverId))).watch().listen((rows) {
        c.channelNames = {for (final r in rows) r.id: r.name};
      });
    }
  }

  @override
  void dispose() {
    unawaited(_channels?.cancel());
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final c = _c!;
    return StreamBuilder<ConversationInfo>(
      stream: conversationInfo(s, widget.conversation),
      builder: (context, snap) {
        final info = snap.data ?? const ConversationInfo(title: '');
        final placeholder = switch (widget.conversation) {
          DmRef() => 'Message @${info.title}',
          GroupRef() => 'Message ${info.title}',
          ChannelRef() => 'Message #${info.title}',
        };
        return Column(
          key: Key('conversation-${widget.conversation.id}'),
          children: [
            ConversationHeader(conversation: widget.conversation, info: info),
            Expanded(
              child: MessageList(
                controller: c,
                jumpTo: widget.jumpTo,
                welcome: Welcome(conversation: widget.conversation, info: info),
              ),
            ),
            Composer(controller: c, placeholder: placeholder),
          ],
        );
      },
    );
  }
}

class ConversationHeader extends StatelessWidget {
  const ConversationHeader({super.key, required this.conversation, required this.info});
  final ConversationRef conversation;
  final ConversationInfo info;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final t = context.tokens;
    final phone = FormFactor.of(context).isPhone;
    final text = CindrlyText(t, phone: phone);
    final controls = ShellScope.maybeOf(context);
    final Widget lead = switch (conversation) {
      ChannelRef() => Icon(CindrlyIcons.hash, color: t.muted, size: 22),
      DmRef() => CindrlyAvatar(name: info.title, id: info.userId ?? '', size: 26),
      GroupRef() => _Stacked(ids: info.memberIds),
    };
    final subtitle = phone ? info.serverName : null;
    return PaneHeader(
      leading: phone ? IconBtn(icon: CindrlyIcons.back, label: 'Back', onPressed: s.nav.back) : null,
      trailing: [
        ?s.registries.headerSlots.build(HeaderSlot.encryption, context, conversation),
        ?s.registries.headerSlots.build(HeaderSlot.call, context, conversation),
        if (controls != null && conversation is! DmRef)
          ValueListenableBuilder<bool>(
            valueListenable: controls.membersOpen,
            builder: (context, open, _) => IconBtn(
              key: const Key('toggle-members'),
              icon: CindrlyIcons.people,
              label: open ? 'Hide member list' : 'Show member list',
              color: open ? t.text : null,
              onPressed: () => controls.toggleMembers(),
            ),
          ),
        PopupMenuButton<String>(
          tooltip: 'More',
          icon: Icon(CindrlyIcons.more, color: t.text2),
          onSelected: (v) {
            if (v == 'read') {
              unawaited(_markRead(s));
            }
          },
          itemBuilder: (_) => const [PopupMenuItem(value: 'read', child: Text('Mark as read'))],
        ),
      ],
      child: Row(
        children: [
          lead,
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(info.title, style: text.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (subtitle != null) Text(subtitle, style: text.meta, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (!phone && info.topic != null && info.topic!.isNotEmpty) ...[
            Container(width: 1, height: 22, color: t.line2, margin: const EdgeInsets.symmetric(horizontal: 12)),
            Expanded(
              child: Text(
                info.topic!,
                style: text.small.copyWith(color: t.muted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _markRead(Session s) async {
    final last =
        await (s.db.select(s.db.messages)
              ..where((t) => t.conversationId.equals(conversation.id) & t.pending.equals(false))
              ..orderBy([(t) => OrderingTerm.desc(t.id)])
              ..limit(1))
            .getSingleOrNull();
    if (last != null) await s.service<ListsActions>().markRead(conversation, last.id);
  }
}

class _Stacked extends StatelessWidget {
  const _Stacked({required this.ids});
  final List<String> ids;
  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final show = ids.take(3).toList();
    return SizedBox(
      width: 26.0 + 12 * (show.isEmpty ? 0 : show.length - 1),
      height: 26,
      child: Stack(
        children: [
          for (var i = 0; i < show.length; i++)
            Positioned(
              left: 12.0 * i,
              child: StreamBuilder<UserInfo?>(
                stream: s.users.watch(show[i]),
                builder: (context, snap) => CindrlyAvatar(name: snap.data?.shownName ?? '?', id: show[i], size: 26),
              ),
            ),
        ],
      ),
    );
  }
}

/// The start of a conversation (app.js welcomeBlock).
class Welcome extends StatelessWidget {
  const Welcome({super.key, required this.conversation, required this.info});
  final ConversationRef conversation;
  final ConversationInfo info;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    final (Widget pic, String title, String line, String note) = switch (conversation) {
      DmRef() => (
        CindrlyAvatar(name: info.title, id: info.userId ?? '', size: 72),
        info.title,
        'This is the start of your conversation with ${info.title}.',
        'Messages and files here are end-to-end encrypted. Only the two of you can read them.',
      ),
      GroupRef() => (
        _Stacked(ids: info.memberIds),
        info.title,
        'This is the start of your group.',
        'End-to-end encrypted. Only people in this group can read it.',
      ),
      ChannelRef() => (
        Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(color: t.s3, shape: BoxShape.circle),
          child: Icon(CindrlyIcons.hash, size: 40, color: t.text),
        ),
        'Welcome to #${info.title}',
        info.topic?.isNotEmpty == true ? info.topic! : 'This is the start of the channel.',
        'End-to-end encrypted. Only members of this server can read it.',
      ),
    };
    return Padding(
      key: const Key('welcome'),
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          pic,
          const SizedBox(height: 10),
          Text(title, style: text.display),
          const SizedBox(height: 4),
          Text(line, style: text.body.copyWith(color: t.text2)),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(CindrlyIcons.lock, size: 14, color: t.muted),
              const SizedBox(width: 6),
              Flexible(child: Text(note, style: text.meta)),
            ],
          ),
        ],
      ),
    );
  }
}
