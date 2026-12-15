// S1 Safety number (app.js openSafetyNumber), S4 Get verified (openGetVerified), and the conversation header's
// encryption badge (S2, S5). The numbers and every verdict come from the key manager through TrustService.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/trust/trust_service.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import 'trust_widgets.dart';

class SafetyNumberPage extends StatefulWidget {
  const SafetyNumberPage({super.key, required this.userId, required this.service, required this.onClose});
  final String userId;
  final TrustService service;
  final VoidCallback onClose;

  @override
  State<SafetyNumberPage> createState() => _SafetyNumberPageState();
}

class _SafetyNumberPageState extends State<SafetyNumberPage> {
  late Future<SafetyNumberView> _view = widget.service.safetyNumber(widget.userId);
  bool _busy = false;

  Future<void> _confirm(SafetyNumberView v) async {
    setState(() => _busy = true);
    try {
      final r = await widget.service.confirm(v);
      if (!mounted) return;
      toast(context, r.text, error: r.error);
      widget.onClose();
    } on KeysMovedError catch (e) {
      // Their keys changed while the numbers were read out: show the new numbers (and the key-changed warning).
      if (!mounted) return;
      toast(context, e.message, error: true);
      setState(() {
        _view = widget.service.safetyNumber(widget.userId);
      });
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
    return FutureBuilder<SafetyNumberView>(
      future: _view,
      builder: (context, snap) {
        if (snap.hasError) {
          return OverlayPage(
            title: 'Verify encryption',
            onClose: widget.onClose,
            body: ErrorView(
              message: snap.error is UserFacingError
                  ? '${snap.error}'
                  : 'Couldn’t load their keys. Try again in a moment.',
              onRetry: () => setState(() {
                _view = widget.service.safetyNumber(widget.userId);
              }),
            ),
          );
        }
        final v = snap.data;
        if (v == null) {
          return OverlayPage(
            title: 'Verify encryption',
            onClose: widget.onClose,
            body: const SizedBox(height: 160, child: Center(child: CircularProgressIndicator())),
          );
        }
        return OverlayPage(
          title: v.self ? 'Your safety number' : v.title,
          onClose: widget.onClose,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (v.changed) KeyBar(bad: true, text: TrustText.changedWarning(v.name)),
              if (v.vouch) KeyBar(bad: true, text: TrustText.vouchWarning(v.name)),
              if (v.madeTheLink) KeyBar(text: TrustText.madeTheLink(v.name)),
              if (v.meAwaiting && !v.self) KeyBar(text: TrustText.meAwaiting(v.name)),
              Text(
                v.self
                    ? 'This is the number your devices show for you. People compare it with you to check nobody is '
                          'in between.'
                    : TrustText.compare(v.name),
                style: s.body.copyWith(color: t.text2),
              ),
              const SizedBox(height: 14),
              SafetyDigits(groups: v.groups),
            ],
          ),
          actions: [
            GhostButton(label: v.self ? 'Close' : v.dismissLabel, onPressed: widget.onClose),
            if (!v.self)
              FilledButton(
                key: const Key('safety-confirm'),
                onPressed: _busy ? null : () => _confirm(v),
                child: Text(v.confirmLabel),
              ),
          ],
        );
      },
    );
  }
}

/// S4: who can vouch for this account, each opening S1 with them.
Future<void> showGetVerified(BuildContext context, TrustService service, {required TrustActions actions}) async {
  final Verifiers r;
  try {
    r = await service.verifiers();
  } catch (e) {
    if (context.mounted) toastError(context, e);
    return;
  }
  if (!context.mounted) return;
  await showCindrlyModal<void>(
    context,
    title: 'Ask a member to verify you',
    builder: (c) => GetVerifiedBody(
      verifiers: r,
      onCompare: (id) {
        Navigator.pop(c);
        unawaited(actions.openSafetyNumber(id));
      },
    ),
  );
}

