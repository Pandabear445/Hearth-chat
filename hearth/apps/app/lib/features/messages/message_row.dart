// One message (M4 spec M3, M4, M7, M9, M11, M12): avatar and name (or grouped under the one before), time, body
// through cindrly-render, attachments, link preview cards, reactions, the reply line above, and the small flags.
// The placeholders of §2.4 are drawn from the row's open state only. Actions: the hover toolbar and right-click menu
// on desktop, a long-press sheet and swipe right to reply on phones.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/messages/models.dart';
import '../../core/messages/service.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../attachments/attachments.dart';
import 'body.dart';
import 'controller.dart';
import 'links.dart';

/// The emoji offered first (the picker's top row; the web's quick reactions).
const quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🎉', '🔥', '👀'];

/// A small unicode picker (custom server emoji are render-only in M4).
const pickerEmoji = [
  '👍',
  '👎',
  '❤️',
  '🧡',
  '💛',
  '💚',
  '💙',
  '💜',
  '😀',
  '😃',
  '😄',
  '😁',
  '😆',
  '😅',
  '😂',
  '🤣',
  '🙂',
  '🙃',
  '😉',
  '😊', //
  '😇',
  '🥰',
  '😍',
  '🤩',
  '😘',
  '😋',
  '😛',
  '😜',
  '🤪',
  '🤔',
  '🤨',
  '😐',
  '😑',
  '😶',
  '🙄',
  '😏',
  '😬',
  '😮',
  '😯',
  '😲', //
  '😳',
  '🥺',
  '😢',
  '😭',
  '😤',
  '😠',
  '😡',
  '🤯',
  '😱',
  '😴',
  '🤤',
  '😷',
  '🤒',
  '🤕',
  '🤮',
  '🥳',
  '😎',
  '🤓',
  '🧐',
  '👋', //
  '👌', '✌️', '🤞', '🤝', '👏', '🙌', '🙏', '💪', '👀', '🎉', '🎊', '🔥', '✨', '⭐', '💯', '✅', '❌', '❓', '❗', '💤', //
];

Future<String?> pickEmoji(BuildContext context) => showCindrlyModal<String>(
  context,
  title: 'Pick an emoji',
  builder: (c) => Wrap(
    spacing: 4,
    runSpacing: 4,
    children: [
      for (final e in pickerEmoji)
        InkWell(
          key: Key('emoji-$e'),
          borderRadius: BorderRadius.circular(Sizes.rSm),
          onTap: () => Navigator.pop(c, e),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Center(child: Text(e, style: const TextStyle(fontSize: 22))),
          ),
        ),
    ],
  ),
);

String clockTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String fullDate(DateTime d) => formatStamp(d.millisecondsSinceEpoch ~/ 1000, 'F');

/// "Disappears in 3 h" (disappear.js timeLeft wording).
String disappearsIn(int ms) {
  final s = ms ~/ 1000;
  if (s < 60) return 'Disappears in under a minute';
  if (s < 3600) return 'Disappears in ${s ~/ 60} min';
  if (s < 86400) return 'Disappears in ${s ~/ 3600} h';
  return 'Disappears in ${s ~/ 86400} d';
}

class MessageRow extends StatefulWidget {
  const MessageRow({
    super.key,
    required this.m,
    required this.controller,
    this.grouped = false,
    this.reply,
    this.highlight = false,
  });

  final MessageView m;
  final ConversationController controller;
  final bool grouped;

  /// The message this one replies to, when stored here.
  final MessageView? reply;
  final bool highlight;

