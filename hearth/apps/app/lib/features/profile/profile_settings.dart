// L10, Settings → My profile (M4 spec §2.2): display name (PATCH /me/profile), custom status (PUT /me/custom-status)
// and the status (L13: Online, Idle, Do not disturb, Invisible; PATCH /me/status). A preview card shows the result.
// Avatar upload waits for SHELL's multipart transport (m4-status-lists.md, Requests).
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../core/lists/model.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../friends/friends_page.dart' show statusLabel;
import '../home/lists_ui.dart';
import '../settings/settings_view.dart';

const statusChoices = ['online', 'idle', 'dnd', 'invisible'];

String statusHint(String s) => switch (s) {
  'idle' => 'You’ll show as away.',
  'dnd' => 'You won’t get notification sounds or pop-ups.',
  'invisible' => 'You’ll show as offline, but can still use Cindrly.',
  _ => '',
};

/// L13: the status menu (user panel, You tab).
Future<void> showStatusMenu(BuildContext context, {Offset? at}) async {
  final session = SessionScope.of(context);
  final lists = listsOf(context);
  final me = await lists.queries.person(session.userId).first;
  if (!context.mounted) return;
  final current = me?.status ?? 'online';
  await showListMenu(context, at: at, title: 'Set status', [
    for (final st in statusChoices)
      MenuItemSpec(statusLabel(st), () => lists.setStatus(st), checked: st == current, key: Key('status-$st')),
  ]);
}

class ProfileSettings extends StatefulWidget {
  const ProfileSettings({super.key});

  @override
  State<ProfileSettings> createState() => _ProfileSettingsState();
}

class _ProfileSettingsState extends State<ProfileSettings> {
  final _name = TextEditingController();
  final _custom = TextEditingController();
  bool _loaded = false;
  bool _busy = false;
  String? _error;
  bool _saved = false;

  @override
  void dispose() {
    _name.dispose();
    _custom.dispose();
    super.dispose();
  }

  void _load(Person? me) {
    if (_loaded || me == null) return;
    _loaded = true;
    _name.text = me.displayName ?? '';
    _custom.text = me.customStatus ?? '';
  }

  Future<void> _save(Person me) async {
    final lists = listsOf(context);
    setState(() {
      _busy = true;
      _error = null;
      _saved = false;
    });
    try {
      if (_name.text.trim() != (me.displayName ?? '')) await lists.updateProfile(displayName: _name.text);
      if (_custom.text.trim() != (me.customStatus ?? '')) await lists.setCustomStatus(text: _custom.text);
      if (mounted) setState(() => _saved = true);
    } catch (e) {
      if (mounted) setState(() => _error = describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    return QueryBuilder<Person?>(
      id: session.userId,
      query: (q) => q.queries.person(session.userId),
      builder: (context, me) {
        _load(me);
        if (me == null) return const SkeletonRows(count: 3, avatar: false);
        final status = me.status ?? 'online';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsGroup(
              title: 'Preview',
              children: [
                ListenableBuilder(
                  listenable: Listenable.merge([_name, _custom]),
                  builder: (context, _) {
                    final shown = _name.text.trim().isEmpty ? me.username : _name.text.trim();
                    return Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          PersonAvatar(person: me, size: 48),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(shown, key: const Key('profile-preview-name'), style: s.rowLabel),
                                Text(me.username, style: s.meta),
                                if (_custom.text.trim().isNotEmpty) Text(_custom.text.trim(), style: s.small),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
            SettingsGroup(
              title: 'Profile',
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LabeledField(
                        label: 'Display name',
                        controller: _name,
                        fieldKey: const Key('profile-display-name'),
                        hint: me.username,
                        helper: 'Shown instead of your username. Leave it empty to use your username.',
                        maxLength: 32,
                      ),
                      const SizedBox(height: 10),
                      LabeledField(
                        label: 'Custom status',
                        controller: _custom,
                        fieldKey: const Key('profile-custom-status-field'),
                        hint: 'What’s up?',
                        maxLength: 128,
                        error: _error,
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: PrimaryButton(
                          key: const Key('profile-save'),
                          label: 'Save changes',
                          block: false,
                          busy: _busy,
                          onPressed: () => _save(me),
                        ),
                      ),
                      if (_saved)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              'Saved.',
                              key: const Key('profile-saved'),
                              style: s.small.copyWith(color: t.ok),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: 'Status',
              hint: statusHint(status).isEmpty ? null : statusHint(status),
              children: [
                for (final st in statusChoices)
                  ListTile(
                    key: Key('profile-status-$st'),
                    minTileHeight: 44,
                    selected: st == status,
                    leading: PresenceDot(state: st == 'invisible' ? 'offline' : st),
                    title: Text(statusLabel(st), style: s.rowLabel),
                    trailing: st == status ? Icon(Icons.check, size: 18, color: t.accent) : null,
                    onTap: () => runAction(context, () => listsOf(context).setStatus(st)),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