class GetVerifiedBody extends StatelessWidget {
  const GetVerifiedBody({super.key, required this.verifiers, required this.onCompare});
  final Verifiers verifiers;
  final void Function(String userId) onCompare;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final muted = s.body.copyWith(color: t.text2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'You reset your password without your recovery key, so your encryption keys are new. Anyone who got into '
          'your email could have done that, so members’ apps don’t share a server’s or group’s keys with you until '
          'someone there who knew you before checks that it’s really you.',
          style: muted,
        ),
        const SizedBox(height: 10),
        Text(
          'Compare safety numbers with one of them in person or on a call. When they match, they press “Numbers match '
          '— verify and share keys” on their side, and you can read new messages in the servers and groups you share '
          'with them again. (What was said before your reset stays locked to your old keys.)',
          style: muted,
        ),
        const SizedBox(height: 14),
        if (!verifiers.waiting)
          Text('You’re verified everywhere already.', style: s.meta)
        else if (verifiers.people.isEmpty)
          Text(
            'Nobody who was in a server or group with you before your reset is in one where you’re waiting now. Ask an '
            'admin of this Cindrly server to verify you (Admin → Users).',
            style: s.meta,
          )
        else
          for (final p in verifiers.people)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  CindrlyAvatar(name: p.name, id: p.userId, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: s.rowLabelSmall.copyWith(color: t.text)),
                        if (p.places.isNotEmpty)
                          Text(
                            p.places.take(3).join(', ') + (p.places.length > 3 ? ' +${p.places.length - 3}' : ''),
                            style: s.meta,
                          ),
                      ],
                    ),
                  ),
                  GhostButton(label: 'Compare safety numbers', onPressed: () => onCompare(p.userId)),
                ],
              ),
            ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: GhostButton(label: 'Close', onPressed: () => Navigator.maybePop(context)),
        ),
      ],
    );
  }
}

/// The conversation header's encryption badge (HeaderSlot.encryption): "Key changed" (S2), "Not verified" (S5), or
/// the lock. A DM's badge opens S1; a server where this account is held offers S4.
class EncryptionBadge extends StatelessWidget {
  const EncryptionBadge({super.key, required this.conversation, required this.service, required this.actions});
  final ConversationRef conversation;
  final TrustService service;
  final TrustActions actions;

  Future<void> _tap(BuildContext context, ConversationTrust ct) async {
    switch (conversation) {
      case DmRef(:final dmId):
        final uid = await service.dmUser(dmId);
        if (uid != null) await actions.openSafetyNumber(uid);
      case ChannelRef() || GroupRef():
        if (ct.composerBlocked != null && context.mounted) {
          await showGetVerified(context, service, actions: actions);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return StreamBuilder<ConversationTrust>(
      stream: service.watchConversation(conversation),
      builder: (context, snap) {
        final ct = snap.data;
        final badge = ct?.badge;
        if (badge == null) return const SizedBox.shrink();
        final warn = badge != TrustText.encrypted;
        final label = switch (badge) {
          TrustText.notVerified => 'Not verified',
          _ => badge,
        };
        final tip = switch (badge) {
          TrustText.keyChanged => 'This person’s security key changed. Click to verify.',
          TrustText.notVerified => '${TrustText.resetTip}. Click to compare safety numbers.',
          _ => 'Compare safety numbers',
        };
        return Tooltip(
          message: tip,
          child: InkWell(
            key: const Key('encryption-badge'),
            borderRadius: BorderRadius.circular(Sizes.rSm),
            onTap: () => _tap(context, ct!),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(warn ? CindrlyIcons.shield : CindrlyIcons.lock, size: 16, color: warn ? t.danger : t.muted),
                  if (warn) ...[
                    const SizedBox(width: 4),
                    Text(label, style: CindrlyText(t).metaStrong.copyWith(color: t.danger)),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The message decoration for a binding that didn't check out (binding.js).
class BindingWarning extends StatelessWidget {
  const BindingWarning({super.key, required this.flag});
  final BindingFlag flag;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // app.js bindingFlag's label (the same for a mismatch and a message with no binding where one was due).
    const text = 'The server may have moved, repeated or rolled back this message';
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(CindrlyIcons.warning, size: 14, color: t.danger),
          const SizedBox(width: 4),
          Flexible(
            child: Text(text, style: CindrlyText(t).meta.copyWith(color: t.danger)),
          ),
        ],
      ),
    );
  }
}
