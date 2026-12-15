// S10 "Your keys" (Settings → Privacy & safety) and A15, the one-time welcome card after the first sign-in on this
// install. What they show is the key manager's summary (TrustService.summary).
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/keys/key_engine.dart';
import '../../core/store/database.dart';
import '../../core/trust/trust_service.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../settings/settings_view.dart';

class OwnKeysGroup extends StatelessWidget {
  const OwnKeysGroup({super.key, required this.service, required this.actions, this.onGetVerified});
  final TrustService service;
  final TrustActions actions;
  final VoidCallback? onGetVerified;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        TrustSummary? sum;
        try {
          sum = service.summary();
        } catch (_) {}
        final t = context.tokens;
        final proven = sum?.ownProven ?? false;
        final changed = sum?.changed.length ?? 0;
        return SettingsGroup(
          title: 'Your keys',
          hint:
              'Your safety number is worked out from the keys this device proved are yours, never from what the '
              'server says about you.',
          children: [
            SettingsRow(
              label: 'This device',
              detail: proven
                  ? 'Your keys are checked on this device.'
                  : 'Your own keys haven’t been checked on this device yet.',
              trailing: Icon(
                proven ? CindrlyIcons.check : CindrlyIcons.warning,
                color: proven ? t.ok : t.danger,
                size: 20,
              ),
            ),
            SettingsRow(
              label: 'Your safety number',
              detail: proven ? 'Show it to compare with someone' : null,
              enabled: proven,
              trailing: const Icon(CindrlyIcons.chevronRight, size: 20),
              onTap: proven ? () => actions.openSafetyNumber(service.myId) : null,
            ),
            SettingsRow(
              label: 'People whose keys this device knows',
              detail: sum == null
                  ? null
                  : '${sum.pinned} ${sum.pinned == 1 ? 'person' : 'people'}, ${sum.verified} verified by comparing '
                        'safety numbers',
            ),
            SettingsRow(
              label: 'Key warnings',
              detail: changed == 0
                  ? 'Nobody’s keys changed.'
                  : '$changed ${changed == 1 ? 'person’s keys changed' : 'people’s keys changed'}: verify them from their '
                        'profile.',
              trailing: changed == 0 ? null : Icon(CindrlyIcons.shield, color: t.danger, size: 20),
            ),
            if (service.meAwaiting && onGetVerified != null)
              SettingsRow(
                label: 'Get verified',
                detail: 'You reset your password without your recovery key.',
                trailing: const Icon(CindrlyIcons.chevronRight, size: 20),
                onTap: onGetVerified,
              ),
          ],
        );
      },
    );
  }
}

/// A15: shown once per account on this install, until "Got it".
class WelcomeGate {
  WelcomeGate(this.db);
  final CindrlyDatabase db;
  static const meta = 'trust.welcomed';
  final active = ValueNotifier<bool>(false);

  Future<void> load() async => active.value = (await db.getMeta(meta)) == null;

  Future<void> done() async {
    active.value = false;
    await db.setMeta(meta, '1');
  }
}

/// A15's reset notice: the pins this device stored could not be read back (an update, a damaged file), so it
/// started again from none. Shown until "Got it", across restarts, whichever account opens next.
class TrustResetGate {
  TrustResetGate(this.db);
  final CindrlyDatabase db;
  static const meta = 'trust.resetPending';
  final active = ValueNotifier<bool>(false);

  /// [refused]: this opening dropped the stored pins (KeysTrustPolicy.storedStateRefused).
  Future<void> load({required bool refused}) async {
    if (refused) {
      active.value = true;
      await db.setMeta(meta, '1');
      return;
    }
    active.value = (await db.getMeta(meta)) == '1';
  }

  Future<void> done() async {
    active.value = false;
    await db.setMeta(meta, '0');
  }
}

class WelcomeCard extends StatelessWidget {
  const WelcomeCard({super.key, required this.onDone, required this.onOwnNumber, this.reset = false});
  final VoidCallback onDone;
  final VoidCallback onOwnNumber;

  /// The reset notice instead of the first-time welcome.
  final bool reset;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return Material(
      color: t.scrim,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: t.s2,
                borderRadius: BorderRadius.circular(Sizes.rXl),
                border: Border.all(color: t.line),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(CindrlyIcons.lock, size: 32, color: t.accent),
                    const SizedBox(height: 10),
                    Semantics(
                      header: true,
                      child: Text(
                        reset ? 'Your verified contacts were reset' : 'Your messages are end-to-end encrypted',
                        style: s.dialogTitle,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      reset
                          ? 'This device couldn’t read back the keys it had saved for the people you talk to, so it '
                                'started again with none. Everyone you had verified shows as not verified, and a key '
                                'that changed meanwhile would not be flagged.'
                          : 'Messages and files are encrypted on your devices with keys the server never sees. This '
                                'app remembers the keys of each person the first time it sees them, and tells you if '
                                'they change.',
                      style: s.body.copyWith(color: t.text2),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      reset
                          ? 'Compare safety numbers again with the people who matter most: their profile → Verify '
                                'encryption.'
                          : 'It starts with nobody’s keys on this install, so it trusts what it sees first. To be sure '
                                'nobody is in between, compare safety numbers with the people you talk to: their '
                                'profile → Verify encryption.',
                      style: s.body.copyWith(color: t.text2),
                    ),
                    const SizedBox(height: 18),
                    PrimaryButton(key: const Key('welcome-done'), label: 'Got it', onPressed: onDone),
                    const SizedBox(height: 6),
                    TextButton(
                      key: const Key('welcome-own-number'),
                      onPressed: onOwnNumber,
                      child: const Text('Show my safety number'),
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
