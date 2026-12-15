// The shells (M4 spec §3): breakpoints, the desktop islands, the tablet's floating member panel, the phone's tabs
// and stack, overlays and Settings, the account switcher (A10), signed out (A12), the connection banner (A14), the
// title bar and the app gates, with their goldens.
import 'package:cindrly/app/accounts/account_registry.dart';
import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/accounts/session_manager.dart';
import 'package:cindrly/app/cindrly_app.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/app/shell/connection_banner.dart';
import 'package:cindrly/app/platform/window.dart' show WindowState;
import 'package:cindrly/app/shell/shells.dart';
import 'package:cindrly/features/settings/settings_view.dart' show SettingsView;
import 'package:cindrly/ui/layout/form_factor.dart';
import 'package:cindrly/ui/widgets/title_bar.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/golden.dart';
import '../support/harness.dart';

Future<(TestWorld, AppSession)> pumpShell(
  WidgetTester tester, {
  Brightness brightness = Brightness.dark,
  bool titleBar = false,
  NavLocation? at,
  Future<void> Function(TestWorld w)? extra,
}) async {
  final world = TestWorld.create();
  late AppSession s;
  await tester.runAsync(() async {
    s = await world.addAccount();
    await extra?.call(world);
    await world.services.prefs.setThemeMode(brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light);
  });
  if (at != null) s.nav.go(at);
  await tester.pumpWidget(
    CindrlyApp(services: world.services, start: false, ownTitleBar: titleBar, openExternal: (_) async {}),
  );
  await tester.pumpAndSettle();
  addTearDown(() => tester.runAsync(world.dispose));
  return (world, s);
}

Finder caption(String label) =>
    find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label && w.properties.button == true);

