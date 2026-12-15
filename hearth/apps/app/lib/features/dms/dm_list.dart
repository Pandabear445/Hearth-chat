// L4, direct messages and group chats (M4 spec §2.2; `.dm-row`, app.js 3023, 11124): Friends at the top, then the
// conversations, the latest first, with avatars and presence (stacked avatars for groups), the last activity time,
// the unread state their notification level allows, muted rows dimmed. "New message" picks someone to write to
// (POST /dms) and "New group" picks friends (POST /groups).
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/shell/placeholders.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../channels/server_menu.dart';
import '../home/lists_ui.dart';
import 'new_conversation.dart';

class DmList extends StatefulWidget {
  const DmList({super.key, this.title});

  /// The phone's Messages tab shows a title in its header; the sidebar shows the filter field.
  final String? title;

  @override
  State<DmList> createState() => _DmListState();
}

class _DmListState extends State<DmList> {
  final _filter = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    final now = ListsClockScope.now(context);
    return Column(
      children: [
        PaneHeader(
          trailing: widget.title == null
              ? const []
              : [
                  IconBtn(
                    key: const Key('new-message'),
                    icon: Icons.edit_square,
                    label: 'New message',
                    onPressed: () => showNewMessage(context),
                  ),
                ],
          child: widget.title != null
              ? Text(widget.title!, style: s.title.copyWith(fontSize: 17))
              : SizedBox(
                  height: 32,
                  child: TextField(
                    key: const Key('dm-filter'),
                    controller: _filter,
                    onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                    style: s.small.copyWith(color: t.text),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Find a conversation',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      prefixIcon: Icon(CindrlyIcons.search, size: 16, color: t.muted),
                      prefixIconConstraints: const BoxConstraints(minWidth: 30),
                    ),
                  ),
                ),
        ),
        Expanded(
          child: ValueListenableBuilder<NavLocation>(
            valueListenable: session.nav.location,
            builder: (context, l, _) => QueryBuilder<List<ConversationItem>>(
              query: (q) => q.queries.conversations(),
              builder: (context, list) {
                final shown = (list ?? const <ConversationItem>[])
                    .where((c) => _q.isEmpty || c.title.toLowerCase().contains(_q))
                    .toList();
                return ListView(
                  key: const Key('dm-list'),
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  children: [
                    QueryBuilder<int>(
                      query: (q) => q.queries.pendingRequests(),
                      builder: (context, pending) => ListRow(
                        key: const Key('nav-friends'),
                        label: 'Friends',
                        selected: l is FriendsLocation,
                        leading: Icon(CindrlyIcons.people, size: 20, color: t.text2),
                        trailing: [if ((pending ?? 0) > 0) CountBadge(count: pending!)],
                        semanticsLabel: (pending ?? 0) > 0 ? 'Friends, $pending pending requests' : 'Friends',
                        onTap: () => session.nav.go(const FriendsLocation()),
                      ),
                    ),
                    GroupLabel(
                      'Direct messages',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconBtn(
                            key: const Key('new-group'),
                            icon: Icons.group_add_outlined,
                            label: 'New group',
                            size: 16,
                            onPressed: () => showNewGroup(context),
                          ),
                          if (widget.title == null)
                            IconBtn(
                              key: const Key('new-message'),
                              icon: CindrlyIcons.add,
                              label: 'New message',
                              size: 16,
                              onPressed: () => showNewMessage(context),
                            ),
                        ],
                      ),
                    ),
                    if (list == null)
                      const SkeletonRows()
                    else if (shown.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                        child: Text(
                          _q.isEmpty
                              ? 'No conversations yet. Start one with a friend or someone from a server.'
                              : 'No conversation matches that.',
                          style: s.small.copyWith(color: t.muted),
                        ),
                      )
                    else
                      for (final c in shown) ConversationRow(item: c, location: l, now: now),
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

class ConversationRow extends StatelessWidget {
  const ConversationRow({super.key, required this.item, required this.location, required this.now});
  final ConversationItem item;
  final NavLocation location;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final lists = listsOf(context);
    final t = context.tokens;
    final c = item;
    final b = c.badges;
    final selected = c.isGroup
        ? (location is GroupLocation && (location as GroupLocation).serverId == c.id)
        : (location is DmLocation && (location as DmLocation).dmId == c.id);
    final leading = c.isGroup
        ? QueryBuilder<List<Person>>(
            id: c.memberIds.join(','),
            query: (q) =>
                Stream.fromFuture(Future.wait([for (final id in c.memberIds.take(2)) q.queries.person(id).first]))
                    .map((l) => l.whereType<Person>().toList()),
            builder: (context, people) => StackedAvatars(people: people ?? const []),
          )
        : PersonAvatar(person: c.person ?? Person.unknown(c.userId ?? ''));
    final when = shortTime(c.lastAt, now);
    final conv = c.isGroup ? (c.channelId == null ? null : GroupRef(c.id, c.channelId!)) : DmRef(c.id);
    return ListRow(
      key: Key('conv-${c.id}'),
      label: c.title,
      height: 44,
      subtitle: c.isGroup ? '${c.memberIds.length + 1} members' : c.person?.customStatus,
      selected: selected,
      unread: b.unread,
      muted: b.muted,
      leading: leading,
      semanticsLabel: [
        c.isGroup ? '${c.title}, group chat' : '${c.title}, direct message',
        if (b.mentions > 0) '${b.mentions} unread',
        if (b.muted) 'muted',
        if (when.isNotEmpty) when,
      ].join(', '),
      trailing: [
        if (b.mentions > 0)
          CountBadge(count: b.mentions)
        else if (when.isNotEmpty)
          Text(when, style: CindrlyText(t).meta.copyWith(fontSize: 11)),
      ],
      onTap: () {
        if (c.isGroup) {
          if (c.channelId != null) session.nav.go(GroupLocation(c.id, c.channelId!));
        } else {
          session.nav.go(DmLocation(c.id));
        }
      },
      onMenu: (at) => showListMenu(context, at: at, title: c.title, [
        if (conv != null)
          MenuItemSpec(
            'Mark as read',
            () => lists.markConversationRead(conv),
            icon: Icons.check,
            key: const Key('menu-mark-read'),
          ),
        if (!c.isGroup && c.userId != null)
          MenuItemSpec(
            'Profile',
            () async => session.nav.openOverlay(ProfileLocation(c.userId!)),
            icon: CindrlyIcons.person,
          ),
        menuDivider,
        ...notifyChoices(context, c.target, c.pref, inherit: false),
        menuDivider,
        if (c.isGroup)
          MenuItemSpec(
            'Leave group',
            () async {
              final info = await lists.queries.server(c.id).first;
              if (info != null && context.mounted) await confirmLeave(context, info);
            },
            icon: Icons.logout,
            danger: true,
            key: const Key('menu-leave'),
          )
        else
          MenuItemSpec(
            'Close conversation',
            () => lists.closeDm(c.id),
            icon: CindrlyIcons.close,
            key: const Key('menu-close-dm'),
          ),
      ]),
    );
  }
}
