// Settings → About → Diagnostics (M4 spec §8.2): the M0 go/no-go checks (lib/checks.dart) on this device: the Rust
// core's Argon2id against the web client's vector, the encrypted database, a WebRTC loopback, screen sources.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../checks.dart';
import '../../src/rust/api/smoke.dart';
import '../../ui/icons/icons.dart';

/// One check's state: running, passed (with what it found) or failed (with why).
class CheckResult {
  const CheckResult.running() : ok = null, text = 'Checking…';
  const CheckResult.passed(this.text) : ok = true;
  const CheckResult.failed(this.text) : ok = false;
  final bool? ok;
  final String text;
}

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  final Map<String, CheckResult> _results = {};
  String? _screens;

  @override
  void initState() {
    super.initState();
    _runAll();
  }

  Future<void> _run(String name, Future<String> Function() check) async {
    setState(() => _results[name] = const CheckResult.running());
    CheckResult result;
    try {
      result = CheckResult.passed(await check());
    } catch (e) {
      result = CheckResult.failed('$e');
    }
    if (mounted) setState(() => _results[name] = result);
  }

  Future<void> _runAll() async {
    await Future.wait([
      _run('Account keys (Argon2id in Rust)', () async {
        final keys = await checkRustKdf();
        return 'authKey ${keys.authKeyHex.substring(0, 16)}… matches the web client (${keys.millis} ms)';
      }),
      _run('Encrypted database', checkSqlcipher),
      _run('WebRTC', checkWebrtcLoopback),
    ]);
  }

  Future<void> _listScreens() async {
    String text;
    try {
      final n = await countShareableScreens();
      text = n == 1 ? '1 screen can be shared' : '$n screens can be shared';
    } catch (e) {
      text = 'Could not list screens: $e';
    }
    if (mounted) setState(() => _screens = text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Diagnostics')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                FlameMark(size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 8),
                Text('Cindrly', textAlign: TextAlign.center, style: theme.textTheme.displaySmall),
                const SizedBox(height: 4),
                Text('Diagnostics', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                const SizedBox(height: 24),
                _InfoRow(label: 'Running on', value: platformLabel()),
                _InfoRow(label: 'Rust core', value: coreVersion()),
                const Divider(height: 32),
                for (final entry in _results.entries) _CheckRow(name: entry.key, result: entry.value),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _runAll,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Run again'),
                    ),
                    if (isDesktop)
                      OutlinedButton.icon(
                        onPressed: _listScreens,
                        icon: const Icon(Icons.screen_share_outlined),
                        label: const Text('List screens to share'),
                      ),
                  ],
                ),
                if (_screens != null) ...[
                  const SizedBox(height: 8),
                  Text(_screens!, key: const Key('screens'), textAlign: TextAlign.center),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 110, child: Text(label, style: Theme.of(context).textTheme.labelLarge)),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.name, required this.result});
  final String name;
  final CheckResult result;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final Widget icon = switch (result.ok) {
      null => const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
      true => Icon(Icons.check_circle, color: colors.primary, semanticLabel: 'passed'),
      false => Icon(Icons.error, color: colors.error, semanticLabel: 'failed'),
    };
    return ListTile(
      key: Key('check-$name'),
      contentPadding: EdgeInsets.zero,
      leading: icon,
      title: Text(name),
      subtitle: Text(result.text),
      onLongPress: () => Clipboard.setData(ClipboardData(text: '$name: ${result.text}')),
    );
  }
}
