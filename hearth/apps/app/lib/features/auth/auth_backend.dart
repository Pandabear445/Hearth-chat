// What the account screens (A1–A9) need from the rest of the app, as an interface so widget tests run them on a fake.
// The real one goes through SessionManager (temporary account storage, the origin's pinned HttpClient).
import 'package:flutter/foundation.dart';

import '../../app/accounts/session_manager.dart';
import '../../app/contracts/session.dart';
import '../../core/account/account.dart';
import '../../core/net/pinning.dart';

abstract class AuthBackend {
  /// GET /config. Throws [CertificateProblem] for a refused certificate, ApiError otherwise.
  Future<ServerConfig> probe(Uri origin);

  /// A2 "Trust this server": pins the presented SPKI hash for its origin.
  Future<void> trustCertificate(CertificateProblem p);

  /// A sign-in or sign-up on its own temporary storage.
  Future<AuthAttempt> begin(Uri origin);

  /// A9: this device signed in to [username] on [origin] before.
  Future<bool> knownDevice(Uri origin, String username);
}

abstract class AuthAttempt {
  /// True while the robot check is being solved.
  ValueListenable<bool> get captchaWorking;

  Future<void> login(
    String username,
    String password, {
    String? totp,
    String? backupCode,
    void Function(SignInStep)? onStep,
  });

  Future<void> register(String username, String password, {String code = '', void Function(SignInStep)? onStep});

  /// Signed in: list the account, open its session and make it the active one.
  Future<void> complete();

  /// Give up (Back, Cancel): wipes the temporary storage.
  Future<void> abandon();
}

class ManagerAuthBackend implements AuthBackend {
  ManagerAuthBackend(this.sessions);
  final SessionManager sessions;

  @override
  Future<ServerConfig> probe(Uri origin) async => ServerConfig(await sessions.probeConfig(origin));

  @override
  Future<void> trustCertificate(CertificateProblem p) => sessions.trustCertificate(p);

  @override
  Future<AuthAttempt> begin(Uri origin) async => _ManagerAttempt(sessions, await sessions.beginSignIn(origin));

  @override
  Future<bool> knownDevice(Uri origin, String username) => sessions.knownDevice(origin, username);
}

class _ManagerAttempt implements AuthAttempt {
  _ManagerAttempt(this.sessions, this.p);
  final SessionManager sessions;
  final PendingSignIn p;

  @override
  ValueListenable<bool> get captchaWorking => p.captchaWorking;

  @override
  Future<void> login(
    String username,
    String password, {
    String? totp,
    String? backupCode,
    void Function(SignInStep)? onStep,
  }) => p.account.login(username, password, totp: totp, backupCode: backupCode, onStep: onStep);

  @override
  Future<void> register(String username, String password, {String code = '', void Function(SignInStep)? onStep}) =>
      p.account.register(username, password, code: code, onStep: onStep);

  @override
  Future<void> complete() => sessions.completeSignIn(p);

  @override
  Future<void> abandon() => sessions.abandon(p);
}
