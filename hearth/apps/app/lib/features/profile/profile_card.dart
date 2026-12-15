// L9, the profile card (M4 spec §2.2; app.js openProfile): avatar with presence, name, username, custom status, the
// "About me" text, servers in common, and Message / the friend action / More (View profile is the card itself).
// Opened as the ProfileLocation overlay (a dialog on desktop and tablet, a page on phones).
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../friends/friends_page.dart' show statusLabel;
import '../home/lists_ui.dart';
import 'user_menu.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, required this.location});
  final ProfileLocation location;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return ProfileCard(userId: location.userId, onClose: () => session.nav.closeOverlay(location));
  }
}

class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.userId, this.onClose});
  final String userId;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    final self = userId == session.userId;
    return QueryBuilder<Person?>(
      id: userId,
      query: (q) => q.queries.person(userId),
      builder: (context, stored) {
        final p = stored ?? Person.unknown(userId);
        final about = p.profile['bio'] is String ? (p.profile['bio'] as String).trim() : '';
        return SingleChildScrollView(
          key: const Key('profile-card'),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PersonAvatar(person: p, size: 72),
                  const Spacer(),
                  if (onClose != null) IconBtn(icon: CindrlyIcons.close, label: 'Close', onPressed: onClose),
                ],
              ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(p.shownName, key: const Key('profile-name'), style: s.dialogTitle),
              ),
              Row(
                children: [
                  Flexible(
                    child: Text(p.username, style: s.small, overflow: TextOverflow.ellipsis),
                  ),
                  if (p.bot) ...[const SizedBox(width: 6), const _Tag('BOT')],
                ],
              ),
              const SizedBox(height: 6),
              ValueListenableBuilder<Map<String, String>>(
                valueListenable: session.presence,
                builder: (context, live, _) {
                  final pres = self
                      ? (p.status ?? presenceOf(live, p.id, p.presence))
                      : presenceOf(live, p.id, p.presence);
                  return Row(
                    children: [
                      PresenceDot(state: pres == 'invisible' ? 'offline' : pres),
                      const SizedBox(width: 6),
                      Text(statusLabel(pres), style: s.meta),
                    ],
                  );
                },
              ),
              if ((p.customStatus ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(p.customStatus!, key: const Key('profile-custom-status'), style: s.body),
              ],
              if (about.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('ABOUT ME', style: s.groupLabel),
                const SizedBox(height: 4),
                Text(about, style: s.body),
              ],
              if (!self)
                QueryBuilder<List<String>>(
                  id: 'shared-$userId',
                  query: (q) => q.queries.sharedServers(userId),
                  builder: (context, shared) => (shared == null || shared.isEmpty)
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('SERVERS IN COMMON — ${shared.length}', style: s.groupLabel),
                              const SizedBox(height: 4),
                              Text(shared.join(', '), key: const Key('profile-shared'), style: s.small),
                            ],
                          ),
                        ),
                ),
              const SizedBox(height: 18),
              if (self)
                OutlinedButton(
                  key: const Key('profile-edit'),
                  onPressed: () {
                    onClose?.call();
                    session.nav.openOverlay(const SettingsLocation(SettingsSection.myProfile));
                  },
                  child: const Text('Edit profile'),
                )
              else
                _Actions(person: p),
            ],
          ),
        );
      },
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.person});
  final Person person;

  @override
  Widget build(BuildContext context) {
    final lists = listsOf(context);
    final p = person;
    return QueryBuilder<String?>(
      id: 'rel-${p.id}',
      query: (q) => q.queries.relationship(p.id),
      builder: (context, rel) {
        final friend = switch (rel) {
          'mutual' || 'friend' => null,
          'outgoing' => OutlinedButton(
            key: const Key('profile-cancel'),
            onPressed: () => runAction(context, () => lists.removeFriend(p.id)),
            child: const Text('Request sent'),
          ),
          'incoming' => OutlinedButton(
            key: const Key('profile-accept'),
            onPressed: () => runAction(context, () => lists.acceptFriend(p.id)),
            child: const Text('Accept friend request'),
          ),
          'blocked' => null,
          _ => OutlinedButton(
            key: const Key('profile-add-friend'),
            onPressed: () => runAction(context, () => lists.addFriend(p.username)),
            child: const Text('Add friend'),
          ),
        };
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (rel != 'blocked')
              FilledButton(
                key: const Key('profile-message'),
                onPressed: () => runAction(context, () async {
                  final session = SessionScope.of(context);
                  await lists.openDm(p.id);
                  session.nav.closeOverlay(ProfileLocation(p.id));
                }),
                child: const Text('Message'),
              ),
            ?friend,
            IconBtn(
              key: const Key('profile-more'),
              icon: CindrlyIcons.more,
              label: 'More',
              onPressed: () => showUserMenu(context, p, withProfile: false),
            ),
          ],
        );
      },
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(Sizes.rXs)),
      child: Text(text, style: CindrlyText(t).meta.copyWith(color: t.onAccent, fontSize: 10)),
    );
  }
}