  @override
  State<MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<MessageRow> {
  bool _hover = false;
  double _drag = 0;
  TapGestureRecognizer? _learn;

  @override
  void dispose() {
    _learn?.dispose();
    super.dispose();
  }

  bool _showFiltered = false;

  MessageView get m => widget.m;
  ConversationController get c => widget.controller;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final t = context.tokens;
    final ff = FormFactor.of(context);
    final phone = ff.isPhone;
    final text = CindrlyText(t, phone: phone);
    final gutter = phone ? 40.0 : 56.0;
    final own = m.authorId == s.userId;
    final sending = m.state == MessageState.sending || m.state == MessageState.sendFailed;
    Widget row;
    try {
      row = _content(context, s, text, gutter, own);
    } catch (_) {
      // One row that can't be drawn never breaks the list (§5.6); only its id is logged.
      debugPrint('message row ${m.id}: could not draw');
      row = Padding(
        padding: EdgeInsets.only(left: gutter),
        child: Text('Couldn’t show this message', style: text.meta),
      );
    }
    final body = Container(
      key: Key('msg-${m.id}'),
      color: widget.highlight ? t.accent.withValues(alpha: .10) : (_hover && !phone ? t.hover : null),
      padding: EdgeInsets.only(left: phone ? 12 : 16, right: phone ? 12 : 48, top: widget.grouped ? 1 : 10, bottom: 1),
      child: row,
    );
    final actions = !sending && m.readable;
    return Semantics(
      container: true,
      // A grouped row has no name line or time of its own; its text can be a separate node (a link splits it), so
      // the row itself still says what it is.
      label: widget.grouped ? 'Message at ${clockTime(m.createdAt)}' : null,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          // The whole row answers (a long-press beside short text too), not only where something is drawn.
          behavior: HitTestBehavior.opaque,
          onLongPress: actions || sending ? () => _sheet(context, s) : null,
          onSecondaryTapUp: actions && !phone ? (d) => _menu(context, s, d.globalPosition) : null,
          onHorizontalDragUpdate: phone && actions
              ? (d) => setState(() => _drag = (_drag + d.delta.dx).clamp(0, 80))
              : null,
          onHorizontalDragEnd: phone && actions
              ? (_) {
                  if (_drag > 56) c.reply(m);
                  setState(() => _drag = 0);
                }
              : null,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Transform.translate(offset: Offset(_drag, 0), child: body),
              if (_drag > 0)
                Positioned(
                  left: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Opacity(
                      opacity: (_drag / 56).clamp(0, 1),
                      child: Icon(Icons.reply, color: t.accentInk),
                    ),
                  ),
                ),
              if (_hover && actions && !phone) Positioned(right: 16, top: -14, child: _toolbar(context, s)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Session s, CindrlyText text, double gutter, bool own) {
    final svc = s.service<MessagesService>();
    final filter = s.service<ContentFilterPort>();
    final verdict = m.readable && m.text.isNotEmpty ? filter.check(m.id, m.text, m.serverId) : FilterVerdict.none;
    final hidden = verdict.action == FilterAction.hide && !_showFiltered;
    final blurred = verdict.action == FilterAction.blur && !_showFiltered;

    final head = <Widget>[];
    if (m.replyTo != null) head.add(_ReplyLine(gutter: gutter, reply: widget.reply, controller: c));

    final main = <Widget>[];
    if (!widget.grouped || m.replyTo != null) main.add(_NameLine(m: m, text: text));

    if (hidden) {
      main.add(
        _placeholder(
          context,
          CindrlyIcons.eyeOff,
          'Hidden by your word filter',
          action: ('Show', () => setState(() => _showFiltered = true)),
        ),
      );
    } else {
      main.addAll(_body(context, s, svc, text, blurred));
    }

    final decorations = s.registries.decorators.build(
      context,
      MessageDecorationContext(messageId: m.id, authorId: m.authorId, conversation: c.ref),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...head,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: gutter,
              child: widget.grouped && m.replyTo == null
                  ? (_hover
                        ? Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(clockTime(m.createdAt), style: text.meta.copyWith(fontSize: 10.5)),
                          )
                        : null)
                  : Align(
                      alignment: Alignment.topLeft,
                      child: _Avatar(userId: m.authorId, serverId: m.serverId, size: gutter == 56 ? 40 : 32),
                    ),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [...main, ...decorations]),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _body(BuildContext context, Session s, MessagesService svc, CindrlyText text, bool blurred) {
    final t = context.tokens;
    switch (m.state) {
      case MessageState.unknownFormat:
        return [
          _placeholder(
            context,
            CindrlyIcons.info,
            'This message needs a newer version of Cindrly.',
            action: ('Learn more', () => _learnMore(context)),
            key: const Key('needs-newer'),
          ),
        ];
      case MessageState.failed:
        return [
          _placeholder(
            context,
            CindrlyIcons.lock,
            'This message could not be decrypted on this device.',
            key: const Key('cant-decrypt'),
          ),
        ];
      case _:
        break;
    }
    if (m.unopened) {
      return [_placeholder(context, CindrlyIcons.lock, 'Waiting for this message’s key…', key: const Key('no-key'))];
    }
    final out = <Widget>[];
    final words = m.text;
    if (words.isNotEmpty) {
      final nodes = svc.render.nodes(words, me: s.username, everyone: !m.isDm);
      final jumbo = svc.render.jumbo(words);
      Widget b = MessageBody(
        nodes: nodes,
        jumbo: jumbo,
        style: text.message.copyWith(color: m.state == MessageState.sending ? t.muted : null),
        resolvers: BodyResolvers(
          onLink: (url) => tapLink(context, s, url),
          channel: (id) => c.channelNames[id],
          onChannel: (id) => _goChannel(s, id),
        ),
      );
      if (blurred) {
        b = GestureDetector(
          onTap: () => setState(() => _showFiltered = true),
          child: Semantics(
            label: 'Blurred by your word filter, tap to show',
            child: ExcludeSemantics(
              child: ImageFiltered(imageFilter: _blur, child: b),
            ),
          ),
        );
      }
      out.add(b);
    }
    final poll = m.poll;
    if (poll != null) out.add(_PollCard(poll: poll));
    final files = m.files;
    if (files.isNotEmpty) out.add(MessageFiles(files: files, pending: m.state != MessageState.ok));
    for (final l in m.links) {
      out.add(_LinkCardView(card: l, host: cardHost(s, l.url), onTap: () => tapLink(context, s, l.url)));
    }
    final flags = _flags(context, s, text);
    if (flags.isNotEmpty) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Wrap(spacing: 10, children: flags),
        ),
      );
    }
    final reactions = m.reactions;
    if (reactions.isNotEmpty && m.state == MessageState.ok) {
      out.add(_Reactions(m: m, reactions: reactions, controller: c));
    }
    if (m.state == MessageState.sendFailed) out.add(_SendFailed(m: m, controller: c));
    if (m.state == MessageState.sending && files.isNotEmpty) out.add(_Uploading(m: m, controller: c));
    return out;
  }

  static final _blur = ImageFilterBlur.sigma(6);

  void _goChannel(Session s, String id) {
    s.db.select(s.db.channels).get().then((rows) {
      final ch = rows.where((x) => x.id == id).firstOrNull;
      if (ch != null) s.nav.go(ChannelLocation(ch.serverId, ch.id));
    });
  }

  List<Widget> _flags(BuildContext context, Session s, CindrlyText text) {
    final t = context.tokens;
    final out = <Widget>[];
    if (m.threadId != null) out.add(_flag(t, text, Icons.forum_outlined, 'in a thread'));
    if (m.scheduled) {
      final due = m.scheduledFor;
      out.add(_flag(t, text, Icons.schedule, due == null ? 'scheduled' : 'scheduled for ${clockTime(due)}'));
    }
    final exp = m.expiresAt;
    if (exp != null) {
      out.add(_Countdown(deadline: exp, nowMs: s.clock.nowMs, text: text));
    }
    if (m.legacy) out.add(_flag(t, text, CindrlyIcons.lockOpen, 'not end-to-end encrypted'));
    if (m.bindingMismatch) {
      out.add(
        StreamBuilder<BindingFlag?>(
          stream: s.service<TrustPort>().bindingFlag(m.id),
          builder: (context, snap) => snap.data == null
              ? const SizedBox.shrink()
              : _flag(
                  t,
                  text,
                  CindrlyIcons.warning,
                  snap.data == BindingFlag.mismatch
                      ? 'doesn’t match where it was sent'
                      : 'not bound to this conversation',
                  color: t.danger,
                ),
        ),
      );
    }
    return out;
  }

  static Widget _flag(CindrlyTokens t, CindrlyText text, IconData icon, String words, {Color? color}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: color ?? t.muted),
      const SizedBox(width: 4),
      Text(words, style: text.meta.copyWith(color: color)),
    ],
  );

  Widget _placeholder(BuildContext context, IconData icon, String words, {(String, VoidCallback)? action, Key? key}) {
    final t = context.tokens;
    final text = CindrlyText(t);
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3, right: 6),
            child: Icon(icon, size: 16, color: t.muted),
          ),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: words),
                  if (action != null) ...[
                    const TextSpan(text: '  '),
                    TextSpan(
                      text: action.$1,
                      style: text.label.copyWith(color: t.accentInk, fontStyle: FontStyle.normal),
                      recognizer: _learn ??= (TapGestureRecognizer()..onTap = action.$2),
                    ),
                  ],
                ],
              ),
              style: text.message.copyWith(color: t.muted, fontStyle: FontStyle.italic),
            ),
          ),
        ],
      ),
    );
  }

  void _learnMore(BuildContext context) => showCindrlyModal<void>(
    context,
    title: 'Needs a newer version',
    builder: (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'This message was written in a format this version of Cindrly doesn’t read yet. '
          'It is still end-to-end encrypted, and nothing was lost: update the app to see it.',
          style: CindrlyText(c.tokens).body.copyWith(color: c.tokens.text2),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
        ),
      ],
    ),
  );

  // ------------------------------------------------------------------------------------------------ actions

  List<(String, IconData, VoidCallback, bool)> _items(BuildContext context, Session s) {
    final own = m.authorId == s.userId;
    final extra = s.registries.messageActions.forMessage(
      MessageActionContext(messageId: m.id, conversation: c.ref, authorId: m.authorId, own: own),
    );
    return [
      ('Add reaction', Icons.add_reaction_outlined, () => _react(context), false),
      ('Reply', Icons.reply, () => c.reply(m), false),
      if (m.text.isNotEmpty) ('Copy text', Icons.copy, () => c.copyText(context, m), false),
      if (own && m.readable && m.poll == null) ('Edit', Icons.edit_outlined, () => c.edit(m), false),
      ('Copy link', Icons.link, () => c.copyLink(context, m), false),
      for (final a in extra)
        (
          a.label,
          a.icon ?? CindrlyIcons.more,
          () => unawaited(
            a.run(context, MessageActionContext(messageId: m.id, conversation: c.ref, authorId: m.authorId, own: own)),
          ),
          a.danger,
        ),
      // The server decides who else may delete (Manage Messages); a refusal says so.
      ('Delete', Icons.delete_outline, () => c.delete(context, m), true),
    ];
  }

  Future<void> _react(BuildContext context) async {
    final e = await pickEmoji(context);
    if (e != null && context.mounted) await c.react(context, m, e);
  }

  Widget _toolbar(BuildContext context, Session s) {
    final t = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: t.elev,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(Sizes.rSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final e in quickReactions.take(3))
            InkWell(
              onTap: () => c.react(context, m, e),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Text(e, style: const TextStyle(fontSize: 16)),
              ),
            ),
          IconBtn(icon: Icons.add_reaction_outlined, label: 'Add reaction', size: 18, onPressed: () => _react(context)),
          IconBtn(icon: Icons.reply, label: 'Reply', size: 18, onPressed: () => c.reply(m)),
          Builder(
            builder: (bc) => IconBtn(
              icon: CindrlyIcons.more,
              label: 'More',
              size: 18,
              onPressed: () {
                final box = bc.findRenderObject() as RenderBox?;
                final at = box == null ? Offset.zero : box.localToGlobal(box.size.bottomLeft(Offset.zero));
                _menu(context, s, at);
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _menu(BuildContext context, Session s, Offset at) async {
    final items = _items(context, s);
    final t = context.tokens;
    final i = await showMenu<int>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [
        for (var k = 0; k < items.length; k++)
          PopupMenuItem(
            value: k,
            child: Row(
              children: [
                Icon(items[k].$2, size: 18, color: items[k].$4 ? t.danger : t.text2),
                const SizedBox(width: 10),
                Text(items[k].$1, style: TextStyle(color: items[k].$4 ? t.danger : null)),
              ],
            ),
          ),
      ],
    );
    if (i != null) items[i].$3();
  }

  Future<void> _sheet(BuildContext context, Session s) async {
    final t = context.tokens;
    if (m.state == MessageState.sending || m.state == MessageState.sendFailed) return;
    final items = _items(context, s);
    final i = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      // Scrolls in a short window instead of overflowing, so every action stays reachable.
      isScrollControlled: true,
      builder: (sc) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final e in quickReactions.take(6))
                    InkWell(
                      onTap: () {
                        Navigator.pop(sc);
                        unawaited(c.react(context, m, e));
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(e, style: const TextStyle(fontSize: 24)),
                      ),
                    ),
                ],
              ),
            ),
            for (var k = 0; k < items.length; k++)
              ListTile(
                leading: Icon(items[k].$2, color: items[k].$4 ? t.danger : t.text2),
                title: Text(items[k].$1, style: TextStyle(color: items[k].$4 ? t.danger : null)),
                onTap: () => Navigator.pop(sc, k),
              ),
          ],
        ),
      ),
    );
    if (i != null) items[i].$3();
  }
}

