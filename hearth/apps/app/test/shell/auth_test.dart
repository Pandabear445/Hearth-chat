// The account screens A1–A7 and A9 (M4 spec §2.1) on a scripted backend: what each shows, the web client's error
// sentences, the two-factor retry, the certificate screens, and their goldens.
import 'dart:async';

import 'package:cindrly/app/cindrly_app.dart';
import 'package:cindrly/app/contracts/session.dart';
import 'package:cindrly/core/account/account.dart';
import 'package:cindrly/core/api/api_error.dart';
import 'package:cindrly/core/net/pinning.dart';
import 'package:cindrly/features/auth/auth_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_auth.dart';
import '../support/golden.dart';
import '../support/harness.dart';

const pinA = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';
const pinB = '0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c4b5a69788796a5b4c3d2e1f0';

Future<(TestWorld, FakeAuthBackend)> pumpAuth(
  WidgetTester tester, {
  Brightness brightness = Brightness.dark,
  FakeAuthBackend? backend,
  List<String> recent = const [],
  String defaultServer = '',
}) async {
  final world = TestWorld.create(defaultServer: defaultServer);
  final b = backend ?? FakeAuthBackend();
  await world.services.prefs.setThemeMode(brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light);
  for (final r in recent.reversed) {
    await world.services.prefs.addRecentServer(r);
  }
  await tester.pumpWidget(
    CindrlyApp(services: world.services, authBackend: b, start: false, ownTitleBar: false, openExternal: (_) async {}),
  );
  await tester.pumpAndSettle();
  addTearDown(world.dispose);
  return (world, b);
}

Future<void> toSignIn(WidgetTester tester, [String server = 'ember.example']) async {
  await tester.enterText(find.byKey(const Key('server-field')), server);
  await tester.tap(find.byKey(const Key('server-continue')));
  await tester.pumpAndSettle();
}

Future<void> typeLogin(WidgetTester tester, String user, String pw) async {
  await tester.enterText(find.byKey(const Key('username')), user);
  await tester.enterText(find.byKey(const Key('password')), pw);
  await tester.tap(find.byKey(const Key('login')));
  await tester.pumpAndSettle();
}

String? formError(WidgetTester tester) {
  final f = find.byKey(const Key('form-error'));
  if (f.evaluate().isNotEmpty) return tester.widget<Text>(f).data;
  // Field errors render as the TextField's errorText.
  final e = find.byWidgetPredicate((w) => w is TextField && w.decoration?.errorText != null);
  return e.evaluate().isEmpty ? null : (tester.widget<TextField>(e.first).decoration!.errorText);
}

