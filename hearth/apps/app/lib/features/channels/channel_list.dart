// L3, a server's channel list (M4 spec §2.2; app.js 2918-3375): the server header with its menu, categories that
// collapse (remembered on this device), text channels with the unread state their notification level allows (bold
// and a dot; the mention badge; muted rows dimmed), and voice channels listed but disabled until calls (M6).
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/calls/call_hook.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../app/shell/placeholders.dart';
import '../home/lists_ui.dart';
import 'server_menu.dart';

/// The words on a voice channel until calls land (spec §2.2 L3).
const callsLater = 'Calls come in a later update';

class ChannelList extends StatefulWidget {
  const ChannelList({super.key, required this.serverId});
  final String serverId;

  @override
  State<ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends State<ChannelList> {
  Set<String> _collapsed = {};
  String? _loadedFor;

  String get _metaKey => 'lists.collapsed.${widget.serverId}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(ChannelList old) {
    super.didUpdateWidget(old);
    if (old.serverId != widget.serverId) _load();
  }

  Future<void> _load() async {
    if (_loadedFor == widget.serverId) return;
    _loadedFor = widget.serverId;
    final raw = await SessionScope.of(context).db.getMeta(_metaKey);
    if (!mounted) return;
    try {
      setState(() => _collapsed = {for (final x in (jsonDecode(raw ?? '[]') as List)) '$x'});
    } catch (_) {}
  }

  void _toggle(String id) {
    setState(() => _collapsed.contains(id) ? _collapsed.remove(id) : _collapsed.add(id));
    SessionScope.of(context).db.setMeta(_metaKey, jsonEncode(_collapsed.toList()));
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    return Column(
      children: [
        QueryBuilder<ServerInfo?>(
          id: widget.serverId,
          query: (q) => q.queries.server(widget.serverId),
          builder: (context, info) => Semantics(
            button: true,
            label: '${info?.name ?? 'Server'}, server menu',
            onTap: () => showServerMenu(context, widget.serverId),
            excludeSemantics: true,
            child: InkWell(
              key: const Key('server-header'),
              onTap: () => showServerMenu(context, widget.serverId),
              child: PaneHeader(
                trailing: [Icon(Icons.expand_more, color: t.text2, size: 20)],
                child: Text(info?.name ?? '', style: s.title, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        ),
        Expanded(
          child: ValueListenableBuilder<NavLocation>(
            valueListenable: session.nav.location,
            builder: (context, l, _) => QueryBuilder<List<CategoryItem>>(
              id: widget.serverId,
              query: (q) => q.queries.channelsOf(widget.serverId),
              builder: (context, cats) {
                if (cats == null) return const SkeletonRows(avatar: false);
                if (cats.isEmpty) {
                  return const EmptyState(text: 'There are no channels you can see here yet.');
                }
                final selected = switch (l) {
                  ChannelLocation(:final channelId) => channelId,
                  _ => null,
                };
                return ListView(
                  key: const Key('channel-list'),
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    for (final cat in cats) ...[
                      if (cat.name.isNotEmpty)
                        GroupLabel(
                          cat.name,
                          key: Key('category-${cat.name}'),
                          expanded: !_collapsed.contains(cat.id),
                          onTap: () => _toggle(cat.id),
                        ),
                      for (final c in cat.channels)
                        // A collapsed category still shows its open channel and the ones with something unread.
                        if (!_collapsed.contains(cat.id) ||
                            c.id == selected ||
                            c.badges.unread ||
                            c.badges.mentions > 0)
                          ChannelRow(item: c, selected: c.id == selected),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class ChannelRow extends StatelessWidget {
  const ChannelRow({super.key, required this.item, this.selected = false});
  final ChannelItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final lists = listsOf(context);
    final t = context.tokens;
    final c = item;
    if (c.isVoice) {
      // M6's hook gives the row its join control; until then the channel is there but can't be joined.
      final join = session.service<CallHook>().voiceChannelRow((serverId: c.serverId, channelId: c.id, name: c.name));
      return Tooltip(
        message: join == null ? callsLater : c.name,
        child: ListRow(
          key: Key('channel-${c.id}'),
          label: c.name,
          subtitle: join == null ? callsLater : null,
          enabled: join != null,
          semanticsLabel: '${c.name}, voice channel${join == null ? '. $callsLater' : ''}',
          leading: Icon(Icons.volume_up_outlined, size: 18, color: t.muted),
          trailing: [?join],
        ),
      );
    }
    final b = c.badges;
    return ListRow(
      key: Key('channel-${c.id}'),
      label: c.name,
      selected: selected,
      unread: b.unread,
      muted: b.muted,
      semanticsLabel: [
        '${c.name}, channel',
        if (b.mentions > 0) '${b.mentions} mentions',
        if (b.unread && b.mentions == 0) 'unread',
        if (b.muted) 'muted',
      ].join(', '),
      leading: Icon(CindrlyIcons.hash, size: 18, color: b.unread || selected ? t.text : t.muted),
      trailing: [if (b.mentions > 0) CountBadge(count: b.mentions) else if (b.unread && !selected) const UnreadDot()],
      onTap: () {
        session.nav.go(ChannelLocation(c.serverId, c.id));
        lists.rememberChannel(c.serverId, c.id);
      },
      onMenu: (at) => showListMenu(context, at: at, title: '#${c.name}', [
        MenuItemSpec(
          'Mark as read',
          () => lists.markConversationRead(ChannelRef(c.serverId, c.id)),
          icon: Icons.check,
          key: const Key('menu-mark-read'),
        ),
        menuDivider,
        ...notifyChoices(context, NotifyTarget.channel(c.id), c.pref),
      ]),
    );
  }
}
