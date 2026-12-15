// L3's server menu (app.js 11130-11160): Mark as read, Invite people (if allowed), the notification level, Leave
// server (not the owner) or Leave group. Opened from the server header, a rail tile's right-click or long-press.
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/lists/model.dart';
import '../../ui/widgets/dialogs.dart';
import '../home/lists_ui.dart';
import '../invites/invite_dialog.dart';

Future<void> showServerMenu(BuildContext context, String serverId, {Offset? at}) async {
  final s = SessionScope.of(context);
  final lists = listsOf(context);
  final info = await lists.queries.server(serverId).first;
  if (info == null || !context.mounted) return;
  final prefs = await lists.queries.notifyPrefs().first;
  if (!context.mounted) return;
  final target = NotifyTarget.server(serverId);
  await showListMenu(context, at: at, title: info.name, [
    MenuItemSpec(
      'Mark as read',
      () => lists.markServerRead(serverId),
      icon: Icons.check,
      key: const Key('menu-mark-read'),
    ),
    if (info.canInvite(s.userId))
      MenuItemSpec(
        'Invite people',
        () => showInvite(context, serverId: serverId, serverName: info.name),
        icon: Icons.person_add_alt,
        key: const Key('menu-invite'),
      ),
    MenuItemSpec(
      'Notifications',
      () => showNotifyLevel(context, target, prefs[target], title: info.name, server: true),
      icon: Icons.notifications_none,
      key: const Key('menu-notify'),
    ),
    if (info.ownerId != s.userId || info.isGroup) ...[
      menuDivider,
      MenuItemSpec(
        info.isGroup ? 'Leave group' : 'Leave server',
        () => confirmLeave(context, info),
        icon: Icons.logout,
        danger: true,
        key: const Key('menu-leave'),
      ),
    ],
  ]);
}

/// The level choices as their own small menu (the web's "Notifications ›" row).
Future<void> showNotifyLevel(
  BuildContext context,
  String target,
  NotifyPref? pref, {
  required String title,
  bool server = false,
}) => showListMenu(context, notifyChoices(context, target, pref, server: server), title: 'Notifications: $title');

/// L14: "Leave `server`?" / "Leave group?", the web's words.
Future<void> confirmLeave(BuildContext context, ServerInfo info) async {
  final lists = listsOf(context);
  final ok = await confirm(
    context,
    title: info.isGroup ? 'Leave group?' : 'Leave ${info.name}?',
    message: info.isGroup
        ? 'You won’t get its messages anymore unless someone adds you back.'
        : 'You can rejoin with an invite.',
    confirmLabel: 'Leave',
    danger: true,
  );
  if (!ok || !context.mounted) return;
  await runAction(context, () => lists.leave(info.id));
}
