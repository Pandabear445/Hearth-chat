// L1, the server rail (M4 spec §2.2, §3.2): the home tile (flame; turns accent-filled when home is open, its badge
// counts pings in DMs and group chats), on desktop the notifications tile, the servers in rail order (the web's
// folders shown flat) with the unread dot top-right and the mention badge bottom-right, and "Add a server". Group
// chats are not here: they are in the DM list, as on the web.
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../channels/server_menu.dart';
import '../home/lists_ui.dart';
import 'add_server.dart';

/// Locations the home tile stands for.
bool isHomeArea(NavLocation l) =>
    l is HomeLocation || l is FriendsLocation || l is DmLocation || l is GroupLocation || l is InboxLocation;

/// The server a location is in (not groups), or null.
String? serverOf(NavLocation l) => switch (l) {
  ServerHomeLocation(:final serverId) => serverId,
  ChannelLocation(:final serverId) => serverId,
  MessageLocation(conversation: ChannelRef(:final serverId)) => serverId,
  _ => null,
};

class ServerRail extends StatelessWidget {
  const ServerRail({super.key, this.tile = Sizes.railTile});
  final double tile;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final lists = listsOf(context);
    final desktop = !FormFactor.of(context).isPhone;
    return ValueListenableBuilder<NavLocation>(
      valueListenable: session.nav.location,
      builder: (context, l, _) => QueryBuilder<List<RailServer>>(
        query: (q) => q.queries.rail(),
        builder: (context, data) {
          final servers = data ?? const [];
          final current = serverOf(l);
          return ListView(
            key: const Key('rail'),
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              QueryBuilder<List<ConversationItem>>(
                query: (q) => q.queries.conversations(),
                builder: (context, c) {
                  final pings = (c ?? const <ConversationItem>[]).fold<int>(0, (a, x) => a + x.badges.mentions);
                  return RailTile(
                    key: const Key('rail-home'),
                    label: 'Home',
                    size: tile,
                    active: isHomeArea(l) && !(l is InboxLocation && desktop),
                    home: true,
                    mentions: pings,
                    onTap: () => session.nav.go(const HomeLocation()),
                    child: FlameMark(size: tile * .5),
                  );
                },
              ),
              if (desktop)
                RailTile(
                  key: const Key('rail-inbox'),
                  label: 'Notifications',
                  size: tile,
                  active: l is InboxLocation,
                  onTap: () => session.nav.go(const InboxLocation()),
                  child: const Icon(CindrlyIcons.inbox, size: 22),
                ),
              Center(
                child: Container(
                  width: 28,
                  height: 2,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  color: context.tokens.line2,
                ),
              ),
              for (final s in servers)
                RailTile(
                  key: Key('rail-server-${s.id}'),
                  label: s.name,
                  size: tile,
                  active: current == s.id,
                  unread: s.badges.unread,
                  mentions: s.badges.mentions,
                  onTap: () async => session.nav.go(await lists.serverEntry(s.id)),
                  onMenu: (at) => showServerMenu(context, s.id, at: at),
                  child: ServerInitials(name: s.name, size: tile),
                ),
              RailTile(
                key: const Key('rail-add'),
                label: 'Add a server',
                size: tile,
                add: true,
                onTap: () => showAddServer(context),
                child: const Icon(CindrlyIcons.add, size: 24),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A server's initials on its tile (the web: first letters of its first words).
class ServerInitials extends StatelessWidget {
  const ServerInitials({super.key, required this.name, required this.size});
  final String name;
  final double size;

  static String of(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    return words.take(3).map((w) => w.characters.first).join();
  }

  @override
  Widget build(BuildContext context) {
    final initials = of(name);
    return Text(
      initials,
      textScaler: TextScaler.noScaling,
      style: cindrlyStyle(
        family: Fonts.display,
        size: initials.length > 2 ? size * .28 : size * .34,
        weight: 700,
        color: context.tokens.text,
      ),
    );
  }
}

/// A server's initials on a small rounded square, for lists outside the rail (Home, Settings).
class ServerBadge extends StatelessWidget {
  const ServerBadge({super.key, required this.name, this.size = 32});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: context.tokens.s3, borderRadius: BorderRadius.circular(size * .3)),
    child: ExcludeSemantics(
      child: ServerInitials(name: name, size: size),
    ),
  );
}

/// One rail tile: 44 px rounded square (48 on phones), the accent "socket" ring when active, unread dot top-right,
/// mention badge bottom-right.
class RailTile extends StatelessWidget {
  const RailTile({
    super.key,
    required this.label,
    required this.child,
    required this.onTap,
    this.size = Sizes.railTile,
    this.active = false,
    this.home = false,
    this.add = false,
    this.unread = false,
    this.mentions = 0,
    this.onMenu,
  });
  final String label;
  final Widget child;
  final VoidCallback onTap;
  final double size;
  final bool active, home, add, unread;
  final int mentions;
  final void Function(Offset? at)? onMenu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fill = home && active ? t.accent : t.s2;
    final fg = home ? (active ? t.onAccent : t.accent) : (add ? t.ok : t.text);
    final sem = [label, if (mentions > 0) '$mentions mentions', if (unread && mentions == 0) 'unread'].join(', ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Center(
        child: Semantics(
          button: true,
          selected: active,
          label: sem,
          onTap: onTap,
          onLongPress: onMenu == null ? null : () => onMenu!(null),
          excludeSemantics: true,
          child: Tooltip(
            message: label,
            child: GestureDetector(
              onSecondaryTapUp: onMenu == null ? null : (d) => onMenu!(d.globalPosition),
              onLongPress: onMenu == null ? null : () => onMenu!(null),
              child: SizedBox.square(
                dimension: size + 8,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    if (active && !home)
                      Container(
                        width: size + 8,
                        height: size + 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Sizes.rLg + 4),
                          border: Border.all(color: t.accent.withValues(alpha: .15), width: 5),
                        ),
                      ),
                    Material(
                      color: fill,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Sizes.rLg),
                        side: active && !home ? BorderSide(color: t.accent, width: 2) : BorderSide.none,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: onTap,
                        hoverColor: t.hover,
                        child: SizedBox.square(
                          dimension: size,
                          child: Center(
                            child: IconTheme(
                              data: IconThemeData(color: fg),
                              child: DefaultTextStyle.merge(
                                style: TextStyle(color: fg),
                                child: child,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (unread && !active)
                      Positioned(
                        top: 2,
                        right: 2,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: t.text,
                            shape: BoxShape.circle,
                            border: Border.all(color: t.s1, width: 2.5),
                          ),
                        ),
                      ),
                    if (mentions > 0)
                      Positioned(
                        bottom: -2,
                        right: -2,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: t.s1, width: 2.5),
                          ),
                          child: CountBadge(count: mentions),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
