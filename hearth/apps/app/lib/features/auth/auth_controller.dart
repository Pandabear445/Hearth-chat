// The account screens' state (A1–A9, M4 spec §2.1): which step is showing, what the server said, the errors in the
// web client's words. The password lives only in a local variable of a running sign-in, plus once for the A5 retry
// after need_2fa / bad_2fa; it is dropped as soon as that retry ends (never stored, never logged).
import 'package:flutter/foundation.dart';

import '../../app/contracts/session.dart';
import '../../app/errors.dart';
import '../../core/account/account.dart';
import '../../core/api/api_error.dart';
import '../../core/api/transport.dart';
import '../../core/net/pinning.dart';
import 'auth_backend.dart';

enum AuthStage { server, certificate, certificateChanged, signIn, twoFactor, signUp, working, failed }

/// The field an error belongs to (focus and the field's red outline).
enum AuthField { server, username, password, confirm, code, tos, totp }

class AuthController extends ChangeNotifier {
  AuthController(this.backend, {this.onSignedIn});

  final AuthBackend backend;

  /// Called after [AuthAttempt.complete] (the app then shows the shell).
  final VoidCallback? onSignedIn;

  AuthStage _stage = AuthStage.server;
  AuthStage get stage => _stage;

  Uri? origin;
  ServerConfig config = ServerConfig.empty;
  CertificateProblem? problem;

  String? error;
  AuthField? errorField;
  bool busy = false;

  /// A7: the step the sign-in is on; null before keys are being opened.
  SignInStep? step;

  /// "Checking you're not a robot…" while the proof of work runs.
  bool robot = false;

  /// A5: a backup code instead of the app's 6 digits.
  bool useBackup = false;

  /// A9: this device signed in to the typed username before.
  bool remembered = false;

  /// Whether the last sign-in was a sign-up (A7's "Try again" repeats the right one).
  bool _wasSignUp = false;

  AuthAttempt? _attempt;
  String? _user;
  String? _password; // only between need_2fa and the code's retry
  bool _disposed = false;

  void _set(void Function() f) {
    f();
    if (!_disposed) notifyListeners();
  }

  void _fail(String text, [AuthField? field]) => _set(() {
    error = text;
    errorField = field;
    busy = false;
  });

  void _clearError() {
    error = null;
    errorField = null;
  }

  // ------------------------------------------------------------------------------------------- A1, A2, A3

  /// The typed address as an origin: `https://` added when missing; plain http only to this machine (M3 rule).
  static Uri? parseServer(String text) {
    var t = text.trim();
    if (t.isEmpty) return null;
    if (!t.contains('://')) t = 'https://$t';
    final u = Uri.tryParse(t);
    if (u == null || u.host.isEmpty) return null;
    final scheme = u.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;
    return Uri(scheme: scheme, host: u.host, port: u.hasPort ? u.port : null);
  }

  Future<void> chooseServer(String text) async {
    _set(() {
      _clearError();
      busy = true;
    });
    final u = parseServer(text);
    if (u == null) return _fail('Enter the server’s address, like chat.example.com.', AuthField.server);
    if (u.scheme == 'http' && !isLoopbackHost(u.host)) {
      return _fail('Use https:// for this server. Plain http only works for this computer.', AuthField.server);
    }
    try {
      final c = await backend.probe(u);
      _set(() {
        origin = u;
        config = c;
        busy = false;
        _stage = AuthStage.signIn;
      });
    } on CertificateProblem catch (p) {
      _set(() {
        origin = u;
        problem = p;
        busy = false;
        _stage = p.changed ? AuthStage.certificateChanged : AuthStage.certificate;
      });
    } catch (e) {
      _fail(describe(e), AuthField.server);
    }
  }

  /// A2 "Trust this server", then the server's config again.
  Future<void> trustCertificate() async {
    final p = problem;
    final u = origin;
    if (p == null || u == null || p.changed || p.presented.isEmpty) return;
    _set(() => busy = true);
    await backend.trustCertificate(p);
    problem = null;
    await chooseServer(u.toString());
  }

  /// Back to A1 (A2's "Cancel", A3's "Choose another server", A4's server line).
  Future<void> changeServer() async {
    await _dropAttempt();
    _set(() {
      _clearError();
      problem = null;
      busy = false;
      _stage = AuthStage.server;
    });
  }

  void toSignUp() => _set(() {
    _clearError();
    _stage = AuthStage.signUp;
  });

  void toSignIn() => _set(() {
    _clearError();
    _password = null;
    useBackup = false;
    _stage = AuthStage.signIn;
  });

  /// A9: checks the device note when the username field loses focus.
  Future<void> checkRemembered(String username) async {
    final u = origin;
    if (u == null || username.trim().isEmpty) return;
    final r = await backend.knownDevice(u, username.trim());
    if (r != remembered) _set(() => remembered = r);
  }

  // ----------------------------------------------------------------------------------------------- A4, A5

  Future<void> login(String username, String password) async {
    _set(_clearError);
    final name = username.trim();
    if (name.isEmpty) return _fail('Enter your username.', AuthField.username);
    if (password.isEmpty) return _fail('Enter your password.', AuthField.password);
    await _signIn(name, password, signUp: false);
  }

  /// A5: the code (or backup code) with the password kept from the first try.
  Future<void> submitCode(String code) async {
    _set(_clearError);
    final c = code.replaceAll(RegExp(r'\s'), '');
    if (c.isEmpty) return _fail(useBackup ? 'Enter a backup code.' : 'Enter the code from your app.', AuthField.totp);
    final pw = _password;
    final name = _user;
    if (pw == null || name == null) return toSignIn();
    await _signIn(name, pw, signUp: false, totp: useBackup ? null : c, backupCode: useBackup ? c : null);
  }

