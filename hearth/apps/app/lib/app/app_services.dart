// What the whole app shares, above any one account (M4 spec §5.2): the accounts list, the sessions, the device-wide
// secure store, the TLS pins, the per-device preferences, the window, the toaster. Built once in main.dart (or by a
// test with fakes) and handed down by [AppScope].
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/crypto/rust_core.dart';
import '../core/net/pinning.dart';
import '../core/store/device_secure_store.dart';
import '../core/store/secure_store.dart';
import '../src/rust/api/net.dart' as net;
import '../ui/widgets/toaster.dart';
import 'accounts/account_registry.dart';
import 'accounts/session_manager.dart';
import 'contracts/session.dart';
import 'platform/window.dart';
import 'prefs.dart';

/// The server picker's default (A1): `--dart-define=CINDRLY_DEFAULT_SERVER=https://…`, empty for none.
const defaultServer = String.fromEnvironment('CINDRLY_DEFAULT_SERVER');

/// The SPKI hash of a DER certificate, in the Rust core (no trust decision is made in Dart).
String rustSpkiHash(Uint8List der) => net.certSpkiSha256(der: der);

class AppServices {
  AppServices({
    required this.registry,
    required this.secure,
    required this.pins,
    required this.prefs,
    required this.window,
    required this.sessions,
    ToasterController? toaster,
    this.defaultServerUrl = defaultServer,
    this.appVersion = '0.4.0',
    this.systemTitleBar = false,
  }) : toaster = toaster ?? ToasterController();

  final AccountRegistry registry;
  final ListableSecureStore secure;
  final PinnedClients pins;
  final AppPrefs prefs;
  final WindowControls window;
  final SessionManager sessions;
  final ToasterController toaster;
  final String defaultServerUrl;
  final String appVersion;

  /// Linux: "Use the system title bar" was on at start (the runner then kept the window's decorations).
  final bool systemTitleBar;

  /// A10 "Add account": the account screens show over the signed-in app until it is done or cancelled.
  final addingAccount = ValueNotifier(false);

  /// The real app: files under the platform's support directory, the OS keychain, the Rust captcha solver.
  static Future<AppServices> open({required void Function(Session s) registerPackages, bool? keepAllConnected}) async {
    final support = await getApplicationSupportDirectory();
    final secure = DeviceSecureStore();
    final pins = PinnedClients(pins: SecurePinStore(secure), hash: rustSpkiHash);
    final registry = AccountRegistry(File('${support.path}/accounts.json'));
    final prefs = AppPrefs(File('${support.path}/prefs.json'));
    await prefs.load();
    final desktop = !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    final sessions = SessionManager(
      SessionEnvironment(
        secure: secure,
        pins: pins,
        solveCaptcha: rustCaptchaSolver,
        supportDir: support,
        keepAllConnected: keepAllConnected ?? desktop,
        registerPackages: registerPackages,
      ),
      registry,
    );
    final window = MethodChannelWindow();
    return AppServices(
      registry: registry,
      secure: secure,
      pins: pins,
      prefs: prefs,
      window: window,
      sessions: sessions,
      systemTitleBar: await window.systemTitleBar(),
    );
  }

  Future<void> dispose() async {
    await sessions.closeAll();
    pins.close();
  }
}

/// Hands [AppServices] down the tree.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});
  final AppServices services;

  static AppServices of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(s != null, 'No AppScope above this widget');
    return s!.services;
  }

  static AppServices? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()?.services;

  @override
  bool updateShouldNotify(AppScope oldWidget) => oldWidget.services != services;
}
