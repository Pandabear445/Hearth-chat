// S8 Word filter (Settings → Privacy & safety), wordfilter-app.js settingsSection: the own list with its limits and
// a "Try it" box, hide or blur, and each server's suggested list on or off. Parsing, matching and sealing are the
// Rust core's (FilterService.core).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/filter/filter_service.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../safety/trust_widgets.dart';
import '../settings/settings_view.dart';

class WordFilterSection extends StatefulWidget {
  const WordFilterSection({super.key, required this.service});
  final FilterService service;

  @override
  State<WordFilterSection> createState() => _WordFilterSectionState();
}

class _WordFilterSectionState extends State<WordFilterSection> {
  late final _list = TextEditingController(text: widget.service.mine.words.join('\n'));
  final _try = TextEditingController();
  late String _action = widget.service.mine.action;
  late int _base = widget.service.at;
  late ParsedList _parsed = widget.service.core.parse(_list.text);
  bool _busy = false;

  FilterService get f => widget.service;

  @override
  void initState() {
    super.initState();
    f.changed.addListener(_onChanged);
  }

  @override
  void dispose() {
    f.changed.removeListener(_onChanged);
    _list.dispose();
    _try.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {
      // Not edited here: take the new list. Edited: keep the typing; the note says another device saved.
      if (_list.text == '' || !f.elsewhere.value) {
        _list.text = f.mine.words.join('\n');
        _action = f.mine.action;
        _base = f.at;
        _parsed = f.core.parse(_list.text);
      }
    });
  }

  void _reparse() => setState(() => _parsed = f.core.parse(_list.text));

  Future<void> _save() async {
    if (_parsed.errors.isNotEmpty) {
      toast(context, 'Fix the entries listed under the box first.', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await f.save(words: _parsed.entries, action: _action, base: _base);
      _base = f.at;
      if (mounted) toast(context, _parsed.entries.isEmpty ? 'Word filter cleared.' : 'Word filter saved.');
    } catch (e) {
      if (mounted) toastError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleServer(ServerFilter s, bool on) async {
    final off = on ? (f.mine.off.where((x) => x != s.serverId).toList()) : [...f.mine.off, s.serverId];
    try {
      await f.save(off: off);
      if (mounted) toast(context, on ? 'Using ${s.name}’s word filter.' : '${s.name}’s word filter is off for you.');
    } catch (e) {
      if (mounted) toastError(context, e);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final tryText = _try.text;
    final hit = tryText.trim().isEmpty ? null : f.core.tryIt(_parsed.entries, tryText);
    return SettingsGroup(
      title: 'Word filter',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Hide or blur messages with words you’d rather not see. Your list is end-to-end encrypted and synced '
                'to your devices: the server can’t read it, and never learns what it hides. It only changes what you '
                'see. It doesn’t stop anyone from writing these words, and your own messages are never filtered.',
                style: s.small,
              ),
              if (f.unreadable)
                KeyBar(
                  bad: true,
                  text:
                      'Your saved word filter couldn’t be opened on this device (it was saved with a key this account '
                      'no longer has). Saving starts a new one.',
                ),
              ValueListenableBuilder<bool>(
                valueListenable: f.elsewhere,
                builder: (context, v, _) => v
                    ? KeyBar(
                        text: 'Your word filter was just changed on another device.',
                        action: GhostButton(
                          label: 'Show the new list',
                          onPressed: () {
                            f.elsewhere.value = false;
                            _onChanged();
                          },
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 10),
              Text('Words and phrases', style: s.label),
              const SizedBox(height: 6),
              TextField(
                key: const Key('wf-list'),
                controller: _list,
                minLines: 4,
                maxLines: 8,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => _reparse(),
                decoration: const InputDecoration(hintText: 'One word or phrase per line'),
              ),
              const SizedBox(height: 4),
              Text('${_parsed.entries.length} of $filterMaxEntries entries', style: s.meta),
              for (final e in _parsed.errors.take(8)) Text(e.line, style: s.meta.copyWith(color: t.danger)),
              if (_parsed.errors.length > 8)
                Text('…and ${_parsed.errors.length - 8} more.', style: s.meta.copyWith(color: t.danger)),
              const SizedBox(height: 4),
              Text(filterHow, style: s.meta),
              const SizedBox(height: 12),
              Text('When a message matches', style: s.label),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'hide', label: Text('Hide them')),
                  ButtonSegment(value: 'blur', label: Text('Blur them')),
                ],
                selected: {_action},
                onSelectionChanged: (v) => setState(() => _action = v.first),
                showSelectedIcon: false,
              ),
              const SizedBox(height: 4),
              Text(
                'Hidden messages leave a row you can click to show them; blurred ones show once you click them. '
                'Everywhere else (previews, notifications, search) they say they’re hidden.',
                style: s.meta,
              ),
              const SizedBox(height: 12),
              Text('Try it', style: s.label),
              const SizedBox(height: 6),
              TextField(
                key: const Key('wf-try'),
                controller: _try,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(hintText: 'Type a message to try the list'),
              ),
              if (tryText.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tryItLine(hit, blur: _action == 'blur'),
                    key: const Key('wf-try-out'),
                    style: s.small.copyWith(color: hit == null ? t.text2 : t.danger),
                  ),
                ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: PrimaryButton(label: 'Save word filter', busy: _busy, block: false, onPressed: _save),
              ),
              const SizedBox(height: 18),
              Text('Servers’ suggested lists', style: s.label),
              const SizedBox(height: 4),
              Text(
                'People who manage a server can suggest a list for it. It isn’t secret: everyone in the server can see '
                'it. Your app applies it in that server’s channels and threads (never in your DMs) unless you turn it '
                'off here. Which ones you turn off is saved in your encrypted list, so the server doesn’t know that '
                'either.',
                style: s.meta,
              ),
              if (f.servers.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('None of your servers suggests a word filter.', style: s.meta),
                ),
              for (final sv in f.servers.values)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: !f.mine.off.contains(sv.serverId),
                  onChanged: (on) => unawaited(_toggleServer(sv, on)),
                  title: Text('Use ${sv.name}’s list', style: s.body),
                  subtitle: Text(
                    '${sv.words.length} ${sv.words.length == 1 ? 'entry' : 'entries'} · '
                    '${sv.action == 'blur' ? 'blurs' : 'hides'} matching messages',
                    style: s.meta,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The row a hidden message leaves, or the blur's label (MESSAGES draws it through ContentFilterPort; this is the
/// shared look for the word filter's words).
class FilteredRow extends StatelessWidget {
  const FilteredRow({super.key, required this.label, required this.onShow});
  final String label;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Text(label, style: CindrlyText(t).meta),
        const SizedBox(width: 6),
        GhostButton(label: 'Show', onPressed: onShow),
      ],
    );
  }
}
