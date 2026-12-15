// The test world (M4 spec §7.2): AppServices built from in-memory parts (secure store, pins, registry, prefs, a fake
// window), sessions over an in-memory encrypted database and a scripted HTTP transport, and the frame every widget
// test pumps screens into. Nothing here needs the Rust library.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:cindrly/app/accounts/account_registry.dart';
import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/accounts/session_manager.dart';
import 'package:cindrly/app/app_services.dart';
import 'package:cindrly/app/bootstrap.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/app/platform/window.dart';
import 'package:cindrly/app/prefs.dart';
import 'package:cindrly/core/account/account.dart';
import 'package:cindrly/core/api/api_client.dart';
import 'package:cindrly/core/api/transport.dart';
import 'package:cindrly/core/net/pinning.dart';
import 'package:cindrly/core/store/database.dart';
import 'package:cindrly/core/store/secure_store.dart';
import 'package:cindrly/core/trust/trust_policy.dart';
import 'package:cindrly/ui/theme/theme.dart';
import 'package:cindrly/ui/widgets/toaster.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class Req {
  Req(this.method, this.url, this.body);
  final String method;
  final Uri url;
  final Object? body;
}

/// Answers requests from a routing function (default: 404 for everything).
class FakeTransport implements HttpTransport {
  FakeTransport([this.route]);
  HttpReply Function(Req r)? route;
  final reqs = <Req>[];

  @override
  Future<HttpReply> send(String method, Uri url, Map<String, String> headers, String? body) async {
    final r = Req(method, url, body == null ? null : jsonDecode(body));
    reqs.add(r);
    return route?.call(r) ?? HttpReply(404, '{"error":"Not found."}', const {});
  }

  @override
  void close() {}
}

HttpReply json(int status, Object body) => HttpReply(status, jsonEncode(body), const {});

/// The SPKI hasher tests use (the app's is the Rust core's): sha-free, deterministic, 64 hex digits.
String fakeSpki(Uint8List der) =>
    (der.fold<int>(7, (a, b) => (a * 31 + b) & 0xffffffff)).toRadixString(16).padLeft(64, '0');

class TestWorld {
  TestWorld._(this.services, this.window, this.secure);

  final AppServices services;
  final FakeWindow window;
  final InMemorySecureStore secure;

  static TestWorld create({String defaultServer = ''}) {
    final secure = InMemorySecureStore();
    final pins = PinnedClients(pins: MemoryPinStore(), hash: fakeSpki);
    final registry = AccountRegistry(null);
    final window = FakeWindow();
    final sessions = SessionManager(
      SessionEnvironment(
        secure: secure,
        pins: pins,
        solveCaptcha: (s, d) async => 1,
        transportFor: (o) async => FakeTransport(),
        trustPolicy: TofuTrustPolicy.new,
        connectSockets: false,
      ),
      registry,
    );
    return TestWorld._(
      AppServices(
        registry: registry,
        secure: secure,
        pins: pins,
        prefs: AppPrefs(null),
        window: window,
        sessions: sessions,
        toaster: ToasterController(),
        defaultServerUrl: defaultServer,
      ),
      window,
      secure,
    );
  }

