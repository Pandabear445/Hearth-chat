// A12 (M4 spec §2.1): this device was signed out by the server (another device, a password change, a ban...). The
// local data is already wiped (Account.onSignedOut); this says why in the web client's words and offers to sign in
// again on the same server.
import 'package:material_ui/material_ui.dart';

import '../../app/errors.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';

class SignedOutPage extends StatelessWidget {
  const SignedOutPage({
    super.key,
    required this.reason,
    required this.account,
    required this.onSignInAgain,
    this.onDismiss,
  });

  /// Account.onSignedOut's reason (expired, password_changed, revoked, ...).
  final String reason;

  /// "name on host", for whom this is about.
  final String account;
  final VoidCallback onSignInAgain;

  /// Another account is still signed in: go back to it instead.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final sentence = signedOutSentence(reason) ?? 'You were signed out. Sign in again.';
    return Material(
      color: t.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(CindrlyIcons.logout, size: 44, color: t.muted),
                  const SizedBox(height: 14),
                  Semantics(
                    header: true,
                    child: Text('You were signed out', style: s.dialogTitle, textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    sentence,
                    key: const Key('signed-out-reason'),
                    style: s.body.copyWith(color: t.text2),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  Text(account, style: s.meta, textAlign: TextAlign.center),
                  const SizedBox(height: 10),
                  Text(
                    'Messages and keys from this account were removed from this device.',
                    style: s.meta,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  PrimaryButton(key: const Key('sign-in-again'), label: 'Sign in again', onPressed: onSignInAgain),
                  if (onDismiss != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      key: const Key('signed-out-dismiss'),
                      onPressed: onDismiss,
                      child: const Text('Back to my other account'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
