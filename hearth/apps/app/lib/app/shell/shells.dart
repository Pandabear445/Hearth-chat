// The three shells (M4 spec §3): desktop islands (rail, sidebar, main, members), tablet (members float over the
// conversation), phone (tabs and a page stack). They draw whatever the session's PaneRegistry holds (SHELL's
// placeholders until LISTS and MESSAGES register theirs) and the overlays the Nav has open.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/settings/settings_view.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../app_services.dart';
import '../contracts/contracts.dart';
import 'accounts_ui.dart';
import 'connection_banner.dart';
import 'placeholders.dart';

/// Locations that show a conversation (the phone pushes them over the lists).
bool isConversation(NavLocation l) =>
    l is ChannelLocation || l is DmLocation || l is GroupLocation || l is MessageLocation;

/// Locations where the member panel means something.
bool hasMembers(NavLocation l) => l is ChannelLocation || l is GroupLocation || l is ServerHomeLocation;

class _ShellControls implements ShellControls {
  _ShellControls(this.prefsOpen, this.save);
  final ValueNotifier<bool> prefsOpen;
  final void Function(bool) save;

  @override
  ValueListenable<bool> get membersOpen => prefsOpen;

  @override
  void toggleMembers([bool? open]) {
    prefsOpen.value = open ?? !prefsOpen.value;
    save(prefsOpen.value);
  }
}

/// Picks the shell for the window's size and draws the open overlays above it.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  _ShellControls? _controls;
  FormFactor? _ff;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ff = FormFactor.of(context);
    if (_controls == null || ff != _ff) {
      final prefs = AppScope.of(context).prefs;
      final desktop = ff == FormFactor.desktop;
      // Desktop remembers the panel per device; on tablets and phones it starts closed each time.
      _controls = _ShellControls(ValueNotifier(desktop && prefs.membersPanel), (v) {
        if (desktop) prefs.setMembersPanel(v);
      });
      _ff = ff;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final ff = FormFactor.of(context);
    final shell = switch (ff) {
      FormFactor.desktop => const DesktopShell(),
      FormFactor.tablet => const TabletShell(),
      FormFactor.phone => const PhoneShell(),
    };
    return ShellScope(
      controls: _controls!,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
              session.nav.openOverlay(const SettingsLocation()),
          const SingleActivator(LogicalKeyboardKey.comma, meta: true): () =>
              session.nav.openOverlay(const SettingsLocation()),
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (session.nav.overlays.value.isNotEmpty) session.nav.back();
          },
        },
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              Positioned.fill(
                child: ValueListenableBuilder<List<OverlayLocation>>(
                  valueListenable: session.nav.overlays,
                  builder: (context, overlays, child) => ExcludeFocus(excluding: overlays.isNotEmpty, child: child!),
                  child: shell,
                ),
              ),
              Positioned.fill(child: OverlayLayer(session: session)),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------------------------------------- desktop

