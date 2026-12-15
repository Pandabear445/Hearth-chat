// L5, joining by invite (M4 spec §2.2; app.js openJoinModal): paste a link or code, the server's name, icon and
// member count from GET /invites/:code, then "Join <name>". Invalid, expired and banned are the server's own words.
// Also the page for an InviteLocation overlay (a link to this server's /invite/<code> opened inside the app).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../core/lists/invites.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../home/lists_ui.dart';
import '../servers/rail.dart' show ServerInitials;

/// Opens the join dialog, filled with [code] when given.
Future<void> showJoinServer(BuildContext context, {String code = ''}) => showCindrlyModal<void>(
  context,
  title: 'Join a server',
  builder: (c) => JoinServerForm(initialCode: code, onDone: () => Navigator.of(c).pop()),
);

class JoinServerForm extends StatefulWidget {
  const JoinServerForm({super.key, this.initialCode = '', required this.onDone});
  final String initialCode;
  final VoidCallback onDone;

  @override
  State<JoinServerForm> createState() => _JoinServerFormState();
}

class _JoinServerFormState extends State<JoinServerForm> {
  final _field = TextEditingController();
  Timer? _debounce;
  Map<String, dynamic>? _preview;
  String? _error;
  bool _busy = false;
  int _seq = 0;

  String _last = '';

  @override
  void initState() {
    super.initState();
    _field.addListener(() {
      if (_field.text == _last) return;
      _last = _field.text;
      _changed(_last);
    });
  }

  bool _filled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filled || widget.initialCode.isEmpty) return;
    _filled = true;
    _field.text = _last = inviteLink(SessionScope.of(context).origin, widget.initialCode);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_look());
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _look);
  }

  Future<void> _look() async {
    final code = parseInvite(_field.text);
    final seq = ++_seq;
    if (code.isEmpty) {
      setState(() {
        _preview = null;
        _error = null;
      });
      return;
    }
    try {
      final p = await listsOf(context).invitePreview(code);
      if (!mounted || seq != _seq) return;
      setState(() {
        _preview = p;
        _error = null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _preview = null;
        _error = describe(e);
      });
    }
  }

  Future<void> _join() async {
    final code = parseInvite(_field.text);
    if (code.isEmpty) {
      setState(() => _error = 'Paste an invite link or code.');
      return;
    }
    setState(() => _busy = true);
    try {
      await listsOf(context).join(code);
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final session = SessionScope.of(context);
    final p = _preview;
    final name = p?['name'] is String ? p!['name'] as String : null;
    final count = p?['memberCount'] is num ? (p!['memberCount'] as num).toInt() : 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledField(
          label: 'Invite link or code',
          controller: _field,
          fieldKey: const Key('join-code'),
          autofocus: widget.initialCode.isEmpty,
          onSubmitted: (_) => _join(),
          hint: '${session.origin.origin}/invite/abcd2345',
        ),
        if (name != null) ...[
          const SizedBox(height: 12),
          Container(
            key: const Key('join-preview'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: t.s3.withValues(alpha: .6),
              borderRadius: BorderRadius.circular(Sizes.rMd),
              border: Border.all(color: t.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: t.s2, borderRadius: BorderRadius.circular(Sizes.rLg)),
                  child: ServerInitials(name: name, size: 44),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: s.rowLabel.copyWith(color: t.text)),
                      Text(
                        '$count member${count == 1 ? '' : 's'}${p?['alreadyMember'] == true ? ' · you’re already in it' : ''}',
                        style: s.meta,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            key: const Key('join-error'),
            style: s.small.copyWith(color: t.danger),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: widget.onDone, child: const Text('Cancel')),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('join-submit'),
              onPressed: _busy ? null : _join,
              child: Text(name == null ? 'Join server' : 'Join $name'),
            ),
          ],
        ),
      ],
    );
  }
}

/// The InviteLocation overlay's page.
class InvitePage extends StatelessWidget {
  const InvitePage({super.key, required this.location});
  final InviteLocation location;

  @override
  Widget build(BuildContext context) {
    final nav = SessionScope.of(context).nav;
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(header: true, child: Text('Join a server', style: CindrlyText(t).dialogTitle)),
              ),
              IconBtn(icon: CindrlyIcons.close, label: 'Close', onPressed: () => nav.closeOverlay(location)),
            ],
          ),
          const SizedBox(height: 12),
          JoinServerForm(initialCode: location.code, onDone: () => nav.closeOverlay(location)),
        ],
      ),
    );
  }
}
