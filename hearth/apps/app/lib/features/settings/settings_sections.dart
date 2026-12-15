// SHELL's Settings sections (M4 spec §2.6): My account, Appearance, Accounts, Desktop, About, and placeholders for
// the packages' sections (My profile and Notifications: LISTS; Privacy & safety: TRUST) until they register theirs.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../app/shell/accounts_ui.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../auth/auth_screens.dart';
import 'diagnostics_page.dart';
import 'settings_view.dart';

/// The Rust core's version line; a function so tests run without the library.
typedef CoreVersion = String Function();

/// Registers SHELL's sections and the package placeholders into [s]'s registry (bootstrap.dart, before packages).
void registerShellSettings(Session s, {OpenExternal openExternal = openInBrowser, CoreVersion? coreVersion}) {
  final r = s.registries.settings;
  r.register(
    SettingsEntry(
      section: SettingsSection.myAccount,
      title: 'My account',
      icon: CindrlyIcons.person,
      builder: (c) => MyAccountSection(openExternal: openExternal),
    ),
  );
  r.register(
    SettingsEntry(
      section: SettingsSection.myProfile,
      title: 'My profile',
      icon: CindrlyIcons.you,
      builder: (c) => const SectionPlaceholder(),
    ),
  );
  r.register(
    SettingsEntry(
      section: SettingsSection.appearance,
      title: 'Appearance',
      icon: CindrlyIcons.palette,
      builder: (c) => const AppearanceSection(),
    ),
  );
  r.register(
    SettingsEntry(
      section: SettingsSection.notifications,
      title: 'Notifications',
      icon: CindrlyIcons.inbox,
      builder: (c) => const SectionPlaceholder(),
    ),
  );
  r.register(
    SettingsEntry(
      section: SettingsSection.privacy,
      title: 'Privacy & safety',
      icon: CindrlyIcons.shield,
      builder: (c) => const SectionPlaceholder(),
    ),
  );
  r.register(
    SettingsEntry(
      section: SettingsSection.accounts,
      title: 'Accounts',
      icon: CindrlyIcons.accounts,
      builder: (c) => const AccountsSection(),
    ),
  );
  r.register(
    SettingsEntry(
      section: SettingsSection.desktop,
      title: 'Desktop',
      icon: CindrlyIcons.desktop,
      desktopOnly: true,
      builder: (c) => const DesktopSection(),
    ),
  );
  r.register(
    SettingsEntry(
      section: SettingsSection.about,
      title: 'About',
      icon: CindrlyIcons.info,
      builder: (c) => AboutSection(coreVersion: coreVersion),
    ),
  );
}

class SectionPlaceholder extends StatelessWidget {
  const SectionPlaceholder({super.key});

  @override
  Widget build(BuildContext context) => Text(
    'These settings come in a later update.',
    style: CindrlyText(context.tokens).body.copyWith(color: context.tokens.text2),
  );
}

// ------------------------------------------------------------------------------------------------ My account

