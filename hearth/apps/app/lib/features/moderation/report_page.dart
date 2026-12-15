// S6 Report (app.js openReport) and S7 Block (toggleBlock). The dialog shows exactly what is sent: the reported
// message and, if ticked, up to 4 earlier ones, as this device decrypted them.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/moderation/moderation_service.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../safety/trust_widgets.dart';

/// S7's question; blocks when confirmed. True when blocked.
Future<bool> confirmBlock(BuildContext context, ModerationService m, String userId, String name) async {
  final ok = await confirm(
    context,
    title: 'Block $name?',
    message:
        'They won’t be able to message you or send friend requests, and their messages in servers are hidden behind a '
        'click. They aren’t told.',
    confirmLabel: 'Block',
    danger: true,
  );
  if (!ok || !context.mounted) return false;
  try {
    await m.block(userId);
    if (context.mounted) toast(context, '$name is blocked.');
    return true;
  } catch (e) {
    if (context.mounted) toastError(context, e);
    return false;
  }
}

Future<void> unblockNow(BuildContext context, ModerationService m, String userId, String name) async {
  try {
    await m.unblock(userId);
    if (context.mounted) toast(context, '$name is unblocked.');
  } catch (e) {
    if (context.mounted) toastError(context, e);
  }
}

class ReportPage extends StatefulWidget {
  const ReportPage({
    super.key,
    required this.location,
    required this.service,
    required this.instance,
    required this.onClose,
    this.nameOf,
  });
  final ReportLocation location;
  final ModerationService service;
  final String instance;
  final VoidCallback onClose;

  /// Names for the evidence rows (the reporter's own messages among them).
  final Future<String> Function(String userId)? nameOf;

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  ReportSubject? _subject;
  String _category = '';
  bool _shareWanted = true;
  bool _context = true;
  List<Evidence> _evidence = const [];
  final _names = <String, String>{};
  final _details = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = await widget.service.subject(widget.location, instance: widget.instance);
    if (!mounted) return;
    setState(() => _subject = s);
    await _loadEvidence();
  }

  Future<void> _loadEvidence() async {
    final id = widget.location.messageId;
    if (id == null) return;
    final ev = await widget.service.evidence(id, context: _context);
    for (final e in ev) {
      if (!_names.containsKey(e.authorId)) _names[e.authorId] = await widget.nameOf?.call(e.authorId) ?? 'Someone';
    }
    if (mounted) setState(() => _evidence = ev);
  }

  Future<void> _send() async {
    final s = _subject;
    if (s == null) return;
    if (_category.isEmpty) {
      setState(() => _error = 'Pick what’s wrong.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.sendReport(
        subject: s,
        category: _category,
        details: _details.text,
        evidence: _evidence,
        toServer: _shareWanted,
      );
      if (!mounted) return;
      toast(context, 'Thanks — the admins have your report.');
      final offer = !widget.service.blockedNow(s.userId);
      // The page goes away; the block question is asked over what stays (the navigator's own context).
      final host = Navigator.of(context).context;
      setState(() => _busy = false);
      widget.onClose();
      // Offers to block them too, as the web does.
      if (offer && host.mounted) await confirmBlock(host, widget.service, s.userId, s.name);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final sub = _subject;
    if (sub == null) {
      return OverlayPage(
        title: 'Report',
        onClose: widget.onClose,
        body: const SizedBox(height: 160, child: Center(child: CircularProgressIndicator())),
      );
    }
    final message = sub.messageId != null;
    final staffOnly = _category == 'child_safety';
    final shareHint = staffOnly
        ? 'Child-safety reports go to the admins of ${sub.instance} only.'
        : message
        ? 'They won’t see who sent it. They get what’s wrong, your details and ${sub.name}’s messages below; the other '
              'messages (yours too) go to the admins only.'
        : 'They won’t see who sent it. They get what’s wrong and your details.';
    return OverlayPage(
      title: message ? 'Report message' : 'Report ${sub.name}',
      onClose: widget.onClose,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Reports go to the admins of ${sub.instance}. The person you report isn’t told who reported them.',
            style: s.body.copyWith(color: t.text2),
          ),
          const SizedBox(height: 14),
          Text('What’s wrong?', style: s.label),
          const SizedBox(height: 6),
          RadioGroup<String>(
            groupValue: _category.isEmpty ? null : _category,
            onChanged: (v) => setState(() {
              _category = v ?? '';
              _error = null;
            }),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in reportCategories.entries)
                  _CategoryCard(
                    value: e.key,
                    label: e.value,
                    selected: _category == e.key,
                    onTap: () => setState(() {
                      _category = e.key;
                      _error = null;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          LabeledField(
            label: 'Details',
            controller: _details,
            hint: 'Anything that helps the admins understand (optional)',
            maxLength: 2000,
          ),
          if (sub.shareServerId != null) ...[
            const SizedBox(height: 6),
            CheckboxListTile(
              key: const Key('report-to-server'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: !staffOnly && _shareWanted,
              onChanged: staffOnly ? null : (v) => setState(() => _shareWanted = v ?? false),
              title: Text('Also show it to the moderators of ${sub.shareServerName}', style: s.body),
              subtitle: Text(shareHint, style: s.meta),
            ),
          ],
          if (message) ...[
            const SizedBox(height: 10),
            Text('These messages will be shared with the admins', style: s.label),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _context,
              onChanged: (v) {
                setState(() => _context = v ?? false);
                unawaited(_loadEvidence());
              },
              title: Text('Include up to 4 earlier messages for context', style: s.body),
            ),
            for (final e in _evidence) _EvidenceRow(e: e, name: _names[e.authorId] ?? 'Someone'),
            const SizedBox(height: 6),
            Text('Messages are end-to-end encrypted, so admins can only see what you share here.', style: s.meta),
          ],
          const SizedBox(height: 10),
          Text('In danger right now? Contact your local emergency services.', style: s.meta),
          if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: s.small.copyWith(color: t.danger))],
        ],
      ),
      actions: [
        GhostButton(label: 'Cancel', onPressed: widget.onClose),
        DangerButton(key: const Key('report-send'), label: 'Send report', busy: _busy, onPressed: _send),
      ],
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.value, required this.label, required this.selected, required this.onTap});
  final String value;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Sizes.rMd),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Sizes.rMd),
          border: Border.all(color: selected ? t.accent : t.line),
        ),
        padding: const EdgeInsets.only(right: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Radio<String>(value: value),
            Text(label, style: CindrlyText(t).small.copyWith(color: t.text)),
          ],
        ),
      ),
    );
  }
}

class _EvidenceRow extends StatelessWidget {
  const _EvidenceRow({required this.e, required this.name});
  final Evidence e;
  final String name;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: e.reported ? t.s1 : null,
        borderRadius: BorderRadius.circular(Sizes.rSm),
        border: Border.all(color: e.reported ? t.danger : t.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CindrlyAvatar(name: name, id: e.authorId, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: s.metaStrong.copyWith(color: t.text)),
                Text(e.text.isEmpty && e.files.isNotEmpty ? '[${e.files.join(', ')}]' : e.text, style: s.small),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
