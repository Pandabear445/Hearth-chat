// The app's root (M4 spec §3, §5.3): theme from the device preferences, the title bar on Windows and Linux, and the
// one decision of what fills the window: the account screens (no account yet, or "Add account"), A12 (signed out),
// or the active session's shell behind its gates (terms, welcome).
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_backend.dart';
import '../features/auth/auth_controller.dart';
import '../features/auth/auth_screens.dart';
import '../features/auth/signed_out_page.dart';
import '../ui/icons/icons.dart';
import '../ui/layout/form_factor.dart';
import '../ui/theme/text.dart';
import '../ui/theme/theme.dart';
import '../ui/theme/tokens.dart';
import '../ui/widgets/title_bar.dart';
import '../ui/widgets/toaster.dart';
import 'app_services.dart';
import 'contracts/contracts.dart';
import 'platform/window.dart';
import 'shell/shells.dart';

class CindrlyApp extends StatelessWidget {
  const CindrlyApp({
    super.key,
    required this.services,
    this.authBackend,
    this.openExternal = openInBrowser,
    this.start = true,
    this.ownTitleBar,
  });

  final AppServices services;

  /// The account screens' backend; null: the real one over [AppServices.sessions].
  final AuthBackend? authBackend;
  final OpenExternal openExternal;

  /// Opens the device's accounts on first build (tests that add sessions themselves pass false).
  final bool start;

  /// Draws the Windows/Linux title bar; null: per platform and the "Use the system title bar" setting.
  final bool? ownTitleBar;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: services,
      child: ListenableBuilder(
        listenable: services.prefs,
        builder: (context, _) => MaterialApp(
          title: 'Cindrly',
          debugShowCheckedModeBanner: false,
          themeMode: services.prefs.themeMode,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          builder: (context, child) => _Frame(services: services, ownTitleBar: ownTitleBar, child: child!),
          home: AppRoot(authBackend: authBackend, openExternal: openExternal, start: start),
        ),
      ),
    );
  }
}

/// Per-device appearance (text size, reduced motion, the phone type scale), the toaster and the title bar.
class _Frame extends StatelessWidget {
  const _Frame({required this.services, required this.ownTitleBar, required this.child});
  final AppServices services;
  final bool? ownTitleBar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final prefs = services.prefs;
    final brightness = switch (prefs.themeMode) {
      ThemeMode.dark => Brightness.dark,
      ThemeMode.light => Brightness.light,
      ThemeMode.system => mq.platformBrightness,
    };
    final phone = FormFactor.of(context).isPhone;
    final scale = mq.textScaler.scale(1) * prefs.textScale;
    final reduce = prefs.reduceMotion ?? mq.disableAnimations;
    final bar = ownTitleBar ?? (drawsOwnTitleBar && !services.systemTitleBar);
    // macOS: the real platform (not a test's override) keeps its traffic lights over a strip of ours.
    final macStrip = ownTitleBar == null && !kIsWeb && Platform.isMacOS;
    Widget body = Theme(
      data: buildTheme(brightness, phone: phone),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle(brightness),
        child: MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(scale), disableAnimations: reduce),
          child: ReduceMotion(
            reduce: reduce,
            child: Toaster(controller: services.toaster, child: child),
          ),
        ),
      ),
    );
    if (macStrip) {
      return Column(
        children: [
          MacTitleStrip(window: services.window),
          Expanded(
            child: MediaQuery.removePadding(context: context, removeTop: true, child: body),
          ),
        ],
      );
    }
    if (!bar) return body;
    // The bar sits above the Navigator, so dialogs never cover it; its menu needs only this Overlay.
    body = Theme(
      data: buildTheme(brightness),
      child: Overlay.wrap(
        child: Column(
          children: [
            // In fullscreen the window has no frame, as with the system's own bar: ours goes too.
            ValueListenableBuilder<WindowState>(
              valueListenable: services.window.state,
              builder: (context, w, _) => w.fullscreen
                  ? const SizedBox.shrink()
                  : Material(
                      type: MaterialType.transparency,
                      child: TitleBar(window: services.window, menu: _menu(services)),
                    ),
            ),
            // Its own semantics container: the routes' modal barriers block the nodes painted before them, and
            // without it the title bar's buttons would be among them (gone for screen readers and UIA).
            Expanded(
              child: Semantics(
                container: true,
                child: MediaQuery.removePadding(context: context, removeTop: true, child: body),
              ),
            ),
          ],
        ),
      ),
    );
    return body;
  }

  static List<TitleMenuItem> _menu(AppServices s) => [
    TitleMenuItem('Settings', () => s.sessions.active?.nav.openOverlay(const SettingsLocation())),
    TitleMenuItem('Add account', () => s.addingAccount.value = true),
    TitleMenuItem('Quit Cindrly', () => s.window.close()),
  ];
}

