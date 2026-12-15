// The message list (M4 spec M2): newest at the bottom (a reversed list, so short conversations sit at the bottom),
// paging both ways into the database as the reader scrolls, day dividers, grouping within the web's 7 minutes, the
// "New messages" divider, the timer lines, the welcome block at the start, and "Jump to present" when scrolled up
// or after a jump. It reads only the database (MessageQueries.window); rows are keyed by id so arrivals don't move
// what the reader is looking at.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../app/contracts/contracts.dart';
import '../../app/platform/window.dart';
import '../../core/messages/history.dart';
import '../../core/messages/models.dart';
import '../../core/messages/queries.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import 'controller.dart';
import 'message_row.dart';

/// web GROUP_GAP.
const groupGap = Duration(minutes: 7);

/// app.js dayGroup.
String dayLabel(DateTime d, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  if (day == today) return 'Today';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${months[d.month - 1]} ${d.day}${d.year == now.year ? '' : ', ${d.year}'}';
}

String timerWords(int secs) => switch (secs) {
  0 => 'off',
  3600 => '1 hour',
  86400 => '1 day',
  604800 => '1 week',
  2419200 => '4 weeks',
  _ when secs % 86400 == 0 => '${secs ~/ 86400} days',
  _ when secs % 3600 == 0 => '${secs ~/ 3600} hours',
  _ => '${secs ~/ 60} minutes',
};

sealed class _Item {
  const _Item();
}

class _Msg extends _Item {
  const _Msg(this.m, this.grouped);
  final MessageView m;
  final bool grouped;
}

class _Day extends _Item {
  const _Day(this.label);
  final String label;
}

class _NewDivider extends _Item {
  const _NewDivider();
}

class _Timer extends _Item {
  const _Timer(this.e);
  final TimerChange e;
}

class _Start extends _Item {
  const _Start(this.hidden);
  final bool hidden;
}

class _Loading extends _Item {
  const _Loading();
}

/// Builds the rows between messages (oldest first).
List<_Item> _layoutItems(
  List<MessageView> msgs,
  List<TimerChange> timers, {
  required DateTime now,
  String? lastRead,
  required String me,
  required HistoryState history,
}) {
  final out = <_Item>[];
  if (history.loaded && !history.hasOlder) {
    out.add(_Start(history.hidden));
  } else if (history.loading || history.hasOlder) {
    out.add(const _Loading());
  }
  final first = msgs.isEmpty ? null : msgs.first.row.createdAt;
  var ti = 0;
  final ts = [
    for (final e in timers)
      if (first == null || e.at >= first || (history.loaded && !history.hasOlder)) e,
  ];
  MessageView? prev;
  var dividerShown = false;
  for (final m in msgs) {
    while (ti < ts.length && ts[ti].at <= m.row.createdAt) {
      out.add(_Timer(ts[ti++]));
      prev = null;
    }
    final d = m.createdAt;
    if (prev == null || !DateUtils.isSameDay(prev.createdAt, d)) {
      out.add(_Day(dayLabel(d, now)));
      prev = null;
    }
    if (!dividerShown && lastRead != null && !m.row.pending && m.id.compareTo(lastRead) > 0 && m.authorId != me) {
      out.add(const _NewDivider());
      dividerShown = true;
      prev = null;
    }
    final grouped =
        prev != null &&
        prev.authorId == m.authorId &&
        m.replyTo == null &&
        d.difference(prev.createdAt) < groupGap &&
        prev.state != MessageState.unknownFormat;
    out.add(_Msg(m, grouped));
    prev = m;
  }
  while (ti < ts.length) {
    out.add(_Timer(ts[ti++]));
  }
  return out;
}

class MessageList extends StatefulWidget {
  const MessageList({super.key, required this.controller, this.jumpTo, required this.welcome});
  final ConversationController controller;
  final String? jumpTo;
  final Widget welcome;

  @override
  State<MessageList> createState() => _MessageListState();
}