class MyAccountSection extends StatelessWidget {
  const MyAccountSection({super.key, required this.openExternal});
  final OpenExternal openExternal;

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final t = context.tokens;
    final entry = AppScope.of(context).registry.active;
    final name = entry?.shownName ?? s.username;
    void web() => openExternal(s.origin.replace(path: '/', fragment: 'settings'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CindrlyAvatar(name: name, id: s.userId, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: CindrlyText(t).title),
                  Text('${s.username} · ${s.origin.host}', style: CindrlyText(t).meta),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        SettingsGroup(
          title: 'Account',
          children: [
            SettingsRow(label: 'Username', detail: s.username),
            SettingsRow(label: 'Server', detail: s.origin.host),
          ],
        ),
        SettingsGroup(
          title: 'Security',
          hint: 'These open your account settings on the server’s website, in your browser.',
          children: [
            for (final l in const ['Change password', 'Two-factor', 'Recovery key', 'Devices', 'Export'])
              SettingsRow(
                label: l,
                trailing: Icon(Icons.open_in_new, size: 16, color: t.muted),
                onTap: web,
              ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------------------------------------ Appearance

class AppearanceSection extends StatelessWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = AppScope.of(context).prefs;
    final t = context.tokens;
    final s = CindrlyText(t);
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(
            title: 'Theme',
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<ThemeMode>(
                  key: const Key('theme-mode'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (v) => prefs.setThemeMode(v.first),
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Text size',
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(
                  children: [
                    Text('Aa', style: s.small),
                    Expanded(
                      child: Slider(
                        key: const Key('text-scale'),
                        value: prefs.textScale,
                        min: 0.9,
                        max: 1.3,
                        divisions: 4,
                        label: '${(prefs.textScale * 100).round()}%',
                        semanticFormatterCallback: (v) => 'Text size ${(v * 100).round()} percent',
                        onChanged: (v) => prefs.setTextScale(v),
                      ),
                    ),
                    Text('Aa', style: s.body.copyWith(fontSize: 20)),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 44,
                      child: Text('${(prefs.textScale * 100).round()}%', style: s.meta, textAlign: TextAlign.end),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Motion',
            children: [
              SwitchListTile(
                key: const Key('reduce-motion'),
                title: Text('Reduce motion', style: s.rowLabel),
                subtitle: Text(
                  prefs.reduceMotion == null ? 'Following your system setting' : 'Set for this device',
                  style: s.meta,
                ),
                value: prefs.reduceMotion ?? MediaQuery.disableAnimationsOf(context),
                onChanged: (v) => prefs.setReduceMotion(v),
              ),
              if (prefs.reduceMotion != null)
                SettingsRow(label: 'Follow the system setting', onTap: () => prefs.setReduceMotion(null)),
            ],
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------------------------------------------- Accounts

class AccountsSection extends StatelessWidget {
  const AccountsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final session = SessionScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsGroup(title: 'Signed in on this device', children: [AccountList()]),
        SettingsGroup(
          title: 'This server’s certificate',
          hint:
              'Only needed when the server’s admin changed its certificate and this device refuses to connect. '
              'Forgetting it means the next certificate is trusted on first use again.',
          children: [_CertRow(app: app, origin: session.origin)],
        ),
      ],
    );
  }
}

class _CertRow extends StatefulWidget {
  const _CertRow({required this.app, required this.origin});
  final AppServices app;
  final Uri origin;

  @override
  State<_CertRow> createState() => _CertRowState();
}

class _CertRowState extends State<_CertRow> {
  String? _pin;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await widget.app.pins.pinFor(widget.origin);
    if (mounted) {
      setState(() {
        _pin = p;
        _loaded = true;
      });
    }
  }

  Future<void> _forget() async {
    final ok = await confirm(
      context,
      title: 'Forget the certificate?',
      message:
          'Only do this if the admin of ${widget.origin.host} told you the certificate changed. If someone is '
          'pretending to be the server, forgetting it lets them in: compare the new fingerprint with the admin '
          'before you trust it.',
      confirmLabel: 'Forget it',
      danger: true,
    );
    if (!ok) return;
    try {
      await widget.app.pins.forget(widget.origin);
      widget.app.toaster.show('The certificate was forgotten.');
      await _load();
    } catch (e) {
      widget.app.toaster.error(describe(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (!_loaded) return const SettingsRow(label: 'Certificate');
    final pin = _pin;
    if (pin == null) {
      return SettingsRow(label: widget.origin.host, detail: 'Trusted by this device’s system, nothing pinned.');
    }
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.origin.host, style: CindrlyText(t).rowLabel),
          const SizedBox(height: 6),
          Text(fingerprintGroups(pin).join(' '), style: CindrlyText(t).safety.copyWith(fontSize: 13)),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const Key('forget-cert'),
              onPressed: _forget,
              child: const Text('Forget the certificate'),
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------------------------------------------- Desktop

class DesktopSection extends StatefulWidget {
  const DesktopSection({super.key});

  @override
  State<DesktopSection> createState() => _DesktopSectionState();
}

class _DesktopSectionState extends State<DesktopSection> {
  bool? _systemBar;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_systemBar == null) {
      AppScope.of(context).window.systemTitleBar().then((v) {
        if (mounted) setState(() => _systemBar = v);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = CindrlyText(context.tokens);
    final linux = defaultTargetPlatform == TargetPlatform.linux;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (linux)
          SettingsGroup(
            title: 'Window',
            hint: 'For tiling window managers. Restart Cindrly to apply.',
            children: [
              SwitchListTile(
                key: const Key('system-title-bar'),
                title: Text('Use the system title bar', style: s.rowLabel),
                value: _systemBar ?? false,
                onChanged: _systemBar == null
                    ? null
                    : (v) async {
                        await AppScope.of(context).window.setSystemTitleBar(v);
                        setState(() => _systemBar = v);
                      },
              ),
            ],
          ),
        SettingsGroup(
          title: 'Start-up',
          children: [
            SettingsRow(label: 'Open Cindrly when you sign in to your computer', detail: comingLater, enabled: false),
            SettingsRow(
              label: defaultTargetPlatform == TargetPlatform.macOS ? 'Menu bar icon' : 'Keep running in the tray',
              detail: comingLater,
              enabled: false,
            ),
          ],
        ),
      ],
    );
  }
}

const comingLater = 'Coming in a later update';

// ----------------------------------------------------------------------------------------------------- About

class AboutSection extends StatelessWidget {
  const AboutSection({super.key, this.coreVersion});
  final CoreVersion? coreVersion;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final session = SessionScope.of(context);
    String core;
    try {
      core = coreVersion?.call() ?? '—';
    } catch (_) {
      core = '—';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          children: [
            SettingsRow(label: 'Cindrly', detail: 'Version ${app.appVersion}'),
            SettingsRow(label: 'Encryption core', detail: core),
            ValueListenableBuilder<ServerConfig>(
              valueListenable: session.config,
              builder: (_, c, _) =>
                  SettingsRow(label: 'Server', detail: '${session.origin.host} · ${c.version ?? 'version unknown'}'),
            ),
          ],
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              key: const Key('licences'),
              label: 'Licences',
              trailing: Icon(CindrlyIcons.chevronRight, color: context.tokens.muted),
              onTap: () =>
                  showLicensePage(context: context, applicationName: 'Cindrly', applicationVersion: app.appVersion),
            ),
            SettingsRow(
              key: const Key('diagnostics'),
              label: 'Diagnostics',
              detail: 'Checks the encryption core, the database and calls on this device',
              trailing: Icon(CindrlyIcons.chevronRight, color: context.tokens.muted),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DiagnosticsPage())),
            ),
          ],
        ),
      ],
    );
  }
}
