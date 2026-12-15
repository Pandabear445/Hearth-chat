// The Settings skeleton (M4 spec §2.6): a two-pane dialog on desktop and tablet (section list left, page right, as
// ux-settings.css), a list page then a section page on phones. Sections come from the session's SettingsRegistry;
// SHELL registers its own and placeholders for the packages' (settings_sections.dart).
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';

class SettingsView extends StatefulWidget {
  const SettingsView({super.key, this.initial, required this.onClose});
  final SettingsSection? initial;
  final VoidCallback onClose;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  SettingsSection? _section;

  bool _phoneLayout = false;
  VoidCallback? _removeBack;

  @override
  void initState() {
    super.initState();
    _section = widget.initial;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Phones: Back from a section goes to the section list, through the Nav (the shell's one Back handler).
    _removeBack ??= SessionScope.maybeOf(context)?.nav.addBackHandler(() {
      if (!mounted || !_phoneLayout || _section == null) return false;
      setState(() => _section = null);
      return true;
    });
  }

  @override
  void dispose() {
    _removeBack?.call();
    super.dispose();
  }

  List<SettingsEntry> _entries(BuildContext context) {
    final desktop = FormFactor.of(context) != FormFactor.phone && !isTouchPlatform;
    return [
      for (final e in SessionScope.of(context).registries.settings.entries)
        if (!e.desktopOnly || desktop) e,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries(context);
    _phoneLayout = FormFactor.of(context).isPhone;
    if (_phoneLayout) return _phone(context, entries);
    final current = entries.where((e) => e.section == _section).firstOrNull ?? entries.firstOrNull;
    final t = context.tokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 218,
          color: t.s1,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(10, 18, 10, 18),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: Text('SETTINGS', style: CindrlyText(t).groupLabel),
              ),
              for (final e in entries)
                _SectionTile(entry: e, selected: e == current, onTap: () => setState(() => _section = e.section)),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: t.s2,
            child: Stack(
              children: [
                Positioned.fill(
                  child: current == null
                      ? const SizedBox.shrink()
                      : _SectionPage(key: ValueKey(current.section), entry: current),
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: IconBtn(
                    key: const Key('settings-close'),
                    icon: CindrlyIcons.close,
                    label: 'Close settings',
                    onPressed: widget.onClose,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _phone(BuildContext context, List<SettingsEntry> entries) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final current = entries.where((e) => e.section == _section).firstOrNull;
    if (current != null) {
      return Column(
        children: [
          _PhoneHeader(title: current.title, onBack: () => setState(() => _section = null)),
          Expanded(
            child: _SectionPage(key: ValueKey(current.section), entry: current, showTitle: false),
          ),
        ],
      );
    }
    return Column(
      children: [
        _PhoneHeader(title: 'Settings', onBack: widget.onClose),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final e in entries)
                ListTile(
                  key: Key('settings-${e.section.name}'),
                  minTileHeight: 48,
                  leading: Icon(e.icon, color: t.text2),
                  title: Text(e.title, style: s.rowLabel),
                  trailing: Icon(CindrlyIcons.chevronRight, color: t.muted),
                  onTap: () => setState(() => _section = e.section),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhoneHeader extends StatelessWidget {
  const _PhoneHeader({required this.title, required this.onBack});
  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      height: Sizes.headH,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          IconBtn(key: const Key('settings-back'), icon: CindrlyIcons.back, label: 'Back', onPressed: onBack),
          const SizedBox(width: 4),
          Expanded(
            child: Semantics(header: true, child: Text(title, style: CindrlyText(t).title)),
          ),
        ],
      ),
    );
  }
}

class _SectionTile extends StatelessWidget {
  const _SectionTile({required this.entry, required this.selected, required this.onTap});
  final SettingsEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? t.active : Colors.transparent,
        borderRadius: BorderRadius.circular(Sizes.rSm),
        child: InkWell(
          key: Key('settings-${entry.section.name}'),
          borderRadius: BorderRadius.circular(Sizes.rSm),
          onTap: onTap,
          child: Semantics(
            selected: selected,
            button: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(entry.icon, size: 18, color: selected ? t.text : t.text2),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      entry.title,
                      style: CindrlyText(t).rowLabel.copyWith(color: selected ? t.text : t.text2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionPage extends StatelessWidget {
  const _SectionPage({super.key, required this.entry, this.showTitle = true});
  final SettingsEntry entry;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final slots = SessionScope.of(context).registries.settings.slots(entry.section);
    return ListView(
      padding: EdgeInsets.fromLTRB(showTitle ? 32 : 16, showTitle ? 28 : 12, showTitle ? 56 : 16, 28),
      children: [
        if (showTitle)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Semantics(header: true, child: Text(entry.title, style: CindrlyText(t).dialogTitle)),
          ),
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                entry.builder(context),
                for (final b in slots) ...[const SizedBox(height: 20), b(context)],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A titled group of settings rows (the web's `.set-group`).
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children, this.hint});
  final String? title;
  final String? hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(title!.toUpperCase(), style: s.groupLabel),
            ),
          Material(
            color: t.s1,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Sizes.rMd),
              side: BorderSide(color: t.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(children: children),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(hint!, style: s.meta),
            ),
        ],
      ),
    );
  }
}

/// One row: label (and detail) left, a control or chevron right.
class SettingsRow extends StatelessWidget {
  const SettingsRow({super.key, required this.label, this.detail, this.trailing, this.onTap, this.enabled = true});
  final String label;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return ListTile(
      enabled: enabled,
      minTileHeight: 48,
      title: Text(label, style: s.rowLabel.copyWith(color: enabled ? t.text : t.muted)),
      subtitle: detail == null ? null : Text(detail!, style: s.meta),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
