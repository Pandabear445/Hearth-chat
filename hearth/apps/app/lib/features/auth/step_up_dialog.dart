// A8 "Confirm it’s you" (M4 spec §2.1, settings.js askPassword / withCode / codeField): the password typed now, plus a
// two-factor code when it is on, checked by the server and by opening this account's key (Account.stepUpProof).
// The proof goes back to the caller for its one sensitive request; nothing is kept.
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/ports.dart';
import '../../app/errors.dart';
import '../../core/account/account.dart';
import '../../core/api/api_error.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';

/// Checks a password (+ code) and returns the proof; throws AccountError('bad_password') or ApiError.
typedef StepUpCheck = Future<({String authKey, String? ticket})> Function(String password, String? code);

class AccountStepUp implements StepUp {
  AccountStepUp({required this.check, required this.twoFactorOn});

  /// The real one: `Account.stepUpProof`, and the `me.totp` flag /bootstrap stored.
  factory AccountStepUp.forAccount(Account account, Future<bool> Function() twoFactorOn) => AccountStepUp(
    check: (pw, code) => account.stepUpProof(pw, code: code),
    twoFactorOn: twoFactorOn,
  );

  final StepUpCheck check;
  final Future<bool> Function() twoFactorOn;

  @override
  Future<StepUpProof?> ask(BuildContext context, {required String reason}) async {
    final withCode = await twoFactorOn();
    if (!context.mounted) return null;
    return showCindrlyModal<StepUpProof>(
      context,
      title: 'Confirm it’s you',
      builder: (_) => StepUpForm(reason: reason, withCode: withCode, check: check),
    );
  }
}

class StepUpForm extends StatefulWidget {
  const StepUpForm({super.key, required this.reason, required this.withCode, required this.check});
  final String reason;
  final bool withCode;
  final StepUpCheck check;

  @override
  State<StepUpForm> createState() => _StepUpFormState();
}

class _StepUpFormState extends State<StepUpForm> {
  final password = TextEditingController();
  final code = TextEditingController();
  String? _pwError, _codeError, _error;
  bool _busy = false;

  @override
  void dispose() {
    password.clear();
    code.clear();
    password.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _pwError = _codeError = _error = null;
    });
    final pw = password.text;
    if (pw.isEmpty) return setState(() => _pwError = 'Enter your password.');
    final c = code.text.replaceAll(RegExp(r'\s'), '');
    if (widget.withCode && c.isEmpty) return setState(() => _codeError = 'Enter the code from your app.');
    setState(() => _busy = true);
    try {
      final r = await widget.check(pw, widget.withCode ? c : null);
      if (!mounted) return;
      // The ticket stands in for the code just used; a code is never sent twice.
      final totp = r.ticket == null && widget.withCode && RegExp(r'^\d{6}$').hasMatch(c) ? c : null;
      Navigator.of(context).pop(StepUpProof(authKey: r.authKey, totp: totp, ticket: r.ticket));
    } on AccountError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (e.code == 'bad_password') {
          _pwError = 'That password isn’t right.';
        } else {
          _error = describe(e);
        }
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (e.kind == ApiErrorKind.password) {
          _pwError = 'That password isn’t right.';
        } else if (e.kind == ApiErrorKind.twoFactor || e.codeUsed) {
          code.clear();
          _codeError = e.codeUsed ? 'That code has been used. Enter a new one to try again.' : e.message;
        } else {
          _error = describe(e);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = describe(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.reason, style: s.body.copyWith(color: t.text2)),
        const SizedBox(height: 14),
        PasswordField(
          fieldKey: const Key('stepup-password'),
          label: 'Your password',
          controller: password,
          error: _pwError,
          autofocus: true,
          textInputAction: widget.withCode ? TextInputAction.next : TextInputAction.done,
          onSubmitted: widget.withCode ? null : (_) => _submit(),
        ),
        if (widget.withCode) ...[
          const SizedBox(height: 14),
          LabeledField(
            fieldKey: const Key('stepup-code'),
            label: 'Code from your app (or a backup code)',
            hint: '123456 or a backup code',
            controller: code,
            error: _codeError,
            autofillHints: const [AutofillHints.oneTimeCode],
            maxLength: 24,
            mono: true,
            onSubmitted: (_) => _submit(),
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: s.body.copyWith(color: t.danger))],
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
            const SizedBox(width: 8),
            PrimaryButton(
              key: const Key('stepup-confirm'),
              label: 'Confirm',
              busy: _busy,
              block: false,
              onPressed: _submit,
            ),
          ],
        ),
      ],
    );
  }
}
