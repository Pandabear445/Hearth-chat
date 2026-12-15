// SHELL's placeholder panes (M4 spec §2.4, §8.3): what the shells show until LISTS and MESSAGES register their own
// rail, sidebar, main pane, member panel and phone tabs. Each says plainly what will be there.
import 'package:material_ui/material_ui.dart';

import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../contracts/contracts.dart';

/// A pane's "nothing here yet" body.
class PanePlaceholder extends StatelessWidget {
  const PanePlaceholder({super.key, required this.text, this.title, this.icon});
  final String text;
  final String? title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => EmptyState(text: text, title: title, icon: icon);
}

/// The sidebar's or main pane's 52 px head.
class PaneHeader extends StatelessWidget {
  const PaneHeader({super.key, required this.child, this.leading, this.trailing = const []});
  final Widget child;
  final Widget? leading;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      // At least the usual height; large text makes it taller rather than overflowing (§5.8).
      constraints: const BoxConstraints(minHeight: Sizes.headH),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Expanded(child: child),
          ...trailing,
        ],
      ),
    );
  }
}

/// The rail until LISTS's L1: the home tile alone.
class PlaceholderRail extends StatelessWidget {
  const PlaceholderRail({super.key, this.tile = Sizes.railTile});
  final double tile;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final nav = SessionScope.of(context).nav;
    return ValueListenableBuilder<NavLocation>(
      valueListenable: nav.location,
      builder: (context, l, _) {
        final home = l is HomeLocation || l is FriendsLocation || l is DmLocation || l is InboxLocation;
        return Column(
          children: [
            const SizedBox(height: 12),
            Semantics(
              button: true,
              selected: home,
              label: 'Home',
              child: InkWell(
                key: const Key('rail-home'),
                borderRadius: BorderRadius.circular(Sizes.rLg),
                onTap: () => nav.go(const HomeLocation()),
                child: Container(
                  width: tile,
                  height: tile,
                  decoration: BoxDecoration(
                    color: home ? t.accent : t.s2,
                    borderRadius: BorderRadius.circular(Sizes.rLg),
                  ),
                  alignment: Alignment.center,
                  child: FlameMark(size: tile * .5, color: home ? t.onAccent : t.accent),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(width: 28, height: 2, color: t.line2),
          ],
        );
      },
    );
  }
}

/// The sidebar body until LISTS's L3/L4.
Widget placeholderSidebar(BuildContext context, NavLocation l) => const PanePlaceholder(
  icon: CindrlyIcons.messages,
  text: 'Your servers, channels and conversations will be listed here.',
);

/// The main pane until LISTS's L2 and MESSAGES's M1.
Widget placeholderMain(BuildContext context, NavLocation l) {
  final t = context.tokens;
  final title = switch (l) {
    HomeLocation() => 'Home',
    FriendsLocation() => 'Friends',
    InboxLocation() => 'Notifications',
    ServerHomeLocation() => 'Server',
    ChannelLocation() || GroupLocation() || DmLocation() || MessageLocation() => 'Conversation',
    _ => '',
  };
  return Column(
    children: [
      PaneHeader(child: Text(title, style: CindrlyText(t).title)),
      const Expanded(
        child: PanePlaceholder(
          icon: CindrlyIcons.messages,
          title: 'Nothing to show yet',
          text: 'Conversations open here once this version of the app can show them.',
        ),
      ),
    ],
  );
}

/// The member panel until LISTS's L8.
Widget placeholderMembers(BuildContext context, NavLocation l) =>
    const PanePlaceholder(icon: CindrlyIcons.people, text: 'Members will be listed here.');

/// An overlay no package has registered a page for.
class MissingOverlay extends StatelessWidget {
  const MissingOverlay({super.key});

  @override
  Widget build(BuildContext context) =>
      const PanePlaceholder(icon: CindrlyIcons.info, text: 'This isn’t available in this version yet.');
}