/// ImageFilter.blur, named for the word filter's blur.
abstract final class ImageFilterBlur {
  static ImageFilter sigma(double s) => ImageFilter.blur(sigmaX: s, sigmaY: s);
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.userId, this.serverId, required this.size});
  final String userId;
  final String? serverId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    return StreamBuilder<UserInfo?>(
      stream: s.users.watch(userId, serverId: serverId),
      builder: (context, snap) => GestureDetector(
        onTap: () => s.nav.openOverlay(ProfileLocation(userId)),
        child: CindrlyAvatar(name: snap.data?.shownName ?? '?', id: userId, size: size),
      ),
    );
  }
}

class _NameLine extends StatelessWidget {
  const _NameLine({required this.m, required this.text});
  final MessageView m;
  final CindrlyText text;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    return StreamBuilder<UserInfo?>(
      stream: s.users.watch(m.authorId, serverId: m.serverId),
      builder: (context, snap) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 8,
        children: [
          GestureDetector(
            onTap: () => s.nav.openOverlay(ProfileLocation(m.authorId)),
            child: Text(snap.data?.shownName ?? 'Unknown user', style: text.messageName),
          ),
          Tooltip(
            message: fullDate(m.createdAt),
            child: Text(_when(m.createdAt), style: text.meta),
          ),
          if (m.edited) Text('(edited)', style: text.meta),
        ],
      ),
    );
  }

  static String _when(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    if (day == today) return 'Today at ${clockTime(d)}';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday at ${clockTime(d)}';
    return '${d.month}/${d.day}/${d.year} ${clockTime(d)}';
  }
}

