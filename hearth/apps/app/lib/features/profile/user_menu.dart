// The menu a person's row, avatar or card opens (friend rows, member rows, the profile card): View profile, Message,
// the UserActionRegistry's items (TRUST: Verify encryption, Report, Block) and the friend action that fits.
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/widgets/dialogs.dart';
import '../home/lists_ui.dart';

Future<void> showUserMenu(
  BuildContext context,
  Person p, {
  Offset? at,
  String? serverId,
  bool withProfile = true,
}) async {
  final session = SessionScope.of(context);
  final lists = listsOf(context);
  final self = p.id == session.userId;
  final rel = self ? null : await lists.queries.relationship(p.id).first;
  if (!context.mounted) return;
  final c = UserActionContext(userId: p.id, serverId: serverId, isSelf: self);
  final extra = session.registries.userActions.forUser(c);
  await showListMenu(context, at: at, title: p.shownName, [
    if (withProfile)
      MenuItemSpec(
        'View profile',
        () async => session.nav.openOverlay(ProfileLocation(p.id)),
        icon: CindrlyIcons.person,
        key: const Key('menu-profile'),
      ),
    if (!self)
      MenuItemSpec('Message', () => lists.openDm(p.id), icon: CindrlyIcons.messages, key: const Key('menu-message')),
    if (extra.isNotEmpty) menuDivider,
    for (final a in extra)
      MenuItemSpec(a.label, () => a.run(context, c), icon: a.icon, danger: a.danger, key: Key('menu-${a.id}')),
    if (!self) ...[menuDivider, ...friendMenuItems(context, p, rel)],
  ]);
}

/// The friend action for a relationship (null: none, 'mutual', 'outgoing', 'incoming', 'blocked').
List<MenuItemSpec> friendMenuItems(BuildContext context, Person p, String? rel) {
  final lists = listsOf(context);
  return switch (rel) {
    'mutual' || 'friend' => [
      MenuItemSpec(
        'Remove friend',
        () => confirmRemoveFriend(context, p),
        danger: true,
        key: const Key('menu-unfriend'),
      ),
    ],
    'outgoing' => [MenuItemSpec('Cancel request', () => lists.removeFriend(p.id), key: const Key('menu-cancel'))],
    'incoming' => [
      MenuItemSpec('Accept friend request', () => lists.acceptFriend(p.id), key: const Key('menu-accept')),
      MenuItemSpec('Ignore', () => lists.removeFriend(p.id), key: const Key('menu-ignore')),
    ],
    'blocked' => const [],
    _ => [MenuItemSpec('Add friend', () => lists.addFriend(p.username), key: const Key('menu-add-friend'))],
  };
}

/// "Remove `name`?" (the web's words).
Future<void> confirmRemoveFriend(BuildContext context, Person p) async {
  final lists = listsOf(context);
  final ok = await confirm(
    context,
    title: 'Remove ${p.shownName}?',
    message: 'You can add them again later.',
    confirmLabel: 'Remove friend',
    danger: true,
  );
  if (ok && context.mounted) await runAction(context, () => lists.removeFriend(p.id));
}