  /// A signed-in account (no network): its session is open and, by default, active.
  Future<AppSession> addAccount({
    String username = 'robin',
    String userId = 'u_robin',
    String origin = 'https://ember.example:443',
    String? displayName = 'Robin',
    bool active = true,
    ConnectionStatus connection = ConnectionStatus.online,
    ServerConfig config = const ServerConfig({'name': 'Ember Hall', 'version': '7.4.0'}),
  }) async {
    final key = accountKeyFor(origin, userId);
    final secure = PrefixedSecureStore(this.secure, 'acct/$key/');
    final db = CindrlyDatabase.memory(Uint8List.fromList(List.filled(32, 3)));
    final api = ApiClient(Uri.parse(origin), transport: FakeTransport(), solveCaptcha: (s, d) async => 1);
    final account = Account(
      api: api,
      db: db,
      secure: secure,
      trust: TofuTrustPolicy(),
      onSignedOut: (r) => services.sessions.debugSignedOut(key, r),
    );
    final s = AppSession(
      accountKey: key,
      origin: Uri.parse(origin),
      api: api,
      db: db,
      account: account,
      secure: secure,
      debugUserId: userId,
      debugUsername: username,
    );
    registerShell(s, coreVersion: () => 'cindrly-core 0.4.0 (test)');
    s.debugSetConnection(connection);
    s.debugSetConfig(config);
    final prev = services.registry.activeKey;
    await services.sessions.debugAdd(
      AccountEntry(accountKey: key, origin: origin, userId: userId, username: username, displayName: displayName),
      s,
    );
    if (!active && prev != null) await services.registry.setActive(prev);
    return s;
  }

  Future<void> dispose() async {
    await services.sessions.closeAll();
  }
}

/// A form factor as the goldens take it (M4 spec §3.1): the window size and the platform it pretends to be.
enum TestFF {
  desktop(Size(1400, 900), TargetPlatform.macOS),
  tablet(Size(1000, 760), TargetPlatform.macOS),
  phone(Size(390, 844), TargetPlatform.iOS),

  /// An iPad held upright and a phone turned sideways (§3.1, §7.1): the in-between sizes the main three miss.
  tabletPortrait(Size(820, 1180), TargetPlatform.iOS),
  phoneSideways(Size(844, 390), TargetPlatform.iOS);

  const TestFF(this.size, this.platform);
  final Size size;
  final TargetPlatform platform;

  /// The three every golden is taken at by default.
  static const main = [desktop, tablet, phone];

  /// The two extra sizes, for the screens whose layout changes with them.
  static const between = [tabletPortrait, phoneSideways];
}

/// Sizes the test window like [ff] (device pixel ratio 1).
void useWindow(WidgetTester tester, Size size, {double dpr = 1.0, double textScale = 1.0}) {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = size * dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// A standalone screen in the app's theme, with AppScope and optionally a session.
class TestFrame extends StatelessWidget {
  const TestFrame({
    super.key,
    required this.world,
    required this.child,
    this.brightness = Brightness.dark,
    this.session,
  });
  final TestWorld world;
  final Widget child;
  final Brightness brightness;
  final Session? session;

  @override
  Widget build(BuildContext context) => AppScope(
    services: world.services,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(brightness),
      builder: (context, child) => Theme(
        data: buildTheme(brightness, phone: MediaQuery.sizeOf(context).width <= 760),
        child: Toaster(controller: world.services.toaster, child: child!),
      ),
      home: session == null ? child : SessionScope(session: session!, child: child),
    ),
  );
}

/// Pumps until [finder] shows (bounded), for screens that wait on async work.
Future<void> pumpUntil(WidgetTester tester, Finder finder, {int max = 100}) async {
  for (var i = 0; i < max && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets real async work (database, timers in the code under test) run, then settles frames.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pumpAndSettle(
    const Duration(milliseconds: 50),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

/// The labelled, enabled buttons in the semantics tree, and those of them with no tap action (which TalkBack's
/// ACTION_CLICK or UIA's Invoke could not activate; the tap-target guidelines skip such nodes).
({List<String> buttons, List<String> missing}) semanticButtons(WidgetTester tester) {
  final buttons = <String>[], missing = <String>[];
  void visit(SemanticsNode n) {
    final d = n.getSemanticsData();
    final f = d.flagsCollection;
    if (f.isButton && d.label.isNotEmpty && f.isEnabled != Tristate.isFalse) {
      buttons.add(d.label);
      if (!d.hasAction(SemanticsAction.tap)) missing.add(d.label);
    }
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  for (final v in tester.binding.renderViews) {
    final root = v.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root);
  }
  return (buttons: buttons, missing: missing);
}