class DesktopShell extends StatelessWidget {
  const DesktopShell({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final panes = session.registries.panes;
    final t = context.tokens;
    return Material(
      color: t.bg,
      child: ValueListenableBuilder<NavLocation>(
        valueListenable: session.nav.location,
        builder: (context, l, _) => ValueListenableBuilder<bool>(
          valueListenable: ShellScope.of(context).membersOpen,
          builder: (context, members, _) => Padding(
            padding: const EdgeInsets.all(Sizes.gap),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: Sizes.railW,
                  child: Island(key: const Key('island-rail'), color: t.s1, child: _rail(context)),
                ),
                const SizedBox(width: Sizes.gap),
                SizedBox(
                  width: Sizes.sideW,
                  child: Island(key: const Key('island-sidebar'), color: t.s1, child: _sidebar(context, l)),
                ),
                const SizedBox(width: Sizes.gap),
                Expanded(
                  child: Island(key: const Key('island-main'), color: t.s2, child: _main(context, l)),
                ),
                if (members && hasMembers(l)) ...[
                  const SizedBox(width: Sizes.gap),
                  SizedBox(
                    width: Sizes.membersW,
                    child: Island(
                      key: const Key('island-members'),
                      color: t.s1,
                      child: panes.buildMembers(context, l) ?? placeholderMembers(context, l),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _rail(BuildContext context, {double tile = Sizes.railTile}) =>
    SessionScope.of(context).registries.panes.buildRail(context) ?? PlaceholderRail(tile: tile);

Widget _sidebar(BuildContext context, NavLocation l) {
  final panes = SessionScope.of(context).registries.panes;
  return Column(
    children: [
      Expanded(child: panes.buildSidebar(context, l) ?? placeholderSidebar(context, l)),
      panes.buildUserPanel(context) ?? const UserPanel(),
    ],
  );
}

Widget _main(BuildContext context, NavLocation l) {
  final session = SessionScope.of(context);
  return Column(
    children: [
      ConnectionBanner(session: session),
      Expanded(child: session.registries.panes.buildMain(context, l) ?? placeholderMain(context, l)),
    ],
  );
}

// ---------------------------------------------------------------------------------------------------- tablet

class TabletShell extends StatelessWidget {
  const TabletShell({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final panes = session.registries.panes;
    final t = context.tokens;
    final narrow = MediaQuery.sizeOf(context).width <= FormFactor.narrowTabletMax;
    final controls = ShellScope.of(context);
    return Material(
      color: t.bg,
      child: ValueListenableBuilder<NavLocation>(
        valueListenable: session.nav.location,
        builder: (context, l, _) => Padding(
          padding: const EdgeInsets.all(Sizes.gap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: Sizes.railW,
                child: Island(key: const Key('island-rail'), color: t.s1, child: _rail(context)),
              ),
              const SizedBox(width: Sizes.gap),
              SizedBox(
                width: Sizes.sideW,
                child: Island(key: const Key('island-sidebar'), color: t.s1, child: _sidebar(context, l)),
              ),
              const SizedBox(width: Sizes.gap),
              Expanded(
                child: Island(
                  key: const Key('island-main'),
                  color: t.s2,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: controls.membersOpen,
                    builder: (context, open, _) {
                      final show = open && hasMembers(l);
                      final members = panes.buildMembers(context, l) ?? placeholderMembers(context, l);
                      return Stack(
                        children: [
                          Positioned.fill(child: _main(context, l)),
                          if (show && narrow)
                            // 761–900: the panel takes the conversation's place, with a Back arrow.
                            Positioned.fill(
                              child: ColoredBox(
                                key: const Key('members-full'),
                                color: t.s1,
                                child: Column(
                                  children: [
                                    PaneHeader(
                                      leading: IconBtn(
                                        icon: CindrlyIcons.back,
                                        label: 'Back',
                                        onPressed: () => controls.toggleMembers(false),
                                      ),
                                      child: Text('Members', style: CindrlyText(t).title),
                                    ),
                                    Expanded(child: members),
                                  ],
                                ),
                              ),
                            )
                          else if (show) ...[
                            Positioned.fill(
                              top: Sizes.headH,
                              child: GestureDetector(
                                key: const Key('members-scrim'),
                                onTap: () => controls.toggleMembers(false),
                                child: ColoredBox(color: t.scrim.withValues(alpha: .35)),
                              ),
                            ),
                            Positioned(
                              top: Sizes.headH + 8,
                              bottom: 8,
                              right: 8,
                              width: Sizes.membersW,
                              child: Container(
                                key: const Key('members-float'),
                                decoration: BoxDecoration(
                                  color: t.s1,
                                  borderRadius: BorderRadius.circular(Sizes.rLg),
                                  border: Border.all(color: t.line),
                                  boxShadow: t.popShadow,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: members,
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------------------------------- phone

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key});

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  PhoneTab _tab = PhoneTab.home;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    return ValueListenableBuilder<NavLocation>(
      valueListenable: session.nav.location,
      builder: (context, l, _) {
        if (l is InboxLocation) _tab = PhoneTab.inbox;
        final page = isConversation(l) ? _conversation(context, l) : _tabs(context, l);
        final reduce = MediaQuery.disableAnimationsOf(context) || ReduceMotion.of(context);
        return Material(
          color: t.bg,
          // The one system Back handler: Nav.back() closes the top overlay (or lets a page take the step), else
          // leaves the conversation. Overlays and settings sections add no PopScope of their own, since every
          // PopScope on the route would run for the same press.
          child: ValueListenableBuilder<List<OverlayLocation>>(
            valueListenable: session.nav.overlays,
            builder: (context, overlays, child) => PopScope(
              canPop: !isConversation(l) && overlays.isEmpty,
              onPopInvokedWithResult: (did, _) {
                if (!did) session.nav.back();
              },
              child: child!,
            ),
            child: AnimatedSwitcher(
              duration: reduce ? Duration.zero : Motion.phoneStack,
              switchInCurve: Motion.phoneEase,
              transitionBuilder: (child, a) => SlideTransition(
                position: Tween(begin: const Offset(.25, 0), end: Offset.zero).animate(a),
                child: FadeTransition(opacity: a, child: child),
              ),
              child: KeyedSubtree(key: ValueKey(isConversation(l) ? 'conv' : 'tabs'), child: page),
            ),
          ),
        );
      },
    );
  }

  Widget _conversation(BuildContext context, NavLocation l) {
    final session = SessionScope.of(context);
    final controls = ShellScope.of(context);
    final t = context.tokens;
    return SafeArea(
      child: EdgeSwipe(
        // A swipe from the left edge goes back; a swipe left opens the members (as the web's phone-nav.js).
        onBack: session.nav.back,
        onLeft: hasMembers(l) ? () => controls.toggleMembers(true) : null,
        child: ValueListenableBuilder<bool>(
          valueListenable: controls.membersOpen,
          builder: (context, open, _) {
            if (open && hasMembers(l)) {
              return Column(
                key: const Key('members-page'),
                children: [
                  PaneHeader(
                    leading: IconBtn(
                      icon: CindrlyIcons.back,
                      label: 'Back',
                      onPressed: () => controls.toggleMembers(false),
                    ),
                    child: Text('Members', style: CindrlyText(t).title),
                  ),
                  Expanded(child: session.registries.panes.buildMembers(context, l) ?? placeholderMembers(context, l)),
                ],
              );
            }
            return ColoredBox(color: t.s2, child: _main(context, l));
          },
        ),
      ),
    );
  }

  Widget _tabs(BuildContext context, NavLocation l) {
    final session = SessionScope.of(context);
    final panes = session.registries.panes;
    final t = context.tokens;
    final body = switch (_tab) {
      PhoneTab.home =>
        panes.buildPhoneTab(context, PhoneTab.home) ??
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: Sizes.railW,
                  child: ColoredBox(
                    color: t.bg,
                    child: _rail(context, tile: Sizes.phoneRailTile),
                  ),
                ),
                Expanded(
                  child: ColoredBox(
                    color: t.s1,
                    child: panes.buildSidebar(context, l) ?? placeholderSidebar(context, l),
                  ),
                ),
              ],
            ),
      PhoneTab.messages =>
        panes.buildPhoneTab(context, PhoneTab.messages) ??
            const PanePlaceholder(icon: CindrlyIcons.messages, text: 'Your direct messages will be listed here.'),
      PhoneTab.inbox =>
        panes.buildPhoneTab(context, PhoneTab.inbox) ??
            const PanePlaceholder(icon: CindrlyIcons.inbox, text: 'Mentions and replies will show up here.'),
      PhoneTab.you => panes.buildPhoneTab(context, PhoneTab.you) ?? const YouPage(),
    };
    return Column(
      children: [
        Expanded(
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                ConnectionBanner(session: session),
                Expanded(child: body),
              ],
            ),
          ),
        ),
        NavigationBar(
          key: const Key('tab-bar'),
          height: Sizes.tabBarH,
          selectedIndex: _tab.index,
          onDestinationSelected: (i) {
            setState(() => _tab = PhoneTab.values[i]);
            if (_tab == PhoneTab.inbox) {
              session.nav.go(const InboxLocation());
            } else if (l is InboxLocation) {
              session.nav.go(const HomeLocation());
            }
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(CindrlyIcons.home),
              selectedIcon: Icon(CindrlyIcons.homeFilled),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(CindrlyIcons.messages),
              selectedIcon: Icon(CindrlyIcons.messagesFilled),
              label: 'Messages',
            ),
            NavigationDestination(
              icon: Icon(CindrlyIcons.inbox),
              selectedIcon: Icon(CindrlyIcons.inboxFilled),
              label: 'Notifications',
            ),
            NavigationDestination(
              icon: Icon(CindrlyIcons.you),
              selectedIcon: Icon(CindrlyIcons.youFilled),
              label: 'You',
            ),
          ],
        ),
      ],
    );
  }
}

/// The phone's "You" tab (SHELL's): who you are, A10's accounts, Settings.
class YouPage extends StatelessWidget {
  const YouPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final app = AppScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    final name = app.registry.active?.shownName ?? session.username;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      children: [
        Row(
          children: [
            CindrlyAvatar(name: name, id: session.userId, size: 64),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: s.title.copyWith(fontSize: 20)),
                  Text('${session.username} · ${session.origin.host}', style: s.meta),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        SettingsGroup(title: 'Accounts', children: const [AccountList()]),
        SettingsGroup(
          children: [
            ListTile(
              key: const Key('you-settings'),
              minTileHeight: 48,
              leading: Icon(CindrlyIcons.settings, color: t.text2),
              title: Text('Settings', style: s.rowLabel),
              trailing: Icon(CindrlyIcons.chevronRight, color: t.muted),
              onTap: () => session.nav.openOverlay(const SettingsLocation()),
            ),
          ],
        ),
      ],
    );
  }
}

// -------------------------------------------------------------------------------------------------- overlays

/// The Nav's overlays: Settings as a large two-pane dialog (desktop, tablet) or a page (phone); other overlays from
/// the RouteRegistry as a dialog or page, a placeholder when no package registered one.
class OverlayLayer extends StatelessWidget {
  const OverlayLayer({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<OverlayLocation>>(
      valueListenable: session.nav.overlays,
      builder: (context, overlays, _) {
        if (overlays.isEmpty) return const SizedBox.shrink();
        return Stack(
          children: [
            for (final (i, o) in overlays.indexed)
              Positioned.fill(
                key: ValueKey(o),
                // Only the top overlay takes focus and is read out: what is under it (the shell, a lower overlay) is
                // out of Tab's reach and hidden from screen readers until it closes (§5.8).
                child: ExcludeFocus(
                  excluding: i != overlays.length - 1,
                  child: BlockSemantics(
                    child: FocusScope(autofocus: i == overlays.length - 1, child: _layer(context, o)),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _layer(BuildContext context, OverlayLocation o) {
    final t = context.tokens;
    final phone = FormFactor.of(context).isPhone;
    void close() => session.nav.closeOverlay(o);
    final content = o is SettingsLocation
        ? SettingsView(initial: o.section, onClose: close)
        : (session.registries.routes.build(context, o) ?? _MissingPage(onClose: close));
    if (phone) {
      // System Back reaches PhoneShell's PopScope, which closes the top overlay through the Nav.
      return Material(
        color: t.bg,
        child: SafeArea(child: content),
      );
    }
    final size = MediaQuery.sizeOf(context);
    final settings = o is SettingsLocation;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            key: const Key('overlay-scrim'),
            onTap: close,
            child: ColoredBox(color: t.scrim),
          ),
        ),
        Center(
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: settings ? 'Settings' : null,
            child: Container(
              width: settings ? (size.width - 48).clamp(320.0, 1040.0) : 480,
              height: settings ? (size.height - 48).clamp(320.0, 760.0) : null,
              constraints: BoxConstraints(maxHeight: size.height - 48),
              decoration: BoxDecoration(
                color: t.s2,
                borderRadius: BorderRadius.circular(Sizes.rXl),
                border: Border.all(color: t.line),
                boxShadow: t.popShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(type: MaterialType.transparency, child: content),
            ),
          ),
        ),
      ],
    );
  }
}

class _MissingPage extends StatelessWidget {
  const _MissingPage({required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Align(
        alignment: Alignment.topRight,
        child: IconBtn(icon: CindrlyIcons.close, label: 'Close', onPressed: onClose),
      ),
      const SizedBox(height: 160, child: MissingOverlay()),
    ],
  );
}

/// The phone conversation's swipes: right from within [edge] px of the left edge is Back, and a fast swipe left
/// anywhere is [onLeft]. A right swipe that starts further in is left to what is under it (a row's swipe to reply).
class EdgeSwipe extends StatefulWidget {
  const EdgeSwipe({super.key, required this.onBack, this.onLeft, this.edge = 24, required this.child});
  final VoidCallback onBack;
  final VoidCallback? onLeft;
  final double edge;
  final Widget child;

  @override
  State<EdgeSwipe> createState() => _EdgeSwipeState();
}

class _EdgeSwipeState extends State<EdgeSwipe> {
  bool _fromEdge = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onHorizontalDragStart: (d) => _fromEdge = d.localPosition.dx <= widget.edge,
    onHorizontalDragEnd: (d) {
      final v = d.primaryVelocity ?? 0;
      if (v > 600 && _fromEdge) {
        widget.onBack();
      } else if (v < -600) {
        widget.onLeft?.call();
      }
      _fromEdge = false;
    },
    child: widget.child,
  );
}
