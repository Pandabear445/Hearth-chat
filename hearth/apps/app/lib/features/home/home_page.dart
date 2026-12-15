// L2, Home (M4 spec §2.2): a greeting, recent conversations, friends online, your servers, and the first steps when
// there is nothing yet (add a friend, join or create a server). Also the main pane for a server with no channel open,
// the inbox (mentions), and the sidebar that picks the channel list or the DM list.
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../channels/channel_list.dart';
import '../dms/dm_list.dart';
import '../friends/friends_page.dart' show statusLabel;
import '../servers/add_server.dart';
import '../servers/rail.dart';
import '../../app/shell/placeholders.dart';
import 'lists_ui.dart';

/// The sidebar: a server's channels, else the DMs.
Widget listsSidebar(BuildContext context, NavLocation l) {
  final id = serverOf(l);
  return id == null ? const DmList() : ChannelList(key: ValueKey('channels-$id'), serverId: id);
}

String greeting(DateTime now) => now.hour < 5
    ? 'Good evening'
    : now.hour < 12
    ? 'Good morning'
    : now.hour < 18
    ? 'Good afternoon'
    : 'Good evening';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    final now = ListsClockScope.now(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHeader(
          leading: Icon(CindrlyIcons.home, color: t.text2, size: 20),
          child: Text('Home', style: s.title),
        ),
        Expanded(
          child: QueryBuilder<List<ConversationItem>>(
            id: 'conv',
            query: (q) => q.queries.conversations(),
            builder: (context, convs) => QueryBuilder<List<RailServer>>(
              id: 'rail',
              query: (q) => q.queries.rail(),
              builder: (context, servers) => QueryBuilder<List<FriendItem>>(
                id: 'friends',
                query: (q) => q.queries.friends(),
                builder: (context, friends) {
                  if (convs == null || servers == null || friends == null) return const SkeletonRows();
                  final mutual = friends.where((f) => f.isFriend).toList();
                  final empty = convs.isEmpty && servers.isEmpty && mutual.isEmpty;
                  return ListView(
                    key: const Key('home-page'),
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                    children: [
                      Text('${greeting(now)}, ${session.username}', key: const Key('home-greeting'), style: s.display),
                      const SizedBox(height: 18),
                      if (empty) const _GetStarted(),
                      if (convs.isNotEmpty) ...[
                        GroupLabel('Recent conversations'),
                        for (final c in convs.take(5))
                          ConversationRow(item: c, location: const HomeLocation(), now: now),
                      ],
                      ValueListenableBuilder<Map<String, String>>(
                        valueListenable: session.presence,
                        builder: (context, live, _) {
                          final on = [
                            for (final f in mutual)
                              if (presenceOf(live, f.person.id, f.person.presence) != 'offline') f,
                          ];
                          if (on.isEmpty) return const SizedBox.shrink();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              GroupLabel('Friends online — ${on.length}'),
                              for (final f in on.take(8))
                                ListRow(
                                  key: Key('home-friend-${f.person.username}'),
                                  label: f.person.shownName,
                                  subtitle:
                                      f.person.customStatus ??
                                      statusLabel(presenceOf(live, f.person.id, f.person.presence)),
                                  leading: PersonAvatar(person: f.person, size: 32),
                                  height: 44,
                                  onTap: () => runAction(context, () => listsOf(context).openDm(f.person.id)),
                                ),
                            ],
                          );
                        },
                      ),
                      if (servers.isNotEmpty) ...[
                        GroupLabel('Your servers'),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final r in servers)
                              _ServerChip(
                                server: r,
                                onTap: () async {
                                  final l = await listsOf(context).serverEntry(r.id);
                                  session.nav.go(l);
                                },
                              ),
                          ],
                        ),
                      ],
                      if (!empty) ...[
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('home-add-server'),
                              icon: const Icon(CindrlyIcons.add, size: 18),
                              onPressed: () => showAddServer(context),
                              label: const Text('Add a server'),
                            ),
                            OutlinedButton.icon(
                              key: const Key('home-friends'),
                              icon: const Icon(CindrlyIcons.people, size: 18),
                              onPressed: () => session.nav.go(const FriendsLocation()),
                              label: const Text('Friends'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GetStarted extends StatelessWidget {
  const _GetStarted();

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    Widget step(Key key, IconData icon, String title, String text, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: t.s2,
        borderRadius: BorderRadius.circular(Sizes.rLg),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(Sizes.rLg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: t.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: s.rowLabel),
                      Text(text, style: s.small),
                    ],
                  ),
                ),
                Icon(CindrlyIcons.chevronRight, color: t.muted),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      key: const Key('home-get-started'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupLabel('Get started'),
        step(
          const Key('start-join'),
          CindrlyIcons.server,
          'Join a server',
          'Paste an invite link someone sent you.',
          () => showAddServer(context),
        ),
        step(
          const Key('start-create'),
          CindrlyIcons.add,
          'Create a server',
          'A place for you and your friends to talk.',
          () => showCreateServer(context),
        ),
        step(
          const Key('start-friend'),
          CindrlyIcons.people,
          'Add a friend',
          'Find someone by their username.',
          () => session.nav.go(const FriendsLocation()),
        ),
      ],
    );
  }
}

class _ServerChip extends StatelessWidget {
  const _ServerChip({required this.server, required this.onTap});
  final RailServer server;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return Material(
      color: t.s2,
      borderRadius: BorderRadius.circular(Sizes.rMd),
      child: InkWell(
        key: Key('home-server-${server.id}'),
        borderRadius: BorderRadius.circular(Sizes.rMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ServerInitials(name: server.name, size: 32),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(server.name, style: s.rowLabelSmall, overflow: TextOverflow.ellipsis),
              ),
              if (server.badges.mentions > 0) ...[
                const SizedBox(width: 6),
                CountBadge(count: server.badges.mentions),
              ] else if (server.badges.unread) ...[
                const SizedBox(width: 6),
                const UnreadDot(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A server with no channel open: "Pick a channel", or why there is none.
class ServerHomePage extends StatelessWidget {
  const ServerHomePage({super.key, required this.serverId});
  final String serverId;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return QueryBuilder<ServerInfo?>(
      id: serverId,
      query: (q) => q.queries.server(serverId),
      builder: (context, info) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaneHeader(child: Text(info?.name ?? '', style: s.title)),
          Expanded(
            child: EmptyState(
              key: const Key('server-home'),
              icon: CindrlyIcons.hash,
              title: info == null ? 'This server isn’t available' : 'Pick a channel',
              text: info == null
                  ? 'You may have left it, or it was deleted.'
                  : 'Choose a channel from the list to start talking.',
            ),
          ),
        ],
      ),
    );
  }
}

/// Notifications (the desktop's bell, the phone's tab): conversations with unread mentions.
class InboxPage extends StatelessWidget {
  const InboxPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    final now = ListsClockScope.now(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHeader(
          leading: Icon(CindrlyIcons.inbox, color: t.text2, size: 20),
          child: Text('Notifications', style: s.title),
        ),
        Expanded(
          child: QueryBuilder<List<InboxItem>>(
            id: 'inbox',
            query: (q) => q.queries.inbox(),
            builder: (context, items) {
              if (items == null) return const SkeletonRows();
              if (items.isEmpty) {
                return const EmptyState(
                  key: Key('inbox-empty'),
                  icon: CindrlyIcons.inbox,
                  title: 'You’re all caught up',
                  text: 'Mentions and replies will show up here.',
                );
              }
              return ListView(
                key: const Key('inbox-list'),
                padding: const EdgeInsets.all(8),
                children: [
                  for (final i in items)
                    ListRow(
                      key: Key('inbox-${i.dmId ?? i.channelId}'),
                      label: i.title,
                      subtitle: [i.subtitle, if (i.lastAt > 0) shortTime(i.lastAt, now)].join(' · '),
                      height: 52,
                      unread: true,
                      leading: Icon(i.dmId != null ? CindrlyIcons.messages : CindrlyIcons.hash, color: t.text2),
                      trailing: [CountBadge(count: i.mentions)],
                      onTap: () => session.nav.go(
                        i.dmId != null
                            ? DmLocation(i.dmId!)
                            : i.isGroup
                            ? GroupLocation(i.serverId!, i.channelId!)
                            : ChannelLocation(i.serverId!, i.channelId!),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
