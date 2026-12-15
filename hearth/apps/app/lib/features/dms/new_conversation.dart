// L4's "New message" (pick a friend or someone who shares a server, filtered by what's typed; POST /dms) and "New
// group" (pick friends, optional name; POST /groups). The server only allows DMs with friends and people who share a
// server, so the list is everyone that can be written to.
import 'package:material_ui/material_ui.dart';

import '../../app/errors.dart';
import '../../core/lists/model.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../home/lists_ui.dart';

Future<void> showNewMessage(BuildContext context) => showCindrlyModal<void>(
  context,
  title: 'New message',
  builder: (c) => PeoplePicker(
    multi: false,
    onDone: () => Navigator.of(c).pop(),
    onPick: (ids, _) => listsOf(context).openDm(ids.single),
  ),
);

Future<void> showNewGroup(BuildContext context) => showCindrlyModal<void>(
  context,
  title: 'New group',
  builder: (c) => PeoplePicker(
    multi: true,
    onDone: () => Navigator.of(c).pop(),
    onPick: (ids, name) => listsOf(context).createGroup(ids, name: name),
  ),
);

class PeoplePicker extends StatefulWidget {
  const PeoplePicker({super.key, required this.multi, required this.onPick, required this.onDone});
  final bool multi;
  final Future<void> Function(List<String> ids, String name) onPick;
  final VoidCallback onDone;

  @override
  State<PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<PeoplePicker> {
  final _q = TextEditingController();
  final _name = TextEditingController();
  final _picked = <String>[];
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _go(List<String> ids) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onPick(ids, _name.text);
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
    final q = _q.text.trim().toLowerCase();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.multi) ...[
          LabeledField(
            label: 'Group name (optional)',
            controller: _name,
            fieldKey: const Key('group-name'),
            maxLength: 64,
          ),
          const SizedBox(height: 8),
        ],
        LabeledField(
          label: widget.multi ? 'Add people' : 'To',
          controller: _q,
          fieldKey: const Key('people-filter'),
          hint: 'Type a username',
          autofocus: true,
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 260,
          child: QueryBuilder<List<Person>>(
            query: (l) => l.queries.reachable(),
            builder: (context, people) {
              final shown = (people ?? const <Person>[])
                  .where(
                    (p) => q.isEmpty || p.username.toLowerCase().contains(q) || p.shownName.toLowerCase().contains(q),
                  )
                  .toList();
              if (people != null && shown.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      q.isNotEmpty ? 'No one matches.' : 'Add some friends first (Friends → Add friend). You can also include anyone who shares a server with you.',
                      textAlign: TextAlign.center,
                      style: s.small,
                    ),
                  ),
                );
              }
              return ListView(
                key: const Key('people-list'),
                children: [
                  for (final p in shown)
                    ListRow(
                      key: Key('pick-${p.username}'),
                      label: p.shownName,
                      subtitle: p.username,
                      selected: _picked.contains(p.id),
                      leading: PersonAvatar(person: p),
                      trailing: [
                        if (widget.multi)
                          Icon(
                            _picked.contains(p.id) ? Icons.check_box : Icons.check_box_outline_blank,
                            color: _picked.contains(p.id) ? t.accentInk : t.muted,
                            size: 20,
                          ),
                      ],
                      onTap: _busy
                          ? null
                          : () {
                              if (!widget.multi) {
                                _go([p.id]);
                                return;
                              }
                              setState(() => _picked.contains(p.id) ? _picked.remove(p.id) : _picked.add(p.id));
                            },
                    ),
                ],
              );
            },
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            key: const Key('picker-error'),
            style: s.small.copyWith(color: t.danger),
          ),
        ],
        if (widget.multi) ...[
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: widget.onDone, child: const Text('Cancel')),
              const SizedBox(width: 8),
              PrimaryButton(
                key: const Key('group-create'),
                label: 'Create group',
                block: false,
                busy: _busy,
                onPressed: _picked.isEmpty ? null : () => _go(List.of(_picked)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
