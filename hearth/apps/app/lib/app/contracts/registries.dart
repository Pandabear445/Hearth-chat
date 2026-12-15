// Extension points packages register into at session start (M4 spec §8.3). Package `register(Session)` functions are
// called from lib/app/bootstrap.dart in a fixed order (LISTS, MESSAGES, TRUST), after SHELL's own defaults, so a
// package's registration replaces SHELL's placeholder for the same slot.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'nav.dart';

/// Overlay locations -> page builders (profile, safety number, invite; settings sections go in SettingsRegistry).
class RouteRegistry {
  final _builders = <Type, Widget Function(BuildContext, OverlayLocation)>{};

  void register<T extends OverlayLocation>(Widget Function(BuildContext context, T location) builder) =>
      _builders[T] = (c, l) => builder(c, l as T);

  bool handles(OverlayLocation l) => _builders.containsKey(l.runtimeType);

  Widget? build(BuildContext context, OverlayLocation l) => _builders[l.runtimeType]?.call(context, l);
}

/// One section of Settings (§2.6).
class SettingsEntry {
  const SettingsEntry({
    required this.section,
    required this.title,
    required this.icon,
    required this.builder,
    this.desktopOnly = false,
  });
  final SettingsSection section;
  final String title;
  final IconData icon;
  final WidgetBuilder builder;
  final bool desktopOnly;
}

class SettingsRegistry {
  final _entries = <SettingsSection, SettingsEntry>{};
  final _slots = <SettingsSection, List<WidgetBuilder>>{};

  /// Registers (or replaces) a section's page.
  void register(SettingsEntry e) => _entries[e.section] = e;

  /// Adds a block to another owner's section (TRUST adds Terms to About; M5 adds system notifications).
  void addSlot(SettingsSection s, WidgetBuilder b) => (_slots[s] ??= []).add(b);

  /// In §2.6's order.
  List<SettingsEntry> get entries => [for (final s in SettingsSection.values) ?_entries[s]];

  SettingsEntry? entry(SettingsSection s) => _entries[s];
  List<WidgetBuilder> slots(SettingsSection s) => List.unmodifiable(_slots[s] ?? const []);
}

/// What a user menu item is about.
class UserActionContext {
  const UserActionContext({required this.userId, this.serverId, this.isSelf = false});
  final String userId;
  final String? serverId;
  final bool isSelf;
}

/// An item in the profile card / member row / friend row menu (TRUST adds Verify encryption, Report, Block).
class UserAction {
  const UserAction({
    required this.id,
    required this.label,
    required this.run,
    this.icon,
    this.danger = false,
    this.visible,
  });
  final String id;
  final String label;
  final IconData? icon;
  final bool danger;
  final bool Function(UserActionContext c)? visible;
  final Future<void> Function(BuildContext context, UserActionContext c) run;
}

class UserActionRegistry {
  final _items = <UserAction>[];
  void register(UserAction a) {
    _items.removeWhere((x) => x.id == a.id);
    _items.add(a);
  }

  List<UserAction> forUser(UserActionContext c) => [
    for (final a in _items)
      if (a.visible?.call(c) ?? true) a,
  ];
}

/// What a message menu item is about.
class MessageActionContext {
  const MessageActionContext({
    required this.messageId,
    required this.conversation,
    required this.authorId,
    required this.own,
  });
  final String messageId;
  final ConversationRef conversation;
  final String authorId;
  final bool own;
}

/// An item in the message menu, after MESSAGES' own (TRUST: Report message).
class MessageAction {
  const MessageAction({
    required this.id,
    required this.label,
    required this.run,
    this.icon,
    this.danger = false,
    this.visible,
  });
  final String id;
  final String label;
  final IconData? icon;
  final bool danger;
  final bool Function(MessageActionContext c)? visible;
  final Future<void> Function(BuildContext context, MessageActionContext c) run;
}

class MessageActionRegistry {
  final _items = <MessageAction>[];
  void register(MessageAction a) {
    _items.removeWhere((x) => x.id == a.id);
    _items.add(a);
  }

  List<MessageAction> forMessage(MessageActionContext c) => [
    for (final a in _items)
      if (a.visible?.call(c) ?? true) a,
  ];
}

/// Slots in the conversation header (M1).
enum HeaderSlot {
  /// "End-to-end encrypted" / "Key changed" / "Not verified" (TRUST).
  encryption,

  /// The call button (M6; hidden in M4).
  call,
}

class HeaderSlotRegistry {
  final _slots = <HeaderSlot, Widget Function(BuildContext, ConversationRef)>{};
  void register(HeaderSlot s, Widget Function(BuildContext context, ConversationRef c) builder) => _slots[s] = builder;
  Widget? build(HeaderSlot s, BuildContext context, ConversationRef c) => _slots[s]?.call(context, c);
}