class _MessageListState extends State<MessageList> {
  final _scroll = ScrollController();
  late MessageWindow _window = MessageWindow(anchor: widget.jumpTo, older: 60, newer: 60);
  Stream<List<MessageView>>? _rows;
  StreamSubscription<List<TimerChange>>? _timerSub;
  List<TimerChange> _timers = const [];
  String? _lastRead;
  int _unreadCount = 0;
  bool _away = false;
  String? _markedRead;
  final _keys = <String, GlobalKey>{};

  // Read only while the person can see it (spec L12, as the web's document.hidden / hasFocus): the app in the
  // foreground and, on Windows and Linux, the window focused. Coming back marks what arrived meanwhile.
  late final AppLifecycleListener _life;
  ValueListenable<WindowState>? _win;
  List<MessageView>? _shown;

  bool get _seen {
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return false;
    return _win?.value.focused ?? true;
  }

  void _focusChanged() {
    final m = _shown;
    if (mounted && m != null && _seen) _markRead(m);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final w = AppScope.maybeOf(context)?.window.state;
    if (w != _win) {
      _win?.removeListener(_focusChanged);
      _win = w?..addListener(_focusChanged);
    }
  }

  ConversationController get c => widget.controller;
  Session get s => c.s;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onStateChange: (_) => _focusChanged());
    _subscribe();
    _timerSub = c.svc.queries.timerChanges(c.ref.id).listen((t) => setState(() => _timers = t));
    _scroll.addListener(_onScroll);
    unawaited(_open());
  }

  @override
  void didUpdateWidget(MessageList old) {
    super.didUpdateWidget(old);
    if (old.jumpTo != widget.jumpTo && widget.jumpTo != null) {
      _window = MessageWindow(anchor: widget.jumpTo, older: 60, newer: 60);
      _subscribe();
      unawaited(c.svc.history.around(c.ref, widget.jumpTo!).then((_) => _reveal(widget.jumpTo!)));
    }
  }

  Future<void> _open() async {
    final rs = await (s.db.select(s.db.readStates)..where((t) => t.conversationId.equals(c.ref.id))).getSingleOrNull();
    if (mounted && rs != null && rs.unread > 0) {
      setState(() {
        _lastRead = rs.lastReadId;
        _unreadCount = rs.unread;
      });
    }
    final jump = widget.jumpTo;
    if (jump != null) {
      await c.svc.history.around(c.ref, jump);
      _reveal(jump);
    } else {
      await c.svc.history.latest(c.ref);
    }
  }

  void _subscribe() {
    _rows = c.svc.queries.window(c.ref.id, _window, s.clock.nowMs);
  }

  void _onScroll() {
    final p = _scroll.position;
    // Reversed: 0 is the bottom (newest), maxScrollExtent the top.
    final h = c.svc.history.state(c.ref).value;
    if (p.maxScrollExtent - p.pixels < 600 && h.hasOlder && !h.loading) {
      setState(() => _window = MessageWindow(anchor: _window.anchor, older: _window.older + 50, newer: _window.newer));
      _subscribe();
      unawaited(c.svc.history.older(c.ref));
    }
    if (p.pixels < 200 && _window.anchor != null) {
      if (h.hasNewer && !h.loading) {
        setState(
          () => _window = MessageWindow(anchor: _window.anchor, older: _window.older, newer: _window.newer + 50),
        );
        _subscribe();
        unawaited(c.svc.history.newer(c.ref));
      } else if (!h.hasNewer) {
        _present();
      }
    }
    final away = p.pixels > 800 || _window.anchor != null;
    if (away != _away) setState(() => _away = away);
  }

  void _present() {
    setState(() {
      _window = const MessageWindow();
      _away = false;
    });
    _subscribe();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    // Leaving a jump for the present replaces it: Back then goes where it went before the jump, not into it again.
    if (widget.jumpTo != null) s.nav.replace(_base(c.ref));
    if (c.svc.history.state(c.ref).value.hasNewer) unawaited(c.svc.history.latest(c.ref));
  }

  static NavLocation _base(ConversationRef r) => switch (r) {
    ChannelRef(:final serverId, :final channelId) => ChannelLocation(serverId, channelId),
    DmRef(:final dmId) => DmLocation(dmId),
    GroupRef(:final serverId, :final channelId) => GroupLocation(serverId, channelId),
  };

  void _reveal(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .5, duration: Motion.dur2);
      if (mounted) setState(() => _away = true);
    });
  }

  /// At the bottom with the newest message on screen: it is read (LISTS keeps read state).
  void _markRead(List<MessageView> msgs) {
    _shown = msgs;
    if (_away || msgs.isEmpty || !_seen) return;
    final last = msgs.lastWhere((m) => !m.row.pending, orElse: () => msgs.last);
    if (last.row.pending || last.id == _markedRead) return;
    _markedRead = last.id;
    unawaited(s.service<ListsActions>().markRead(c.ref, last.id).catchError((_) {}));
    // A new message from someone ends their "typing…".
    c.svc.typing.stop(c.ref.id, last.authorId);
  }

  /// The oldest loaded message after the read line that someone else sent.
  MessageView? _firstUnread(List<MessageView> msgs) {
    final last = _lastRead;
    if (last == null) return null;
    for (final m in msgs) {
      if (!m.row.pending && m.authorId != s.userId && m.id.compareTo(last) > 0) return m;
    }
    return null;
  }

  @override
  void dispose() {
    _life.dispose();
    _win?.removeListener(_focusChanged);
    _scroll.dispose();
    unawaited(_timerSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ValueListenableBuilder<HistoryState>(
      valueListenable: c.svc.history.state(c.ref),
      builder: (context, h, _) => StreamBuilder<List<MessageView>>(
        stream: _rows,
        builder: (context, snap) {
          final msgs = snap.data;
          if (msgs == null || (msgs.isEmpty && h.loading && !h.loaded)) {
            return const Align(alignment: Alignment.bottomCenter, child: SkeletonRows());
          }
          if (msgs.isEmpty && h.error != null && !h.loaded) {
            return ErrorView(message: 'Couldn’t load messages.', onRetry: () => c.svc.history.latest(c.ref));
          }
          WidgetsBinding.instance.addPostFrameCallback((_) => _markRead(msgs));
          final byId = {for (final m in msgs) m.id: m};
          final items = _layoutItems(msgs, _timers, now: DateTime.now(), lastRead: _lastRead, me: s.userId, history: h);
          final phone = FormFactor.of(context).isPhone;
          // Each row's place, worked out once per build rather than searched for each child (long histories).
          final rowIndex = <String, int>{
            for (var i = 0; i < items.length; i++)
              if (items[i] case _Msg(:final m)) 'm:${m.id}': i,
          };
          return Stack(
            children: [
              ListView.builder(
                key: const Key('message-list'),
                controller: _scroll,
                reverse: true,
                padding: const EdgeInsets.only(bottom: 12, top: 8),
                itemCount: items.length,
                findChildIndexCallback: (k) {
                  if (k is! ValueKey<String>) return null;
                  final i = rowIndex[k.value];
                  return i == null ? null : items.length - 1 - i;
                },
                itemBuilder: (context, i) {
                  final it = items[items.length - 1 - i];
                  return switch (it) {
                    _Msg(:final m, :final grouped) => KeyedSubtree(
                      key: ValueKey('m:${m.id}'),
                      child: Container(
                        key: _keys[m.id] ??= GlobalKey(),
                        constraints: const BoxConstraints(maxWidth: 90 * 9.5 + 120),
                        child: MessageRow(
                          m: m,
                          controller: c,
                          grouped: grouped,
                          reply: m.replyTo == null ? null : byId[m.replyTo],
                          highlight: m.id == widget.jumpTo,
                        ),
                      ),
                    ),
                    _Day(:final label) => _DayDivider(label: label),
                    _NewDivider() => const _NewMessagesDivider(),
                    _Timer(:final e) => _TimerLine(
                      e: e,
                      serverId: switch (c.ref) {
                        ChannelRef(:final serverId) || GroupRef(:final serverId) => serverId,
                        DmRef() => null,
                      },
                    ),
                    _Start(:final hidden) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        widget.welcome,
                        if (hidden)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: Row(
                              children: [
                                Icon(CindrlyIcons.lock, size: 14, color: t.muted),
                                const SizedBox(width: 6),
                                Text(
                                  'Messages from before you joined are hidden in this server',
                                  style: CindrlyText(t).meta,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    _Loading() => const Padding(
                      padding: EdgeInsets.all(12),
                      child: SkeletonRows(count: 2, delay: Duration(milliseconds: 300)),
                    ),
                  };
                },
              ),
              if (_lastRead != null && !phone)
                _UnreadBar(
                  count: _unreadCount,
                  since: _firstUnread(msgs)?.createdAt,
                  onMarkRead: () {
                    setState(() => _lastRead = null);
                    unawaited(s.service<ListsActions>().markConversationRead(c.ref).catchError((Object _) {}));
                  },
                ),
              if (_away)
                Positioned(
                  bottom: 12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: FilledButton.icon(
                      key: const Key('jump-present'),
                      onPressed: _present,
                      icon: const Icon(Icons.arrow_downward, size: 16),
                      label: const Text('Jump to present'),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Expanded(child: Divider(color: t.line, height: 1)),
          Flexible(
            flex: 0,
            fit: FlexFit.loose,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: CindrlyText(t).metaStrong),
            ),
          ),
          Expanded(child: Divider(color: t.line, height: 1)),
        ],
      ),
    );
  }
}

class _NewMessagesDivider extends StatelessWidget {
  const _NewMessagesDivider();
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      key: const Key('new-messages'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Expanded(child: Divider(color: t.danger, height: 1)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(color: t.dangerFill, borderRadius: BorderRadius.circular(4)),
            child: Text('New messages', style: CindrlyText(t).badge),
          ),
        ],
      ),
    );
  }
}

/// The unread bar's words, as the web's: "5 new messages since 3:45 PM" (the day too when it was not today).
String unreadBarWords(int count, DateTime? since, DateTime now) {
  final n = count <= 0
      ? 'New messages'
      : (count >= 50 ? '50+ new messages' : '$count new message${count == 1 ? '' : 's'}');
  if (since == null) return count <= 0 ? 'You have new messages' : n;
  final day = dayLabel(since, now);
  final when = switch (day) {
    'Today' => clockTime(since),
    'Yesterday' => 'yesterday at ${clockTime(since)}',
    _ => '$day at ${clockTime(since)}',
  };
  return '$n since $when';
}

class _UnreadBar extends StatelessWidget {
  const _UnreadBar({required this.count, required this.since, required this.onMarkRead});
  final int count;
  final DateTime? since;
  final VoidCallback onMarkRead;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    return Positioned(
      top: 0,
      left: 12,
      right: 12,
      child: Container(
        key: const Key('unread-bar'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: t.accent,
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(Sizes.rSm)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                unreadBarWords(count, since, DateTime.now()),
                key: const Key('unread-words'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.label.copyWith(color: t.onAccent),
              ),
            ),
            TextButton(
              onPressed: onMarkRead,
              style: ButtonStyle(foregroundColor: WidgetStatePropertyAll(t.onAccent)),
              child: const Text('Mark as read'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimerLine extends StatelessWidget {
  const _TimerLine({required this.e, this.serverId});
  final TimerChange e;
  final String? serverId;
  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final t = context.tokens;
    final text = CindrlyText(t);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Icon(Icons.timer_outlined, size: 16, color: t.muted),
          const SizedBox(width: 8),
          Expanded(
            child: StreamBuilder<UserInfo?>(
              stream: e.by == null ? Stream.value(null) : s.users.watch(e.by!, serverId: serverId),
              builder: (context, snap) {
                final who = e.by == s.userId ? 'You' : (snap.data?.shownName ?? 'Someone');
                return Text(
                  e.secs == 0
                      ? '$who turned off disappearing messages.'
                      : '$who set messages to disappear after ${timerWords(e.secs)}.',
                  style: text.meta,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
