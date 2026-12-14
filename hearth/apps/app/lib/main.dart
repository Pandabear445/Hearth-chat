// Cindrly native app. Milestone M0: a hello screen that proves the Rust core, the encrypted database and WebRTC work on
// this platform. The real app (sign-in, chats, calls) starts in milestone M3 (hearth/docs/NATIVE-APPS-PLAN.md).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'checks.dart';
import 'src/rust/api/smoke.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const CindrlyApp());
}

/// Cindrly's ember accent, the web client's --accent (#f2a541).
const ember = Color(0xFFF2A541);

class CindrlyApp extends StatelessWidget {
  const CindrlyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cindrly',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: ember)),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: ember, brightness: Brightness.dark),
      ),
      home: const HelloScreen(),
    );
  }
}

/// One check's state: running, passed (with what it found) or failed (with why).
class CheckResult {
  const CheckResult.running() : ok = null, text = 'Checking…';
  const CheckResult.passed(this.text) : ok = true;
  const CheckResult.failed(this.text) : ok = false;
  final bool? ok;
  final String text;
}

class HelloScreen extends StatefulWidget {
  const HelloScreen({super.key});

  @override
  State<HelloScreen> createState() => _HelloScreenState();
}

class _HelloScreenState extends State<HelloScreen> {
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
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(Icons.local_fire_department_rounded, color: ember, size: 56),
                const SizedBox(height: 8),
                Text('Cindrly', textAlign: TextAlign.center, style: theme.textTheme.displaySmall),
                const SizedBox(height: 4),
                Text('Native app preview', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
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