/// The line above a reply: who it answers and the start of what they said (inline render), or the web's words when
/// the original is not here.
class _ReplyLine extends StatelessWidget {
  const _ReplyLine({required this.gutter, required this.reply, required this.controller});
  final double gutter;
  final MessageView? reply;
  final ConversationController controller;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final t = context.tokens;
    final text = CindrlyText(t);
    final r = reply;
    Widget words;
    if (r == null) {
      words = Text(
        'Original message was deleted or isn’t loaded',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: text.meta.copyWith(fontStyle: FontStyle.italic),
      );
    } else if (!r.readable || r.text.isEmpty) {
      words = Text(
        'Attachment or encrypted message',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: text.meta.copyWith(fontStyle: FontStyle.italic),
      );
    } else {
      words = Text(
        s.service<MessagesService>().render.readable(r.text),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: text.small.copyWith(color: t.text2),
      );
    }
    return Padding(
      padding: EdgeInsets.only(left: gutter * .5, bottom: 2),
      child: InkWell(
        onTap: r == null ? null : () => s.nav.go(MessageLocation(controller.ref, r.id)),
        child: Row(
          children: [
            Icon(Icons.subdirectory_arrow_right, size: 14, color: t.muted),
            const SizedBox(width: 4),
            if (r != null)
              StreamBuilder<UserInfo?>(
                stream: s.users.watch(r.authorId, serverId: r.serverId),
                builder: (context, snap) => ConstrainedBox(
                  // A long name or large text never pushes the line past the row; both sides shorten instead.
                  constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width * .4).clamp(80, 320)),
                  child: Text(
                    '@${snap.data?.shownName ?? 'Unknown user'} ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.metaStrong.copyWith(color: t.text2),
                  ),
                ),
              ),
            Flexible(child: words),
          ],
        ),
      ),
    );
  }
}

