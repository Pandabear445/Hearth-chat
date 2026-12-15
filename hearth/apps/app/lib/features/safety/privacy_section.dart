// Settings → Privacy & safety (M4 spec §2.6): S10 your keys, S8 the word filter, the people you blocked, A13.
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/filter/filter_service.dart';
import '../../core/moderation/moderation_service.dart';
import '../../core/trust/trust_service.dart';
import '../moderation/report_page.dart';
import '../moderation/terms_and_account.dart';
import '../moderation/word_filter_section.dart';
import '../settings/settings_view.dart';
import 'own_keys.dart';
import 'safety_number_page.dart';

class PrivacySection extends StatelessWidget {
  const PrivacySection({
    super.key,
    required this.moderation,
    required this.filter,
    required this.stepUp,
    required this.username,
    required this.users,
    this.trust,
    this.actions,
  });
  final TrustService? trust;
  final TrustActions? actions;
  final ModerationService moderation;
  final FilterService filter;
  final StepUp stepUp;
  final String username;
  final UserDirectory users;

  @override
  Widget build(BuildContext context) {
    final tr = trust;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tr != null && actions != null)
          OwnKeysGroup(
            service: tr,
            actions: actions!,
            onGetVerified: () => showGetVerified(context, tr, actions: actions!),
          ),
        WordFilterSection(service: filter),
        BlockedGroup(moderation: moderation, users: users),
        DeleteAccountGroup(service: moderation, stepUp: stepUp, username: username),
      ],
    );
  }
}

class BlockedGroup extends StatelessWidget {
  const BlockedGroup({super.key, required this.moderation, required this.users});
  final ModerationService moderation;
  final UserDirectory users;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
    valueListenable: moderation.blocked,
    builder: (context, blocked, _) => SettingsGroup(
      title: 'Blocked people',
      hint: blocked.isEmpty ? 'You haven’t blocked anyone.' : null,
      children: [
        for (final id in blocked)
          StreamBuilder<UserInfo?>(
            stream: users.watch(id),
            builder: (context, snap) {
              final name = snap.data?.shownName ?? 'Someone';
              return SettingsRow(
                label: name,
                trailing: TextButton(
                  onPressed: () => unblockNow(context, moderation, id, name),
                  child: const Text('Unblock'),
                ),
              );
            },
          ),
      ],
    ),
  );
}
