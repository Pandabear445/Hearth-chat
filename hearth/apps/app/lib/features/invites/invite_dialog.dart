// "Invite people" (L3's server menu; app.js openInvite): a link that expires after 7 days unless another time is
// picked, with a use limit, and Copy. Nothing is sent by the app itself.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../core/lists/invites.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/dialogs.dart';
import '../../ui/widgets/toaster.dart';
import '../home/lists_ui.dart';

Future<void> showInvite(BuildContext context, {required String serverId, required String serverName}) =>
    showCindrlyModal<void>(
      context,
      title: 'Invite people to $serverName',
      builder: (c) => InviteForm(serverId: serverId, onDone: () => Navigator.of(c).pop()),
    );

const inviteExpiries = [(1, '1 hour'), (24, '1 day'), (168, '7 days'), (720, '30 days'), (0, 'Never')];
const inviteUses = [(0, 'No limit'), (1, '1 use'), (5, '5 uses'), (10, '10 uses'), (25, '25 uses')];

class InviteForm extends StatefulWidget {
  const InviteForm({super.key, required this.serverId, required this.onDone});
  final String serverId;
  final VoidCallback onDone;

  @override
  State<InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends State<InviteForm> {
  int _hours = 168;
  int _uses = 0;
  String? _link;
  String? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _make();
  }

  Future<void> _make() async {
    final s = SessionScope.of(context);
    final lists = listsOf(context);
    setState(() {
      _link = null;
      _error = null;
    });
    try {
      final code = await lists.createInvite(widget.serverId, hours: _hours, maxUses: _uses);
      if (mounted) setState(() => _link = inviteLink(s.origin, code));
    } catch (e) {
      if (mounted) setState(() => _error = describe(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    Widget pick(String label, int value, List<(int, String)> options, ValueChanged<int> set) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: s.label),
          const SizedBox(height: 6),
          DropdownButtonFormField<int>(
            initialValue: value,
            isExpanded: true,
            items: [for (final (v, l) in options) DropdownMenuItem(value: v, child: Text(l))],
            onChanged: (v) {
              if (v == null) return;
              set(v);
              _make();
            },
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Send this link to people you want here. They’ll need an account on this server.', style: s.small),
        const SizedBox(height: 12),
        Container(
          key: const Key('invite-link'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: t.field,
            borderRadius: BorderRadius.circular(Sizes.rMd),
            border: Border.all(color: t.line2),
          ),
          child: Semantics(
            label: 'Invite link',
            child: SelectableText(
              _error ?? _link ?? 'Creating…',
              style: (_error != null ? s.small.copyWith(color: t.danger) : s.code),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            pick('Expire after', _hours, inviteExpiries, (v) => _hours = v),
            const SizedBox(width: 12),
            pick('Max uses', _uses, inviteUses, (v) => _uses = v),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: widget.onDone, child: const Text('Done')),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('invite-copy'),
              onPressed: _link == null
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: _link!));
                      if (context.mounted) {
                        Toaster.maybeOf(context)?.show('Invite link copied.', kind: ToastKind.success);
                      }
                    },
              child: const Text('Copy link'),
            ),
          ],
        ),
      ],
    );
  }
}