class _Reactions extends StatelessWidget {
  const _Reactions({required this.m, required this.reactions, required this.controller});
  final MessageView m;
  final List<Reaction> reactions;
  final ConversationController controller;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final t = context.tokens;
    final text = CindrlyText(t);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final r in reactions)
            Tooltip(
              message: '${r.userIds.length} reacted with ${r.emoji}',
              child: Semantics(
                button: true,
                toggled: r.mine(s.userId),
                label: '${r.emoji} ${r.userIds.length}',
                child: InkWell(
                  key: Key('reaction-${m.id}-${r.emoji}'),
                  borderRadius: BorderRadius.circular(Sizes.rSm),
                  onTap: () => controller.react(context, m, r.emoji),
                  onLongPress: () => _who(context, s, r),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 28),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: r.mine(s.userId) ? t.accent.withValues(alpha: .16) : t.s1,
                      border: Border.all(color: r.mine(s.userId) ? t.accent : t.line),
                      borderRadius: BorderRadius.circular(Sizes.rSm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(r.emoji, style: const TextStyle(fontSize: 15)),
                        const SizedBox(width: 5),
                        Text(
                          '${r.userIds.length}',
                          style: text.metaStrong.copyWith(color: r.mine(s.userId) ? t.accentInk : t.text2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          IconBtn(
            icon: Icons.add_reaction_outlined,
            label: 'Add reaction',
            size: 16,
            onPressed: () async {
              final e = await pickEmoji(context);
              if (e != null && context.mounted) await controller.react(context, m, e);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _who(BuildContext context, Session s, Reaction r) => showCindrlyModal<void>(
    context,
    title: 'Reacted with ${r.emoji}',
    builder: (c) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final id in r.userIds)
          StreamBuilder<UserInfo?>(
            stream: s.users.watch(id, serverId: m.serverId),
            builder: (context, snap) => ListTile(
              leading: CindrlyAvatar(name: snap.data?.shownName ?? '?', id: id, size: 28),
              title: Text(snap.data?.shownName ?? 'Unknown user'),
            ),
          ),
      ],
    ),
  );
}

class _SendFailed extends StatelessWidget {
  const _SendFailed({required this.m, required this.controller});
  final MessageView m;
  final ConversationController controller;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    final nonce = m.row.nonce ?? '';
    final ob = controller.svc.outbox;
    return StreamBuilder<String?>(
      stream: ob.errorOf(nonce),
      builder: (context, snap) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          Text('Couldn’t send.${snap.data == null ? '' : ' ${snap.data}'}', style: text.meta.copyWith(color: t.danger)),
          TextButton(key: Key('retry-$nonce'), onPressed: () => ob.retry(nonce), child: const Text('Retry')),
          Text('·', style: text.meta),
          TextButton(
            key: Key('discard-$nonce'),
            onPressed: () => ob.discard(nonce),
            style: ButtonStyle(foregroundColor: WidgetStatePropertyAll(t.danger)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

/// A sending message with files: how far the upload is (Outbox.progress), "Waiting to send" while it is queued
/// (offline, paused), and Cancel, which stops the upload and drops the message.
class _Uploading extends StatelessWidget {
  const _Uploading({required this.m, required this.controller});
  final MessageView m;
  final ConversationController controller;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    final nonce = m.row.nonce ?? '';
    final ob = controller.svc.outbox;
    return ValueListenableBuilder<Map<String, double>>(
      valueListenable: ob.progress,
      builder: (context, all, _) {
        final p = all[nonce];
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p == null ? 'Waiting to send…' : 'Uploading… ${(p * 100).floor()}%',
                        key: Key('upload-state-$nonce'),
                        style: text.meta,
                      ),
                      if (p != null) ...[
                        const SizedBox(height: 3),
                        LinearProgressIndicator(key: Key('upload-progress-$nonce'), value: p, minHeight: 3),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  key: Key('cancel-$nonce'),
                  onPressed: () => ob.discard(nonce),
                  style: ButtonStyle(foregroundColor: WidgetStatePropertyAll(t.danger)),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Countdown extends StatefulWidget {
  const _Countdown({required this.deadline, required this.nowMs, required this.text});
  final int deadline;
  final int Function() nowMs;
  final CindrlyText text;
  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.deadline - widget.nowMs();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.timer_outlined, size: 13, color: context.tokens.muted),
        const SizedBox(width: 4),
        Text(disappearsIn(left < 0 ? 0 : left), style: widget.text.meta),
      ],
    );
  }
}

class _PollCard extends StatelessWidget {
  const _PollCard({required this.poll});
  final PollInfo poll;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(12),
      constraints: const BoxConstraints(maxWidth: 400),
      decoration: BoxDecoration(
        color: t.s1,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(Sizes.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.poll_outlined, size: 18, color: t.accentInk),
              const SizedBox(width: 6),
              Expanded(child: Text(poll.question, style: text.messageName)),
            ],
          ),
          for (final o in poll.options)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $o', style: text.small),
            ),
          const SizedBox(height: 6),
          Text('Vote in a newer app', style: text.meta),
        ],
      ),
    );
  }
}

