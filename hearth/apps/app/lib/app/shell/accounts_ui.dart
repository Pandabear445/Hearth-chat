// A10, the account switcher (M4 spec §2.1, §5.3), and the user panel at the bottom of the desktop sidebar that opens
// it. The phone's "You" tab shows the same list ([AccountList]).
import 'package:material_ui/material_ui.dart';

import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../accounts/account_registry.dart';
import '../app_services.dart';
import '../contracts/contracts.dart';
import '../errors.dart';

/// The signed-in accounts with their unread dots, "Add account" and "Sign out" per account.
class AccountList extends StatelessWidget {
  const AccountList({super.key, this.onDone});

  /// Called after a switch or "Add account" (closes the sheet it is in).
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    return ListenableBuilder(
      listenable: Listenable.merge([app.registry, app.sessions, app.sessions.unread]),
      builder: (context, _) {
        final accounts = app.registry.accounts;
        final active = app.registry.activeKey;
        final unread = app.sessions.unread.value;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final a in accounts)
              _AccountRow(
                entry: a,
                active: a.accountKey == active,
                unread: unread[a.accountKey] ?? false,
                onTap: a.accountKey == active
                    ? null
                    : () async {
                        onDone?.call();
                        try {
                          await app.sessions.switchTo(a.accountKey);
                        } catch (e) {
                          app.toaster.error(describe(e));
                        }
                      },
                onSignOut: () => signOutWithConfirm(context, app, a),
              ),
            const SizedBox(height: 4),
            if (!app.registry.full)
              ListTile(
                key: const Key('add-account'),
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: t.s3,
                  child: Icon(CindrlyIcons.add, size: 18, color: t.text),
                ),
                title: Text('Add account', style: s.rowLabel),
                onTap: () {
                  onDone?.call();
                  app.addingAccount.value = true;
                },
              )
            else
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('You can be signed in to $maxAccounts accounts at once.', style: s.meta),
              ),
          ],
        );
      },
    );
  }
}

Future<void> signOutWithConfirm(BuildContext context, AppServices app, AccountEntry a) async {
  final ok = await confirm(
    context,
    title: 'Sign out of ${a.shownName}?',
    message:
        'This device forgets the account on ${a.host}: its messages and keys are removed from here. You can sign in '
        'again with your password.',
    confirmLabel: 'Sign out',
    danger: true,
  );
  if (!ok) return;
  try {
    await app.sessions.signOut(a.accountKey);
  } catch (e) {
    app.toaster.error(describe(e));
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.entry,
    required this.active,
    required this.unread,
    required this.onTap,
    required this.onSignOut,
  });
  final AccountEntry entry;
  final bool active, unread;
  final VoidCallback? onTap;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return ListTile(
      key: Key('account-${entry.accountKey}'),
      selected: active,
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          CindrlyAvatar(name: entry.shownName, id: entry.userId, size: 32),
          if (unread)
            Positioned(
              right: -2,
              top: -2,
              child: Semantics(
                label: 'Unread',
                child: Container(
                  key: const Key('unread-dot'),
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: t.text,
                    shape: BoxShape.circle,
                    border: Border.all(color: t.s1, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
      title: Text(entry.shownName, style: s.rowLabel, overflow: TextOverflow.ellipsis),
      subtitle: Text('${entry.username} · ${entry.host}', style: s.meta, overflow: TextOverflow.ellipsis),
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active) Icon(CindrlyIcons.check, size: 18, color: t.accentInk, semanticLabel: 'Current account'),
          IconBtn(icon: CindrlyIcons.logout, label: 'Sign out of ${entry.shownName}', onPressed: onSignOut),
        ],
      ),
    );
  }
}

/// Opens A10 (a popover-sized dialog on desktop, a sheet on phones).
Future<void> showAccountSwitcher(BuildContext context) => showCindrlyModal<void>(
  context,
  title: 'Accounts',
  builder: (c) => AccountList(onDone: () => Navigator.of(c).pop()),
);

/// The user panel at the bottom of the sidebar: avatar, name, server; click for A10, gear for Settings.
class UserPanel extends StatelessWidget {
  const UserPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final app = AppScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    final entry = app.registry.active;
    final name = entry?.shownName ?? session.username;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: t.s2.withValues(alpha: .6),
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: 'Accounts: $name on ${session.origin.host}',
              child: InkWell(
                key: const Key('user-panel'),
                borderRadius: BorderRadius.circular(Sizes.rSm),
                onTap: () => showAccountSwitcher(context),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        ValueListenableBuilder<Map<String, String>>(
                          valueListenable: session.presence,
                          builder: (_, p, _) =>
                              CindrlyAvatar(name: name, id: session.userId, size: 32, presence: p[session.userId]),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: s.metaStrong.copyWith(color: t.text),
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(session.origin.host, style: s.meta, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconBtn(
            key: const Key('open-settings'),
            icon: CindrlyIcons.settings,
            label: 'Settings',
            onPressed: () => session.nav.openOverlay(const SettingsLocation()),
          ),
        ],
      ),
    );
  }
}
