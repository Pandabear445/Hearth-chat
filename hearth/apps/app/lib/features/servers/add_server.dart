// "Add a server" (app.js openAddServer) and L6, "Create a server" (a blank one; templates and the icon are LATER:
// the icon needs a multipart upload the HTTP layer doesn't have yet).
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../home/lists_ui.dart';
import '../invites/join_dialog.dart';

Future<void> showAddServer(BuildContext context) => showCindrlyModal<void>(
  context,
  title: 'Add a server',
  builder: (c) {
    final t = c.tokens;
    final s = CindrlyText(t);
    Widget choice(Key key, IconData icon, String title, String text, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: t.s3.withValues(alpha: .6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Sizes.rMd),
          side: BorderSide(color: t.line),
        ),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(Sizes.rMd),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: t.accentInk),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: s.rowLabel.copyWith(color: t.text)),
                      Text(text, style: s.small),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        choice(const Key('add-create'), Icons.add, 'Create my own', 'Start a space for you and your friends.', () {
          Navigator.of(c).pop();
          showCreateServer(context);
        }),
        choice(
          const Key('add-join'),
          Icons.link,
          'Join with an invite',
          'Paste an invite link or code from a friend.',
          () {
            Navigator.of(c).pop();
            showJoinServer(context);
          },
        ),
      ],
    );
  },
);

Future<void> showCreateServer(BuildContext context) {
  final s = SessionScope.of(context);
  return showCindrlyModal<void>(
    context,
    title: 'Create a server',
    builder: (c) => CreateServerForm(defaultName: '${s.username}’s place', onDone: () => Navigator.of(c).pop()),
  );
}

class CreateServerForm extends StatefulWidget {
  const CreateServerForm({super.key, required this.defaultName, required this.onDone});
  final String defaultName;
  final VoidCallback onDone;

  @override
  State<CreateServerForm> createState() => _CreateServerFormState();
}

class _CreateServerFormState extends State<CreateServerForm> {
  late final _name = TextEditingController(text: widget.defaultName);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await listsOf(context).createServer(_name.text);
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabeledField(
        label: 'Server name',
        controller: _name,
        fieldKey: const Key('create-name'),
        maxLength: 64,
        autofocus: true,
        error: _error,
        onSubmitted: (_) => _create(),
      ),
      const SizedBox(height: 16),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(onPressed: widget.onDone, child: const Text('Cancel')),
          const SizedBox(width: 8),
          PrimaryButton(
            key: const Key('create-submit'),
            label: 'Create',
            busy: _busy,
            block: false,
            onPressed: _create,
          ),
        ],
      ),
    ],
  );
}
