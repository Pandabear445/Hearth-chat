// LISTS's entry point (M4 spec §8.3). Called once per session from lib/app/bootstrap.dart, after SHELL's defaults and
// before MESSAGES and TRUST. It registers the rail (L1), the sidebar (L3 channels / L4 DMs), the member panel (L8),
// the main panes (L2 home, L7 friends, the inbox, a server with no channel open), the phone tabs, the status line
// over the user panel (L13), Settings → My profile (L10) and Notifications (L11), the profile card (L9) and invite
// (L5) overlays, and the ListsActions others call (open a DM, mark read).
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/lists/lists_service.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../dms/dm_list.dart';
import '../friends/friends_page.dart';
import '../invites/join_dialog.dart';
import '../members/member_list.dart';
import '../profile/profile_card.dart';
import '../profile/profile_settings.dart';
import '../servers/rail.dart';
import 'home_page.dart';
import 'idle_watcher.dart';
import 'lists_ui.dart';
import 'notify_settings.dart';
import 'user_panel.dart';

void registerLists(Session s, {bool watchIdle = true}) {
  final lists = ListsService(s);
  s.provide<ListsService>(lists);
  s.provide<ListsActions>(lists);

  final panes = s.registries.panes;
  panes.rail((c) => ServerRail(tile: FormFactor.of(c).isPhone ? Sizes.phoneRailTile : Sizes.railTile));
  panes.sidebar(listsSidebar);
  panes.members(_members);
  panes.main((l) => l is HomeLocation, (c, l) => const HomePage());
  panes.main((l) => l is FriendsLocation, (c, l) => const FriendsPage());
  panes.main((l) => l is InboxLocation, (c, l) => const InboxPage());
  panes.main((l) => l is ServerHomeLocation, (c, l) => ServerHomePage(serverId: (l as ServerHomeLocation).serverId));
  panes.phoneTab(PhoneTab.home, (c) => const _PhoneHome());
  panes.phoneTab(PhoneTab.messages, (c) => const DmList(title: 'Messages'));
  panes.phoneTab(PhoneTab.inbox, (c) => const InboxPage());
  panes.userPanel((c) => const ListsUserPanel());

  final settings = s.registries.settings;
  settings.register(
    SettingsEntry(
      section: SettingsSection.myProfile,
      title: 'My profile',
      icon: CindrlyIcons.you,
      builder: (c) => const ProfileSettings(),
    ),
  );
  settings.register(
    SettingsEntry(
      section: SettingsSection.notifications,
      title: 'Notifications',
      icon: CindrlyIcons.inbox,
      builder: (c) => const NotifySettings(),
    ),
  );

  s.registries.routes.register<ProfileLocation>((c, l) => ProfilePage(location: l));
  s.registries.routes.register<InviteLocation>((c, l) => InvitePage(location: l));

  // Read markers and notification levels come from the server at start and after each reconnect.
  var was = s.connection.value;
  void onConnection() {
    final now = s.connection.value;
    if (now == ConnectionStatus.online && was != ConnectionStatus.online) lists.refresh().ignore();
    was = now;
  }

  s.connection.addListener(onConnection);
  if (was == ConnectionStatus.online) lists.refresh().ignore();

  // The channel a server opens on next time.
  void onLocation() {
    final l = s.nav.location.value;
    if (l is ChannelLocation) lists.rememberChannel(l.serverId, l.channelId).ignore();
  }

  s.nav.location.addListener(onLocation);

  IdleWatcher? idle;
  if (watchIdle) {
    idle = IdleWatcher(onChange: lists.setIdle, desktop: !isTouchPlatform)..start();
  }

  s.onClose(() async {
    s.connection.removeListener(onConnection);
    s.nav.location.removeListener(onLocation);
    idle?.stop();
    await lists.close();
  });
}

Widget _members(BuildContext context, NavLocation l) => switch (l) {
  ChannelLocation(:final serverId) => MemberList(key: ValueKey('members-$serverId'), serverId: serverId),
  GroupLocation(:final serverId) => MemberList(key: ValueKey('members-$serverId'), serverId: serverId),
  MessageLocation(conversation: ChannelRef(:final serverId) || GroupRef(:final serverId)) => MemberList(
    key: ValueKey('members-$serverId'),
    serverId: serverId,
  ),
  ServerHomeLocation(:final serverId) => MemberList(key: ValueKey('members-$serverId'), serverId: serverId),
  DmLocation(:final dmId) => _DmProfile(dmId: dmId),
  _ => const EmptyState(icon: CindrlyIcons.people, text: 'Open a channel to see who’s in it.'),
};

/// A DM's side panel: the other person's profile card.
class _DmProfile extends StatelessWidget {
  const _DmProfile({required this.dmId});
  final String dmId;

  @override
  Widget build(BuildContext context) => QueryBuilder<List<ConversationItem>>(
    id: 'dm-$dmId',
    query: (q) => q.queries.conversations(),
    builder: (context, convs) {
      final userId = convs?.where((c) => c.id == dmId && !c.isGroup).firstOrNull?.userId;
      if (userId == null) return const SizedBox.shrink();
      return ProfileCard(key: ValueKey('dm-profile-$userId'), userId: userId);
    },
  );
}

/// The phone's Home tab: the rail beside the lists (as SHELL's default), or the Friends page when it is open (the
/// phone shell only pushes conversations, so Friends lives in its tab).
class _PhoneHome extends StatelessWidget {
  const _PhoneHome();

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    return ValueListenableBuilder<NavLocation>(
      valueListenable: session.nav.location,
      builder: (context, l, _) {
        if (l is FriendsLocation) return ColoredBox(color: t.s1, child: const FriendsPage());
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: Sizes.railW,
              child: ColoredBox(
                color: t.bg,
                child: const ServerRail(tile: Sizes.phoneRailTile),
              ),
            ),
            Expanded(
              child: ColoredBox(color: t.s1, child: listsSidebar(context, l)),
            ),
          ],
        );
      },
    );
  }
}