/// What fills the window.
class AppRoot extends StatefulWidget {
  const AppRoot({super.key, this.authBackend, this.openExternal = openInBrowser, this.start = true});
  final AuthBackend? authBackend;
  final OpenExternal openExternal;
  final bool start;

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  late final AppServices app = AppScope.of(context);
  bool _starting = true;
  AuthController? _auth;
  String? _prefill;
  String? _page;

  /// Dialogs and sheets belong to the page that opened them (a session's switcher, its sign-out confirmation): when
  /// the root page changes (signed out, another account, adding one) they close, so none is left over the new page.
  void _showing(String page) {
    final before = _page;
    _page = page;
    if (before == null || before == page) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.maybeOf(context)?.popUntil((r) => r.isFirst);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (widget.start) {
      try {
        await app.sessions.start();
      } catch (_) {
        // An account that can't open shows as signed out or asks to sign in again.
      }
    }
    if (mounted) setState(() => _starting = false);
  }

  AuthController _authController() => _auth ??= AuthController(
    widget.authBackend ?? ManagerAuthBackend(app.sessions),
    onSignedIn: () {
      final o = _auth?.origin;
      if (o != null) app.prefs.addRecentServer(o.toString());
      app.addingAccount.value = false;
      _prefill = null;
      _dropAuth();
    },
  );

  void _dropAuth() {
    final a = _auth;
    _auth = null;
    if (a != null) WidgetsBinding.instance.addPostFrameCallback((_) => a.dispose());
  }

  @override
  void dispose() {
    _auth?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_starting) return const _Splash();
    return ListenableBuilder(
      listenable: Listenable.merge([app.sessions, app.registry, app.addingAccount, app.sessions.signedOut]),
      builder: (context, _) {
        final notice = app.sessions.signedOut.value;
        final active = app.sessions.active;
        final adding = app.addingAccount.value;
        if (notice != null && !adding) {
          _showing('signed-out');
          _dropAuth();
          return SignedOutPage(
            reason: notice.reason,
            account: '${notice.entry.shownName} on ${notice.entry.host}',
            onSignInAgain: () {
              _prefill = notice.entry.origin;
              app.sessions.dismissSignedOut();
              app.addingAccount.value = true;
            },
            onDismiss: active == null ? null : app.sessions.dismissSignedOut,
          );
        }
        if (active == null || adding) {
          _showing('auth');
          return AuthFlow(
            key: ValueKey('auth-$_prefill'),
            controller: _authController(),
            recentServers: app.prefs.recentServers,
            defaultServer: _prefill ?? (app.prefs.recentServers.firstOrNull ?? app.defaultServerUrl),
            openExternal: widget.openExternal,
            onCancel: active == null
                ? null
                : () {
                    app.addingAccount.value = false;
                    _dropAuth();
                  },
          );
        }
        _showing('session:${active.accountKey}');
        _dropAuth();
        return SessionScope(
          key: ValueKey(active.accountKey),
          session: active,
          child: const GateStack(child: AppShell()),
        );
      },
    );
  }
}

/// The session's full-screen gates (terms A11, welcome A15: TRUST registers them) over the shell, first active one.
class GateStack extends StatelessWidget {
  const GateStack({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final gates = SessionScope.of(context).registries.appGates.gates;
    if (gates.isEmpty) return child;
    return ListenableBuilder(
      listenable: Listenable.merge([for (final g in gates) g.active]),
      builder: (context, _) {
        final g = gates.where((g) => g.active.value).firstOrNull;
        return Stack(
          children: [
            Positioned.fill(
              child: ExcludeFocus(excluding: g != null, child: child),
            ),
            if (g != null) Positioned.fill(key: ValueKey('gate-${g.id}'), child: g.builder(context)),
          ],
        );
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.bg,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FlameMark(size: 48, color: t.accent),
            const SizedBox(height: 14),
            Text('Lighting the fire…', style: CindrlyText(t).body.copyWith(color: t.text2)),
          ],
        ),
      ),
    );
  }
}