void main() {
  group('breakpoints (§3.1)', () {
    test('the edges', () {
      FormFactor f(double w, double h, [TargetPlatform p = TargetPlatform.macOS]) => FormFactor.forSize(Size(w, h), p);
      expect(f(760, 900), FormFactor.phone);
      expect(f(761, 900), FormFactor.tablet);
      expect(f(1240, 900), FormFactor.tablet);
      expect(f(1241, 900), FormFactor.desktop);
      expect(f(844, 390, TargetPlatform.iOS), FormFactor.phone);
      expect(f(844, 390, TargetPlatform.android), FormFactor.phone);
      expect(f(844, 390), FormFactor.tablet, reason: 'a short desktop window is not a phone');
      expect(f(1300, 500, TargetPlatform.android), FormFactor.phone);
    });

    for (final (w, h, kind) in [
      (760.0, 800.0, PhoneShell),
      (761.0, 800.0, TabletShell),
      (1241.0, 800.0, DesktopShell),
    ]) {
      testWidgets('a ${w.toInt()} px window gets the ${kind.toString()}', (tester) async {
        useWindow(tester, Size(w, h));
        await pumpShell(tester);
        expect(find.byType(kind), findsOneWidget);
      });
    }
  });

  group('desktop', () {
    testWidgets('four islands; members only where they mean something, toggled and remembered', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (world, s) = await pumpShell(tester);
      expect(find.byKey(const Key('island-rail')), findsOneWidget);
      expect(find.byKey(const Key('island-sidebar')), findsOneWidget);
      expect(find.byKey(const Key('island-main')), findsOneWidget);
      expect(find.byKey(const Key('island-members')), findsNothing);
      s.nav.go(const ChannelLocation('s1', 'c1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('island-members')), findsOneWidget);
      ShellScope.of(tester.element(find.byType(DesktopShell))).toggleMembers();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('island-members')), findsNothing);
      expect(world.services.prefs.membersPanel, isFalse);
    });

    testWidgets('the rail’s home tile goes home', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpShell(tester, at: const ServerHomeLocation('s1'));
      await tester.tap(find.byKey(const Key('rail-home')));
      await tester.pumpAndSettle();
      expect(s.nav.location.value, const HomeLocation());
    });

    testWidgets('packages’ panes replace the placeholders', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpShell(tester);
      s.registries.panes.main((l) => l is HomeLocation, (c, l) => const Text('LISTS home'));
      s.registries.panes.sidebar((c, l) => const Text('LISTS sidebar'));
      s.nav.go(const FriendsLocation());
      await tester.pumpAndSettle();
      s.nav.go(const HomeLocation());
      await tester.pumpAndSettle();
      expect(find.text('LISTS home'), findsOneWidget);
      expect(find.text('LISTS sidebar'), findsOneWidget);
    });
  });

  group('tablet', () {
    testWidgets('the member panel floats over the conversation and the scrim closes it', (tester) async {
      useWindow(tester, TestFF.tablet.size);
      await pumpShell(tester, at: const ChannelLocation('s1', 'c1'));
      expect(find.byKey(const Key('members-float')), findsNothing, reason: 'closed at start on tablets');
      ShellScope.of(tester.element(find.byType(TabletShell))).toggleMembers();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('members-float')), findsOneWidget);
      await tester.tapAt(const Offset(500, 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('members-float')), findsNothing);
    });

    testWidgets('761–900 px: the panel takes the conversation’s place with Back', (tester) async {
      useWindow(tester, const Size(850, 760));
      await pumpShell(tester, at: const ChannelLocation('s1', 'c1'));
      ShellScope.of(tester.element(find.byType(TabletShell))).toggleMembers();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('members-full')), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Back').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('members-full')), findsNothing);
    });
  });

  group('phone', () {
    testWidgets('tabs on list pages; a conversation is pushed over them and Back pops it', (tester) async {
      useWindow(tester, TestFF.phone.size);
      final (_, s) = await pumpShell(tester);
      expect(find.byKey(const Key('tab-bar')), findsOneWidget);
      await tester.tap(find.text('You'));
      await tester.pumpAndSettle();
      expect(find.byType(YouPage), findsOneWidget);
      expect(find.text('robin · ember.example'), findsWidgets);
      s.nav.go(const DmLocation('d1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tab-bar')), findsNothing);
      s.nav.back();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tab-bar')), findsOneWidget);
    });

    testWidgets('Back is a swipe from the left edge only; a swipe left opens the members', (tester) async {
      useWindow(tester, TestFF.phone.size);
      final (_, s) = await pumpShell(tester);
      s.nav.go(const ChannelLocation('s1', 'c1'));
      await tester.pumpAndSettle();
      await tester.flingFrom(const Offset(200, 400), const Offset(150, 0), 1500);
      await tester.pumpAndSettle();
      expect(s.nav.location.value, const ChannelLocation('s1', 'c1'), reason: 'a right swipe mid-screen is not Back');
      await tester.flingFrom(const Offset(300, 400), const Offset(-200, 0), 1500);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('members-page')), findsOneWidget);
      ShellScope.of(tester.element(find.byType(PhoneShell))).toggleMembers(false);
      await tester.pumpAndSettle();
      await tester.flingFrom(const Offset(8, 400), const Offset(200, 0), 1500);
      await tester.pumpAndSettle();
      expect(s.nav.location.value, isNot(const ChannelLocation('s1', 'c1')), reason: 'from the edge it is Back');
    });

    testWidgets('the Notifications tab is the inbox location', (tester) async {
      useWindow(tester, TestFF.phone.size);
      final (_, s) = await pumpShell(tester);
      await tester.tap(find.text('Notifications'));
      await tester.pumpAndSettle();
      expect(s.nav.location.value, const InboxLocation());
      expect(find.text('Mentions and replies will show up here.'), findsOneWidget);
    });
  });

  group('overlays and Settings', () {
    testWidgets('Ctrl+, opens Settings, sections switch, Escape closes', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (world, s) = await pumpShell(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, [const SettingsLocation()]);
      for (final t in [
        'My account',
        'My profile',
        'Appearance',
        'Notifications',
        'Privacy & safety',
        'Accounts',
        'About',
      ]) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      await tester.tap(find.byKey(const Key('settings-appearance')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(world.services.prefs.themeMode, ThemeMode.light);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, isEmpty);
    });

    testWidgets('an open overlay keeps Tab and screen readers inside it; the shell comes back when it closes', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpShell(tester);
      s.nav.go(const ChannelLocation('s1', 'c1'));
      await tester.pumpAndSettle();
      expect(semanticButtons(tester).buttons, contains('Home'));
      s.nav.openOverlay(const SettingsLocation());
      await tester.pumpAndSettle();
      final shown = semanticButtons(tester).buttons;
      expect(shown, isNot(contains('Home')), reason: 'the rail under the dialog is not read out');
      expect(shown, isNotEmpty);
      final dialog = find.byType(SettingsView);
      for (var i = 0; i < 25; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final ctx = FocusManager.instance.primaryFocus?.context;
        expect(ctx, isNotNull);
        expect(
          find.descendant(of: dialog, matching: find.byElementPredicate((e) => e == ctx)).evaluate().isNotEmpty ||
              ctx!.findAncestorWidgetOfExactType<SettingsView>() != null,
          isTrue,
          reason: 'Tab $i stays in Settings',
        );
      }
      s.nav.closeOverlay(const SettingsLocation());
      await tester.pumpAndSettle();
      expect(semanticButtons(tester).buttons, contains('Home'));
      handle.dispose();
    });

    testWidgets('the gear in the user panel opens Settings; About shows versions and Diagnostics', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpShell(tester);
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-about')));
      await tester.pumpAndSettle();
      expect(find.text('cindrly-core 0.4.0 (test)'), findsOneWidget);
      expect(find.text('ember.example · 7.4.0'), findsOneWidget);
      expect(find.byKey(const Key('diagnostics')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-close')));
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, isEmpty);
    });

    testWidgets('phone: Settings is a list, then a section page with Back', (tester) async {
      useWindow(tester, TestFF.phone.size);
      final (_, s) = await pumpShell(tester);
      s.nav.openOverlay(const SettingsLocation());
      await tester.pumpAndSettle();
      expect(find.text('Desktop'), findsNothing, reason: 'desktop-only section');
      await tester.tap(find.byKey(const Key('settings-appearance')));
      await tester.pumpAndSettle();
      expect(find.text('Theme'.toUpperCase()), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-myAccount')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-back')));
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, isEmpty);
    });

    testWidgets('phone: one system Back press takes one step (section → list → closed; top overlay only)', (
      tester,
    ) async {
      useWindow(tester, TestFF.phone.size);
      final (_, s) = await pumpShell(tester);
      s.nav.openOverlay(const SettingsLocation());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-appearance')));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, [const SettingsLocation()], reason: 'Settings is still open');
      expect(find.byKey(const Key('settings-myAccount')), findsOneWidget, reason: 'back on the section list');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, isEmpty);
      // Two overlays (a profile, then its safety number): Back closes only the top one.
      s.nav.go(const DmLocation('d1'));
      s.nav.openOverlay(const ProfileLocation('u2'));
      s.nav.openOverlay(const SafetyLocation('u2'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, [const ProfileLocation('u2')]);
      expect(s.nav.location.value, const DmLocation('d1'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, isEmpty);
      expect(s.nav.location.value, const DmLocation('d1'), reason: 'the conversation stays');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(s.nav.location.value, isNot(const DmLocation('d1')));
    });

    testWidgets('an overlay no package registered says it isn’t available yet', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpShell(tester);
      s.nav.openOverlay(const ProfileLocation('u2'));
      await tester.pumpAndSettle();
      expect(find.text('This isn’t available in this version yet.'), findsOneWidget);
      s.registries.routes.register<ProfileLocation>((c, l) => Text('profile ${l.userId}'));
      s.nav.back();
      s.nav.openOverlay(const ProfileLocation('u2'));
      await tester.pumpAndSettle();
      expect(find.text('profile u2'), findsOneWidget);
    });

    testWidgets('Linux: "Use the system title bar" goes to the runner', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (world, s) = await pumpShell(tester);
      s.nav.openOverlay(const SettingsLocation(SettingsSection.desktop));
      await tester.pumpAndSettle();
      expect(find.text('Coming in a later update'), findsWidgets);
      await tester.tap(find.byKey(const Key('system-title-bar')));
      await tester.pumpAndSettle();
      expect(world.window.calls, contains('setSystemTitleBar(true)'));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  group('A10 accounts', () {
    testWidgets('the user panel opens the switcher; switching changes the active account', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (world, first) = await pumpShell(
        tester,
        extra: (w) async {
          await w.addAccount(
            username: 'wren',
            userId: 'u_wren',
            origin: 'https://cove.example:443',
            displayName: 'Wren',
            active: false,
          );
        },
      );
      final second = world.services.registry.accounts.firstWhere((a) => a.username == 'wren');
      world.services.sessions.unread.value = {second.accountKey: true};
      await tester.tap(find.byKey(const Key('user-panel')));
      await tester.pumpAndSettle();
      expect(find.text('Wren'), findsOneWidget);
      expect(find.text('wren · cove.example'), findsOneWidget);
      expect(find.byKey(const Key('unread-dot')), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Wren'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(world.services.registry.activeKey, second.accountKey);
      expect(first.accountKey, isNot(second.accountKey));
    });

    testWidgets('"Add account" shows the account screens with Cancel back to the app', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (world, _) = await pumpShell(tester);
      await tester.tap(find.byKey(const Key('user-panel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-account')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a server'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(world.services.addingAccount.value, isFalse);
      expect(find.byType(DesktopShell), findsOneWidget);
    });

    testWidgets('signing out of the last account leaves no dialog over the account screens', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (world, _) = await pumpShell(tester);
      await tester.tap(find.byKey(const Key('user-panel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sign out of Robin'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out').last);
      for (var i = 0; i < 200 && world.services.registry.accounts.isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(world.services.sessions.active, isNull);
      expect(find.text('Choose a server'), findsOneWidget);
      expect(Navigator.of(tester.element(find.text('Choose a server'))).canPop(), isFalse);
      expect(find.text('Accounts'), findsNothing);
    });

    test('at most five accounts', () async {
      final r = AccountRegistry(null);
      for (var i = 0; i < maxAccounts; i++) {
        await r.put(AccountEntry(accountKey: 'k$i', origin: 'https://e.example:443', userId: 'u$i', username: 'n$i'));
      }
      expect(r.full, isTrue);
    });
  });

  group('A12 signed out', () {
    testWidgets('says why in the web’s words and offers to sign in again on that server', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final world = TestWorld.create();
      await tester.pumpWidget(CindrlyApp(services: world.services, start: false, ownTitleBar: false));
      await tester.pumpAndSettle();
      world.services.sessions.signedOut.value = const SignedOutNotice(
        AccountEntry(accountKey: 'k', origin: 'https://ember.example:443', userId: 'u', username: 'robin'),
        'revoked',
      );
      await tester.pumpAndSettle();
      expect(find.text('This device was signed out from another device. Sign in again.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sign-in-again')));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byKey(const Key('server-field')));
      expect(field.controller!.text, 'https://ember.example:443');
    });
  });

  group('toasts', () {
    testWidgets('a toast inside the whole app shows its Dismiss tooltip and closes', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final world = TestWorld.create();
      await tester.pumpWidget(CindrlyApp(services: world.services, start: false, ownTitleBar: false));
      await tester.pumpAndSettle();
      world.services.toaster.show('Invite link copied.');
      await tester.pump();
      expect(find.text('Invite link copied.'), findsOneWidget);
      final close = find.byTooltip('Dismiss');
      await tester.longPress(close);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.text('Invite link copied.'), findsNothing);
      await tester.pump(const Duration(seconds: 5)); // the toast's own timer
    });
  });

  group('A14 connection', () {
    testWidgets('the pill waits 1.5 s; maintenance shows at once', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (_, s) = await pumpShell(tester);
      s.debugSetConnection(ConnectionStatus.reconnecting);
      await tester.pump(const Duration(milliseconds: 1000));
      expect(find.text('Reconnecting…'), findsNothing);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Reconnecting…'), findsOneWidget);
      s.debugSetConnection(ConnectionStatus.online);
      await tester.pump();
      expect(find.byKey(const Key('connection-banner')), findsNothing);
      s.debugSetConnection(ConnectionStatus.restarting);
      await tester.pump();
      expect(find.text('The server is restarting…'), findsOneWidget);
    });
  });

  group('title bar (Windows, Linux)', () {
    testWidgets('every labelled button can be activated by assistive technology (a tap action)', (tester) async {
      final handle = tester.ensureSemantics();
      useWindow(tester, TestFF.desktop.size);
      final (world, s) = await pumpShell(tester, titleBar: true);
      s.nav.go(const ChannelLocation('s1', 'c1'));
      await tester.pumpAndSettle();
      final (:buttons, :missing) = semanticButtons(tester);
      expect(buttons, containsAll(['Cindrly menu', 'Minimize', 'Maximize', 'Close', 'Home', 'Settings']));
      expect(missing, isEmpty);
      // TalkBack / UIA Invoke on a caption button reaches the runner.
      tester.semantics.tap(find.semantics.byLabel('Minimize'));
      expect(world.window.calls, ['minimize']);
      handle.dispose();
    });

    testWidgets('fullscreen hides our title bar; leaving it brings the bar back', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (world, _) = await pumpShell(tester, titleBar: true);
      expect(find.byType(TitleBar), findsOneWidget);
      world.window.setState(const WindowState(fullscreen: true));
      await tester.pumpAndSettle();
      expect(find.byType(TitleBar), findsNothing);
      world.window.setState(const WindowState());
      await tester.pumpAndSettle();
      expect(find.byType(TitleBar), findsOneWidget);
    });

    testWidgets('caption buttons call the runner; the menu opens Settings', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final (world, s) = await pumpShell(tester, titleBar: true);
      expect(find.byType(TitleBar), findsOneWidget);
      await tester.tap(caption('Minimize'));
      await tester.tap(caption('Maximize'));
      await tester.tap(caption('Close'));
      expect(world.window.calls, ['minimize', 'toggleMaximize', 'close']);
      await tester.tap(find.byKey(const ValueKey('titlebar-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(s.nav.overlays.value, [const SettingsLocation()]);
    });
  });

  group('gates', () {
    testWidgets('the first active gate covers the shell until it lets go', (tester) async {
      useWindow(tester, TestFF.desktop.size);
      final terms = ValueNotifier(true);
      await pumpShell(
        tester,
        extra: (w) async {
          final s = w.services.sessions.active!;
          s.registries.appGates.register(
            AppGate(
              id: 'terms',
              order: 10,
              active: terms,
              builder: (_) => const Material(child: Text('TERMS')),
            ),
          );
        },
      );
      expect(find.text('TERMS'), findsOneWidget);
      terms.value = false;
      await tester.pumpAndSettle();
      expect(find.text('TERMS'), findsNothing);
    });
  });

  // ------------------------------------------------------------------------------------------------- goldens

  goldenMatrix('shell-home', (tester, c) async {
    await pumpShell(tester, brightness: c.brightness);
  });

  goldenMatrix('shell-channel', (tester, c) async {
    await pumpShell(tester, brightness: c.brightness, at: const ChannelLocation('s1', 'c1'));
    if (c.ff != TestFF.desktop) {
      ShellScope.of(tester.element(find.byType(ConnectionBanner).first)).toggleMembers(true);
      await tester.pumpAndSettle();
    }
  }, textScaleVariant: false);

  goldenMatrix('settings-appearance', (tester, c) async {
    final (_, s) = await pumpShell(tester, brightness: c.brightness);
    s.nav.openOverlay(const SettingsLocation(SettingsSection.appearance));
    await tester.pumpAndSettle();
  });

  goldenMatrix('settings-about', (tester, c) async {
    final (_, s) = await pumpShell(tester, brightness: c.brightness);
    s.nav.openOverlay(const SettingsLocation(SettingsSection.about));
    await tester.pumpAndSettle();
  }, textScaleVariant: false);

  goldenMatrix('A10', (tester, c) async {
    final (world, _) = await pumpShell(
      tester,
      brightness: c.brightness,
      extra: (w) async {
        await w.addAccount(
          username: 'wren',
          userId: 'u_wren',
          origin: 'https://cove.example:443',
          displayName: 'Wren',
          active: false,
        );
      },
    );
    final wren = world.services.registry.accounts.firstWhere((a) => a.username == 'wren');
    world.services.sessions.unread.value = {wren.accountKey: true};
    if (c.ff == TestFF.phone) {
      await tester.tap(find.text('You'));
    } else {
      await tester.tap(find.byKey(const Key('user-panel')));
    }
    await tester.pumpAndSettle();
  });

  goldenMatrix('A12', (tester, c) async {
    final world = TestWorld.create();
    await world.services.prefs.setThemeMode(c.brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light);
    await tester.pumpWidget(CindrlyApp(services: world.services, start: false, ownTitleBar: false));
    world.services.sessions.signedOut.value = const SignedOutNotice(
      AccountEntry(accountKey: 'k', origin: 'https://ember.example:443', userId: 'u', username: 'robin'),
      'password_changed',
    );
    await tester.pumpAndSettle();
  }, textScaleVariant: false);

  goldenMatrix('A14', (tester, c) async {
    final (_, s) = await pumpShell(tester, brightness: c.brightness);
    s.debugSetConfig(const ServerConfig({'name': 'Ember Hall', 'maintenance': 'Back soon'}));
    s.debugSetConnection(ConnectionStatus.maintenance);
    await tester.pumpAndSettle();
  }, textScaleVariant: false);

  goldenMatrix(
    'titlebar',
    (tester, c) async {
      await pumpShell(tester, brightness: c.brightness, titleBar: true);
    },
    formFactors: const [TestFF.desktop],
    textScaleVariant: false,
  );
}