/// Can block sending in a conversation with a reason (TRUST: key changed in a DM, held, no key yet).
typedef ComposerGate = Stream<String?> Function(ConversationRef c);

class ComposerGateRegistry {
  final _gates = <ComposerGate>[];
  void register(ComposerGate g) => _gates.add(g);

  /// The first gate's reason that is set, or null when sending is allowed. Emits on every change.
  Stream<String?> reasonFor(ConversationRef c) {
    if (_gates.isEmpty) return Stream.value(null);
    late StreamController<String?> out;
    final latest = List<String?>.filled(_gates.length, null);
    final subs = <StreamSubscription<String?>>[];
    out = StreamController<String?>(
      onListen: () {
        for (var i = 0; i < _gates.length; i++) {
          subs.add(
            _gates[i](c).listen((r) {
              latest[i] = r;
              out.add(latest.firstWhere((x) => x != null, orElse: () => null));
            }, onError: out.addError),
          );
        }
        out.add(null);
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream.distinct();
  }
}

/// What a per-message decoration looks at.
class MessageDecorationContext {
  const MessageDecorationContext({required this.messageId, required this.authorId, required this.conversation});
  final String messageId;
  final String authorId;
  final ConversationRef conversation;
}

/// Per-message flags drawn by MESSAGES next to a message (binding mismatch, blocked author): null for none.
typedef MessageDecorator = Widget? Function(BuildContext context, MessageDecorationContext m);

class MessageDecoratorRegistry {
  final _items = <MessageDecorator>[];
  void register(MessageDecorator d) => _items.add(d);
  List<Widget> build(BuildContext context, MessageDecorationContext m) => [for (final d in _items) ?d(context, m)];
}

/// A full-screen gate shown over the app until it is done (terms, welcome). [active] says whether it is needed now.
class AppGate {
  const AppGate({required this.id, required this.order, required this.active, required this.builder});
  final String id;

  /// Lower first: terms (10) before welcome (20).
  final int order;
  final ValueListenable<bool> active;
  final Widget Function(BuildContext context) builder;
}

class GateRegistry {
  final _gates = <AppGate>[];
  void register(AppGate g) {
    _gates.removeWhere((x) => x.id == g.id);
    _gates
      ..add(g)
      ..sort((a, b) => a.order.compareTo(b.order));
  }

  List<AppGate> get gates => List.unmodifiable(_gates);
}

/// The panes the shells draw (SHELL ships placeholders; LISTS and MESSAGES register theirs).
class PaneRegistry {
  WidgetBuilder? _rail;
  Widget Function(BuildContext, NavLocation)? _sidebar;
  Widget Function(BuildContext, NavLocation)? _members;
  final _main = <(bool Function(NavLocation), Widget Function(BuildContext, NavLocation))>[];
  final _phoneTabs = <PhoneTab, WidgetBuilder>{};
  WidgetBuilder? _userPanel;

  /// The server rail (L1).
  void rail(WidgetBuilder b) => _rail = b;

  /// The sidebar body for a location: channel list (L3) or DM list (L4).
  void sidebar(Widget Function(BuildContext context, NavLocation l) b) => _sidebar = b;

  /// The member panel (L8).
  void members(Widget Function(BuildContext context, NavLocation l) b) => _members = b;

  /// The main pane for the locations [matches] accepts; later registrations are asked first.
  void main(bool Function(NavLocation l) matches, Widget Function(BuildContext context, NavLocation l) b) =>
      _main.insert(0, (matches, b));

  /// A phone tab's list page (Home, Messages, Notifications; You is SHELL's).
  void phoneTab(PhoneTab t, WidgetBuilder b) => _phoneTabs[t] = b;

  /// The extra content of the user panel at the bottom of the sidebar (status line; LISTS).
  void userPanel(WidgetBuilder b) => _userPanel = b;

  Widget? buildRail(BuildContext c) => _rail?.call(c);
  Widget? buildSidebar(BuildContext c, NavLocation l) => _sidebar?.call(c, l);
  Widget? buildMembers(BuildContext c, NavLocation l) => _members?.call(c, l);
  Widget? buildMain(BuildContext c, NavLocation l) {
    for (final (m, b) in _main) {
      if (m(l)) return b(c, l);
    }
    return null;
  }

  Widget? buildPhoneTab(BuildContext c, PhoneTab t) => _phoneTabs[t]?.call(c);
  Widget? buildUserPanel(BuildContext c) => _userPanel?.call(c);
}

enum PhoneTab { home, messages, inbox, you }

class Registries {
  final routes = RouteRegistry();
  final settings = SettingsRegistry();
  final userActions = UserActionRegistry();
  final messageActions = MessageActionRegistry();
  final headerSlots = HeaderSlotRegistry();
  final composerGates = ComposerGateRegistry();
  final decorators = MessageDecoratorRegistry();
  final appGates = GateRegistry();
  final panes = PaneRegistry();
}