void main() {
  group('A1 server picker', () {
    testWidgets('asks for an address and refuses plain http to another machine', (tester) async {
      final (_, b) = await pumpAuth(tester);
      expect(find.text('Choose a server'), findsOneWidget);
      await tester.tap(find.byKey(const Key('server-continue')));
      await tester.pumpAndSettle();
      expect(formError(tester), 'Enter the server’s address, like chat.example.com.');
      await toSignIn(tester, 'http://chat.example.com');
      expect(formError(tester), 'Use https:// for this server. Plain http only works for this computer.');
      expect(b.probed, isEmpty);
    });

    testWidgets('adds https://, shows the server name and goes to sign-in', (tester) async {
      final (_, b) = await pumpAuth(tester);
      await toSignIn(tester, 'ember.example');
      expect(b.probed.single.toString(), 'https://ember.example');
      expect(find.text('Ember Hall'), findsOneWidget);
      expect(find.text('A warm place to talk.'), findsOneWidget);
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('plain http to this machine is fine', (tester) async {
      final (_, b) = await pumpAuth(tester);
      await toSignIn(tester, 'http://127.0.0.1:47123');
      expect(b.probed.single.toString(), 'http://127.0.0.1:47123');
    });

    testWidgets('an unreachable server says so in plain words', (tester) async {
      final b = FakeAuthBackend()..probeError = ApiError(0, 'Could not reach the server.', code: 'network');
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      expect(formError(tester), 'Couldn’t reach the server. Check your connection and try again.');
    });

    testWidgets('recent servers are one tap away', (tester) async {
      final (_, b) = await pumpAuth(tester, recent: ['https://ember.example']);
      await tester.tap(find.text('ember.example'));
      await tester.pumpAndSettle();
      expect(b.probed.single.host, 'ember.example');
    });
  });

  group('A2/A3 certificates', () {
    testWidgets('A2 shows 16 groups of the SPKI hash and pins it on "Trust this server"', (tester) async {
      final b = FakeAuthBackend()
        ..probeError = const CertificateProblem(origin: 'https://ember.example:443', presented: pinA);
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      expect(find.text('Check this server’s certificate'), findsOneWidget);
      final groups = find.descendant(of: find.byKey(const Key('cert-fingerprint')), matching: find.byType(Text));
      expect(groups, findsNWidgets(16));
      expect(tester.widget<Text>(groups.first).data, 'A1B2');
      await tester.tap(find.byKey(const Key('trust-cert')));
      await tester.pumpAndSettle();
      expect(b.trusted.single.presented, pinA);
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('A2 Cancel goes back to the picker without pinning', (tester) async {
      final b = FakeAuthBackend()
        ..probeError = const CertificateProblem(origin: 'https://ember.example:443', presented: pinA);
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await tester.tap(find.byKey(const Key('cert-cancel')));
      await tester.pumpAndSettle();
      expect(b.trusted, isEmpty);
      expect(find.text('Choose a server'), findsOneWidget);
    });

    testWidgets('A3 names both fingerprints and offers no way to continue', (tester) async {
      final b = FakeAuthBackend()
        ..probeError = const CertificateProblem(origin: 'https://ember.example:443', presented: pinB, pinned: pinA);
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      expect(find.text('This server’s certificate changed'), findsOneWidget);
      expect(find.byKey(const Key('cert-pinned')), findsOneWidget);
      expect(find.byKey(const Key('cert-presented')), findsOneWidget);
      expect(find.byKey(const Key('trust-cert')), findsNothing);
      expect(find.text('Trust this server'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('cert-other-server')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cert-other-server')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a server'), findsOneWidget);
      expect(b.trusted, isEmpty);
    });
  });

  group('A4 sign in', () {
    testWidgets('asks for the username and password in the web’s words', (tester) async {
      await pumpAuth(tester);
      await toSignIn(tester);
      await typeLogin(tester, '', '');
      expect(formError(tester), 'Enter your username.');
      await typeLogin(tester, 'robin', '');
      expect(formError(tester), 'Enter your password.');
    });

    testWidgets('a wrong password shows the server’s message under the password', (tester) async {
      final b = FakeAuthBackend()
        ..onLogin = (a, u, p, {totp, backupCode, onStep}) async {
          onStep?.call(SignInStep.keys);
          throw ApiError(401, 'Wrong username or password.', code: 'bad_password', authRoute: true);
        };
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await typeLogin(tester, 'robin', 'not it');
      expect(formError(tester), 'Wrong username or password.');
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('signs in, completes and leaves the account screens', (tester) async {
      final (world, b) = await pumpAuth(tester);
      await toSignIn(tester);
      await typeLogin(tester, 'robin', 'correct horse');
      final a = b.attempts.single;
      expect(a.calls, ['login robin', 'complete']);
      expect(a.completed, isTrue);
      expect(world.services.prefs.recentServers, ['https://ember.example']);
    });

    testWidgets('A9: a device that signed in before says it will be remembered', (tester) async {
      final b = FakeAuthBackend()..knownUsers.add('robin');
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await tester.enterText(find.byKey(const Key('username')), 'robin');
      await tester.tap(find.byKey(const Key('password')));
      await tester.pumpAndSettle();
      expect(find.text('This device will be remembered'), findsOneWidget);
    });

    testWidgets('the robot check shows a progress line while it runs', (tester) async {
      final gate = Completer<void>();
      final b = FakeAuthBackend()
        ..onLogin = (a, u, p, {totp, backupCode, onStep}) async {
          a.robot.value = true;
          await gate.future;
          a.robot.value = false;
        };
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await tester.enterText(find.byKey(const Key('username')), 'robin');
      await tester.enterText(find.byKey(const Key('password')), 'pw123456');
      await tester.tap(find.byKey(const Key('login')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Checking you’re not a robot…'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Checking you’re not a robot…'), findsNothing);
    });

    testWidgets('registration closed hides "Create an account"', (tester) async {
      final b = FakeAuthBackend()..config = closedConfig;
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      expect(find.byKey(const Key('to-register')), findsNothing);
    });
  });

  group('A5 two-factor', () {
    FakeAuthBackend twoFactor() => FakeAuthBackend()
      ..onLogin = (a, u, p, {totp, backupCode, onStep}) async {
        onStep?.call(SignInStep.keys);
        if (totp == null && backupCode == null) {
          throw ApiError(401, 'Enter your two-factor code.', code: 'need_2fa', authRoute: true);
        }
        if (totp == '000000') throw ApiError(401, 'That code isn’t right.', code: 'bad_2fa', authRoute: true);
      };

    testWidgets('need_2fa asks for the code and re-sends the kept password once', (tester) async {
      final b = twoFactor();
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await typeLogin(tester, 'robin', 'pw123456');
      expect(find.text('Two-factor sign-in'), findsOneWidget);
      expect(find.text('Two-factor code'), findsOneWidget);
      expect(formError(tester), isNull);
      await tester.enterText(find.byKey(const Key('totp')), '000000');
      await tester.tap(find.byKey(const Key('totp-submit')));
      await tester.pumpAndSettle();
      expect(formError(tester), 'That code isn’t right.');
      await tester.enterText(find.byKey(const Key('totp')), '123456');
      await tester.tap(find.byKey(const Key('totp-submit')));
      await tester.pumpAndSettle();
      expect(b.attempts.single.calls, [
        'login robin',
        'login robin totp=000000',
        'login robin totp=123456',
        'complete',
      ]);
    });

    testWidgets('"Use a backup code instead" switches the field', (tester) async {
      final b = twoFactor();
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await typeLogin(tester, 'robin', 'pw123456');
      await tester.tap(find.byKey(const Key('totp-switch')));
      await tester.pumpAndSettle();
      expect(find.text('Backup code'), findsOneWidget);
      expect(find.text('Use the code from my app'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('totp')), 'abcd-efgh');
      await tester.tap(find.byKey(const Key('totp-submit')));
      await tester.pumpAndSettle();
      expect(b.attempts.single.calls.last, 'complete');
      expect(b.attempts.single.calls, contains('login robin backup=abcd-efgh'));
    });
  });

  group('A6 create account', () {
    Future<void> fill(
      WidgetTester tester, {
      String user = 'robin',
      String pw = 'pw123456',
      String? confirm,
      bool tos = true,
    }) async {
      await tester.enterText(find.byKey(const Key('username')), user);
      await tester.enterText(find.byKey(const Key('password')), pw);
      await tester.enterText(find.byKey(const Key('confirm')), confirm ?? pw);
      final box = tester.widget<Checkbox>(find.byKey(const Key('tos')));
      if ((box.value ?? false) != tos) {
        await tester.ensureVisible(find.byKey(const Key('tos')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tos')));
      }
      await tester.ensureVisible(find.byKey(const Key('register')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('register')));
      await tester.pumpAndSettle();
    }

    testWidgets('checks the form in the web’s order and words', (tester) async {
      final (_, b) = await pumpAuth(tester);
      await toSignIn(tester);
      await tester.tap(find.byKey(const Key('to-register')));
      await tester.pumpAndSettle();
      expect(find.text('Create your account'), findsOneWidget);
      await fill(tester, user: '');
      expect(formError(tester), 'Choose a username.');
      await fill(tester, user: 'ro bin');
      expect(formError(tester), 'Usernames can only use letters, numbers, _ and . (no spaces).');
      await fill(tester, user: 'r');
      expect(formError(tester), 'Usernames need at least 2 characters.');
      await fill(tester, pw: 'short');
      expect(formError(tester), 'Use at least 8 characters for your password.');
      await fill(tester, confirm: 'pw1234567');
      expect(formError(tester), 'The passwords do not match.');
      await fill(tester, tos: false);
      expect(formError(tester), 'Tick the box to agree to the Terms of Service.');
      expect(b.attempts, isEmpty);
      await fill(tester);
      expect(b.attempts.single.calls, ['register robin code=', 'complete']);
    });

    testWidgets('a server that needs a code asks for it', (tester) async {
      final b = FakeAuthBackend()..config = codeConfig;
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await tester.tap(find.byKey(const Key('to-register')));
      await tester.pumpAndSettle();
      expect(find.text('Registration code'), findsOneWidget);
      await fill(tester);
      expect(formError(tester), 'Enter the registration code from whoever runs this server.');
      await tester.enterText(find.byKey(const Key('reg-code')), ' ABC123 ');
      await tester.ensureVisible(find.byKey(const Key('register')));
      await tester.tap(find.byKey(const Key('register')));
      await tester.pumpAndSettle();
      expect(b.attempts.single.calls.first, 'register robin code=ABC123');
    });
  });

  group('A7 set-up progress', () {
    testWidgets('shows each step and offers Try again / Sign out when set-up fails', (tester) async {
      final hold = Completer<void>();
      final b = FakeAuthBackend()
        ..onLogin = (a, u, p, {totp, backupCode, onStep}) async {
          onStep?.call(SignInStep.keys);
          onStep?.call(SignInStep.upgrade);
          await hold.future;
          throw ApiError(500, 'boom', code: 'server');
        };
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await tester.enterText(find.byKey(const Key('username')), 'robin');
      await tester.enterText(find.byKey(const Key('password')), 'pw123456');
      await tester.tap(find.byKey(const Key('login')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Upgrading your account’s security…'), findsOneWidget);
      hold.complete();
      await tester.pumpAndSettle();
      expect(find.text('Setting up didn’t finish'), findsOneWidget);
      expect(formError(tester), 'The server had a problem. Try again in a moment.');
      await tester.tap(find.byKey(const Key('setup-retry')));
      await tester.pumpAndSettle();
      expect(b.attempts.single.abandoned, isTrue);
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('the password fields are cleared once set-up starts', (tester) async {
      final b = FakeAuthBackend()..holdComplete = Completer<void>();
      await pumpAuth(tester, backend: b);
      await toSignIn(tester);
      await tester.enterText(find.byKey(const Key('username')), 'robin');
      await tester.enterText(find.byKey(const Key('password')), 'secret-pass');
      await tester.tap(find.byKey(const Key('login')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Loading your conversations…'), findsOneWidget);
      expect(find.text('secret-pass'), findsNothing);
      b.holdComplete!.complete();
      await tester.pumpAndSettle();
    });
  });

  test('the screen closing while the session opens (complete) does not abandon the signed-in attempt', () async {
    final b = FakeAuthBackend()..holdComplete = Completer<void>();
    final c = AuthController(b);
    await c.chooseServer('https://ember.example');
    final signIn = c.login('robin', 'secret-pass');
    for (var i = 0; i < 20 && !(b.attempts.firstOrNull?.calls.contains('complete') ?? false); i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(b.attempts.single.calls, contains('complete'));
    c.dispose(); // the shell replaced the auth screen: the session already notified
    b.holdComplete!.complete();
    await signIn;
    expect(b.attempts.single.abandoned, isFalse);
    expect(b.attempts.single.completed, isTrue);
  });

  test('parseServer', () {
    expect(AuthController.parseServer('chat.example.com/path?x').toString(), 'https://chat.example.com');
    expect(AuthController.parseServer('https://chat.example.com:8443/').toString(), 'https://chat.example.com:8443');
    expect(AuthController.parseServer('ftp://x'), isNull);
    expect(AuthController.parseServer('  '), isNull);
  });

  // ------------------------------------------------------------------------------------------------- goldens

  goldenMatrix('A1', (tester, c) async {
    await pumpAuth(tester, brightness: c.brightness, recent: ['https://ember.example', 'https://chat.hearth.dev']);
  });

  goldenMatrix('A2', (tester, c) async {
    final b = FakeAuthBackend()
      ..probeError = const CertificateProblem(origin: 'https://ember.example:443', presented: pinA);
    await pumpAuth(tester, brightness: c.brightness, backend: b);
    await toSignIn(tester);
  }, textScaleVariant: false);

  goldenMatrix('A3', (tester, c) async {
    final b = FakeAuthBackend()
      ..probeError = const CertificateProblem(origin: 'https://ember.example:443', presented: pinB, pinned: pinA);
    await pumpAuth(tester, brightness: c.brightness, backend: b);
    await toSignIn(tester);
  }, textScaleVariant: false);

  goldenMatrix('A4', (tester, c) async {
    final b = FakeAuthBackend()..knownUsers.add('robin');
    await pumpAuth(tester, brightness: c.brightness, backend: b);
    await toSignIn(tester);
    await tester.enterText(find.byKey(const Key('username')), 'robin');
    await tester.tap(find.byKey(const Key('password')));
    await tester.pumpAndSettle();
  });

  goldenMatrix(
    'A4',
    (tester, c) async {
      final b = FakeAuthBackend()
        ..onLogin = (a, u, p, {totp, backupCode, onStep}) async =>
            throw ApiError(401, 'Wrong username or password.', code: 'bad_password', authRoute: true);
      await pumpAuth(tester, brightness: c.brightness, backend: b);
      await toSignIn(tester);
      await typeLogin(tester, 'robin', 'nope');
    },
    variant: 'error',
    textScaleVariant: false,
  );

  goldenMatrix('A5', (tester, c) async {
    final b = FakeAuthBackend()
      ..onLogin = (a, u, p, {totp, backupCode, onStep}) async =>
          throw ApiError(401, 'Enter your two-factor code.', code: 'need_2fa', authRoute: true);
    await pumpAuth(tester, brightness: c.brightness, backend: b);
    await toSignIn(tester);
    await typeLogin(tester, 'robin', 'pw123456');
  });

  goldenMatrix('A6', (tester, c) async {
    final b = FakeAuthBackend()..config = codeConfig;
    await pumpAuth(tester, brightness: c.brightness, backend: b);
    await toSignIn(tester);
    await tester.tap(find.byKey(const Key('to-register')));
    await tester.pumpAndSettle();
  });

  goldenMatrix('A7', (tester, c) async {
    final b = FakeAuthBackend()..holdComplete = Completer<void>();
    await pumpAuth(tester, brightness: c.brightness, backend: b);
    await toSignIn(tester);
    await tester.enterText(find.byKey(const Key('username')), 'robin');
    await tester.enterText(find.byKey(const Key('password')), 'pw123456');
    await tester.tap(find.byKey(const Key('login')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    addTearDown(() => b.holdComplete!.complete());
  }, textScaleVariant: false);

  goldenMatrix(
    'A7',
    (tester, c) async {
      final b = FakeAuthBackend()
        ..onLogin = (a, u, p, {totp, backupCode, onStep}) async {
          onStep?.call(SignInStep.upgrade);
          throw ApiError(0, 'Could not reach the server.', code: 'network');
        };
      await pumpAuth(tester, brightness: c.brightness, backend: b);
      await toSignIn(tester);
      await typeLogin(tester, 'robin', 'pw123456');
    },
    variant: 'failed',
    textScaleVariant: false,
  );
}

const closedConfig = ServerConfig({'name': 'Ember Hall', 'registrationOpen': false});

const codeConfig = ServerConfig({
  'name': 'Ember Hall',
  'tagline': 'A warm place to talk.',
  'registrationOpen': true,
  'registrationRequiresCode': true,
  'privacyUrl': 'https://ember.example/privacy',
});