class _LinkCardView extends StatelessWidget {
  const _LinkCardView({required this.card, required this.host, required this.onTap});
  final LinkCard card;

  /// Where the link really goes, read from its URL by cindrly-render (never the sender's `site`), so a preview can't
  /// hide it (app.js linkCardEl's news-meta line).
  final String host;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    final img = card.image;
    Widget? pic;
    if (img != null) {
      try {
        pic = Image.memory(
          base64Decode(img),
          width: 72,
          height: 72,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox(),
        );
      } catch (_) {
        pic = null;
      }
    }
    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxWidth: 440),
      decoration: BoxDecoration(
        color: t.s1,
        border: Border(left: BorderSide(color: t.accent, width: 3)),
        borderRadius: BorderRadius.circular(Sizes.rSm),
      ),
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.site.isNotEmpty ? card.site : host,
                  style: text.meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (card.title.isNotEmpty)
                  Text.rich(
                    TextSpan(
                      text: card.title,
                      style: text.label.copyWith(color: t.accentInk),
                      recognizer: TapGestureRecognizer()..onTap = onTap,
                    ),
                  ),
                if (card.desc.isNotEmpty)
                  Text(card.desc, style: text.small, maxLines: 3, overflow: TextOverflow.ellipsis),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    host,
                    key: const Key('link-card-host'),
                    style: text.meta.copyWith(color: t.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          if (pic != null) ...[
            const SizedBox(width: 10),
            ClipRRect(borderRadius: BorderRadius.circular(Sizes.rXs), child: pic),
          ],
        ],
      ),
    );
  }
}