  void toggleBackup() => _set(() {
    _clearError();
    useBackup = !useBackup;
  });

  // ---------------------------------------------------------------------------------------------------- A6

  static final _usernameChars = RegExp(r'[^A-Za-z0-9_.]');

  Future<void> register({
    required String username,
    required String password,
    required String confirm,
    String code = '',
    required bool tos,
  }) async {
    _set(_clearError);
    final name = username.trim();
    if (name.isEmpty) return _fail('Choose a username.', AuthField.username);
    if (_usernameChars.hasMatch(name)) {
      return _fail('Usernames can only use letters, numbers, _ and . (no spaces).', AuthField.username);
    }
    if (name.length < 2) return _fail('Usernames need at least 2 characters.', AuthField.username);
    if (name.length > 24) return _fail('Usernames can be at most 24 characters.', AuthField.username);
    if (password.length < 8) return _fail('Use at least 8 characters for your password.', AuthField.password);
    if (password != confirm) return _fail('The passwords do not match.', AuthField.confirm);
    if (config.registrationRequiresCode && code.trim().isEmpty) {
      return _fail('Enter the registration code from whoever runs this server.', AuthField.code);
    }
    if (!tos) return _fail('Tick the box to agree to the Terms of Service.', AuthField.tos);
    await _signIn(name, password, signUp: true, code: code.trim());
  }

  // --------------------------------------------------------------------------------------------- A7 (shared)

  Future<void> _signIn(
    String name,
    String password, {
    required bool signUp,
    String code = '',
    String? totp,
    String? backupCode,
  }) async {
    final u = origin;
    if (u == null) return changeServer();
    _set(() {
      busy = true;
      step = null;
      _wasSignUp = signUp;
    });
    AuthAttempt? a;
    void onRobot() => _set(() => robot = a?.captchaWorking.value ?? false);
    try {
      a = _attempt ??= await backend.begin(u);
      a.captchaWorking.addListener(onRobot);
      // Opening the keys shows on the form's button ("Unlocking…"); the upgrade and loading get A7's own screen.
      void onStep(SignInStep s) => _set(() {
        step = s;
        if (s != SignInStep.keys) _stage = AuthStage.working;
      });
      if (signUp) {
        await a.register(name, password, code: code, onStep: onStep);
      } else {
        await a.login(name, password, totp: totp, backupCode: backupCode, onStep: onStep);
      }
      _password = null;
      _user = null;
      _set(() {
        step = SignInStep.loading;
        _stage = AuthStage.working;
      });
      // complete() opens the session and notifies, and the shell then replaces the auth screen and disposes this
      // controller, before complete() returns. The attempt is handed over first, or dispose() would abandon it: log
      // out the new session's own token and close its account.
      _attempt = null;
      try {
        await a.complete();
      } catch (_) {
        if (_disposed) {
          a.abandon().catchError((_) {});
        } else {
          _attempt = a;
        }
        rethrow;
      }
      _set(() {
        busy = false;
        robot = false;
      });
      onSignedIn?.call();
    } on ApiError catch (e) {
      a?.captchaWorking.removeListener(onRobot);
      robot = false;
      step = null;
      if (!signUp && e.kind == ApiErrorKind.twoFactor) {
        // need_2fa / bad_2fa: keep the password for this one retry only.
        final first = _stage != AuthStage.twoFactor;
        _user = name;
        _password = password;
        _set(() {
          _stage = AuthStage.twoFactor;
          busy = false;
          if (first && e.code == 'need_2fa') {
            _clearError();
          } else {
            error = e.message;
            errorField = AuthField.totp;
          }
        });
        return;
      }
      _password = null;
      if (_stage == AuthStage.working) {
        // The account is signed in on the server but set-up stopped: A7's error with "Try again" / "Sign out".
        _set(() {
          _stage = AuthStage.failed;
          error = describe(e);
          busy = false;
        });
        return;
      }
      final field = switch (e.kind) {
        ApiErrorKind.password => AuthField.password,
        ApiErrorKind.captcha || ApiErrorKind.rateLimited || ApiErrorKind.network => null,
        _ => signUp && (e.code ?? '').contains('code') ? AuthField.code : (signUp ? AuthField.username : null),
      };
      final text = switch (e.kind) {
        ApiErrorKind.network || ApiErrorKind.server || ApiErrorKind.maintenance => describe(e),
        _ => e.message,
      };
      if (_stage == AuthStage.twoFactor) _password = password;
      _fail(text, _stage == AuthStage.twoFactor ? AuthField.totp : field);
    } catch (e) {
      a?.captchaWorking.removeListener(onRobot);
      robot = false;
      _password = null;
      if (_stage == AuthStage.working) {
        _set(() {
          _stage = AuthStage.failed;
          error = describe(e);
          busy = false;
        });
        return;
      }
      _fail(describe(e), AuthField.password);
    } finally {
      a?.captchaWorking.removeListener(onRobot);
    }
  }

  /// A7 "Try again": the account's storage is dropped and the form shows again (the password is not kept).
  Future<void> retry() async {
    await _dropAttempt();
    _set(() {
      _clearError();
      step = null;
      _stage = _wasSignUp ? AuthStage.signUp : AuthStage.signIn;
    });
  }

  /// A7 "Sign out": the same as giving up, back to the server picker.
  Future<void> cancel() => changeServer();

  Future<void> _dropAttempt() async {
    final a = _attempt;
    _attempt = null;
    _password = null;
    _user = null;
    if (a != null) {
      try {
        await a.abandon();
      } catch (_) {
        // Best effort: the temporary storage is wiped at the next start anyway.
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final a = _attempt;
    _attempt = null;
    _password = null;
    if (a != null) a.abandon().catchError((_) {});
    super.dispose();
  }
}
