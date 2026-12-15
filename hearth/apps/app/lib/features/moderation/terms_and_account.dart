// A11 the terms gate and S9 (Settings → About → Terms of Service, app.js askToAcceptTerms), and A13 Delete account
// (settings.js deleteAccount): the step-up first, then the typed username, then DELETE /me.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/moderation/moderation_service.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../safety/trust_widgets.dart';
import '../settings/settings_view.dart';

/// Whether A11 shows: the server's terms version is newer than the one this account accepted.
class TermsGate extends ChangeNotifier implements ValueListenable<bool> {
  TermsGate(this.config, this.accepted) {
    config.addListener(notifyListeners);
    accepted.addListener(notifyListeners);
  }
  final ValueListenable<ServerConfig> config;
  final ValueListenable<int> accepted;

  @override
  bool get value => config.value.termsVersion > accepted.value;

  @override
  void dispose() {
    config.removeListener(notifyListeners);
    accepted.removeListener(notifyListeners);
    super.dispose();
  }
}

/// The terms text, read only (S9) or to accept (A11).
class TermsView extends StatefulWidget {
  const TermsView({super.key, required this.service, this.onAgree, this.onLogOut, this.onClose});
  final ModerationService service;

  /// A11: "I agree" and "Log out"; without them it is S9 (Close only).
  final Future<void> Function(int version)? onAgree;
  final Future<void> Function()? onLogOut;
  final VoidCallback? onClose;

  @override
  State<TermsView> createState() => _TermsViewState();
}

class _TermsViewState extends State<TermsView> {
  late Future<({String text, int version})> _terms = widget.service.terms();
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) toastError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final gate = widget.onAgree != null;
    return FutureBuilder(
      future: _terms,
      builder: (context, snap) {
        final r = snap.data;
        final Widget body;
        if (snap.hasError) {
          body = ErrorView(message: '${snap.error}', onRetry: () => setState(() => _terms = widget.service.terms()));
        } else if (r == null) {
          body = const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
        } else {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (gate)
                Text(
                  'Please read and accept this server’s terms to keep using it.',
                  style: s.body.copyWith(color: t.text2),
                ),
              if (!gate && widget.service.tosAccepted.value > 0)
                Text('You accepted version ${widget.service.tosAccepted.value}.', style: s.meta),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: t.s1,
                  borderRadius: BorderRadius.circular(Sizes.rLg),
                  border: Border.all(color: t.line),
                ),
                child: SelectableText(r.text.isEmpty ? 'This server has no terms yet.' : r.text, style: s.small),
              ),
            ],
          );
        }
        return OverlayPage(
          title: 'Terms of Service',
          onClose: widget.onClose,
          body: body,
          actions: gate
              ? [
                  GhostButton(label: 'Log out', onPressed: _busy ? null : () => _run(widget.onLogOut!)),
                  FilledButton(
                    key: const Key('terms-agree'),
                    onPressed: _busy || r == null ? null : () => _run(() => widget.onAgree!(r.version)),
                    child: const Text('I agree'),
                  ),
                ]
              : [GhostButton(label: 'Close', onPressed: widget.onClose)],
        );
      },
    );
  }
}

/// A11 as a full-screen gate (it can't be dismissed: Close does nothing).
class TermsGatePage extends StatelessWidget {
  const TermsGatePage({super.key, required this.service, required this.onLogOut});
  final ModerationService service;
  final Future<void> Function() onLogOut;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.scrim,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              decoration: BoxDecoration(
                color: t.s2,
                borderRadius: BorderRadius.circular(Sizes.rXl),
                border: Border.all(color: t.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: TermsView(service: service, onAgree: (v) => service.acceptTerms(v), onLogOut: onLogOut),
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings → About → Terms of Service (S9).
class TermsAboutRow extends StatelessWidget {
  const TermsAboutRow({super.key, required this.service});
  final ModerationService service;

  @override
  Widget build(BuildContext context) => SettingsGroup(
    title: 'Terms',
    children: [
      SettingsRow(
        label: 'Terms of Service',
        detail: service.tosAccepted.value > 0 ? 'Accepted version ${service.tosAccepted.value}' : null,
        onTap: () => showCindrlyModal<void>(
          context,
          title: 'Terms of Service',
          builder: (c) => SizedBox(
            height: 420,
            child: TermsView(service: service, onClose: () => Navigator.pop(c)),
          ),
        ),
      ),
    ],
  );
}

// ------------------------------------------------------------------------------------------------ A13

class DeleteAccountGroup extends StatelessWidget {
  const DeleteAccountGroup({super.key, required this.service, required this.stepUp, required this.username});
  final ModerationService service;
  final StepUp stepUp;
  final String username;

  @override
  Widget build(BuildContext context) => SettingsGroup(
    title: 'Delete account',
    hint:
        'Erases your private keys, email, profile, pictures and friends, takes you out of every server, and signs out '
        'every device. Messages you sent stay where they are (still encrypted, readable by the people who could read '
        'them before) and show “Deleted user”. This can’t be undone.',
    children: [
      SettingsRow(
        label: 'Delete my account',
        trailing: Icon(Icons.delete_outline, color: context.tokens.danger, size: 20),
        onTap: () => unawaited(deleteAccountFlow(context, service, stepUp, username)),
      ),
    ],
  );
}

Future<void> deleteAccountFlow(BuildContext context, ModerationService m, StepUp stepUp, String username) async {
  final proof = await stepUp.ask(
    context,
    reason:
        'This can’t be undone. You won’t be able to read your old messages again; the people you sent them to '
        'still can.',
  );
  if (proof == null || !context.mounted) return;
  await showCindrlyModal<void>(
    context,
    title: 'Type your username to confirm',
    builder: (c) => _ConfirmDelete(
      username: username,
      onDelete: (typed) => m.deleteAccount(proof, confirm: typed),
    ),
  );
}

class _ConfirmDelete extends StatefulWidget {
  const _ConfirmDelete({required this.username, required this.onDelete});
  final String username;
  final Future<void> Function(String typed) onDelete;

  @override
  State<_ConfirmDelete> createState() => _ConfirmDeleteState();
}

class _ConfirmDeleteState extends State<_ConfirmDelete> {
  final _name = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final typed = _name.text.trim();
    if (typed != widget.username) {
      setState(() => _error = 'That isn’t your username.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDelete(typed);
      if (mounted) Navigator.maybePop(context);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyBar(bad: true, text: 'Deleting ${widget.username} for good.'),
        LabeledField(
          label: 'Username',
          controller: _name,
          hint: widget.username,
          error: _error,
          fieldKey: const Key('delete-confirm-name'),
          onSubmitted: (_) => _go(),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            GhostButton(label: 'Cancel', onPressed: () => Navigator.maybePop(context)),
            const SizedBox(width: 8),
            DangerButton(key: const Key('delete-forever'), label: 'Delete forever', busy: _busy, onPressed: _go),
          ],
        ),
      ],
    );
  }
}
