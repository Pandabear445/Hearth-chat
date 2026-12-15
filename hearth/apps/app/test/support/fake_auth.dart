// A scripted AuthBackend for the account screens' tests.
import 'dart:async';

import 'package:cindrly/app/contracts/session.dart';
import 'package:cindrly/core/account/account.dart';
import 'package:cindrly/core/net/pinning.dart';
import 'package:cindrly/features/auth/auth_backend.dart';
import 'package:flutter/foundation.dart';

typedef LoginScript = Future<void> Function(
  FakeAttempt a,
  String username,
  String password, {
  String? totp,
  String? backupCode,
  void Function(SignInStep)? onStep,
});

class FakeAuthBackend implements AuthBackend {
  ServerConfig config = const ServerConfig({
    'name': 'Ember Hall',
    'tagline': 'A warm place to talk.',
    'registrationOpen': true,
    'termsVersion': 2,
    'privacyUrl': 'https://ember.example/privacy',
  });

  /// Thrown by [probe] (an ApiError or a CertificateProblem).
  Object? probeError;
  final probed = <Uri>[];
  final trusted = <CertificateProblem>[];
  final knownUsers = <String>{};
  final attempts = <FakeAttempt>[];

  /// How a sign-in goes; default: keys, then done.
  LoginScript? onLogin;
  LoginScript? onRegister;

  /// Holds [FakeAttempt.complete] until completed (to capture A7).
  Completer<void>? holdComplete;

  @override
  Future<ServerConfig> probe(Uri origin) async {
    probed.add(origin);
    final e = probeError;
    if (e != null) throw e;
    return config;
  }

  @override
  Future<void> trustCertificate(CertificateProblem p) async {
    trusted.add(p);
    probeError = null;
  }

  @override
  Future<AuthAttempt> begin(Uri origin) async {
    final a = FakeAttempt(this, origin);
    attempts.add(a);
    return a;
  }

  @override
  Future<bool> knownDevice(Uri origin, String username) async => knownUsers.contains(username);
}

class FakeAttempt implements AuthAttempt {
  FakeAttempt(this.backend, this.origin);
  final FakeAuthBackend backend;
  final Uri origin;
  final robot = ValueNotifier(false);
  final calls = <String>[];
  bool completed = false, abandoned = false;

  @override
  ValueListenable<bool> get captchaWorking => robot;

  @override
  Future<void> login(
    String username,
    String password, {
    String? totp,
    String? backupCode,
    void Function(SignInStep)? onStep,
  }) async {
    calls.add('login $username${totp != null ? ' totp=$totp' : ''}${backupCode != null ? ' backup=$backupCode' : ''}');
    final s = backend.onLogin;
    if (s != null) return s(this, username, password, totp: totp, backupCode: backupCode, onStep: onStep);
    onStep?.call(SignInStep.keys);
  }

  @override
  Future<void> register(String username, String password, {String code = '', void Function(SignInStep)? onStep}) async {
    calls.add('register $username code=$code');
    final s = backend.onRegister;
    if (s != null) return s(this, username, password, onStep: onStep);
    onStep?.call(SignInStep.keys);
  }

  @override
  Future<void> complete() async {
    calls.add('complete');
    await backend.holdComplete?.future;
    completed = true;
  }

  @override
  Future<void> abandon() async {
    calls.add('abandon');
    abandoned = true;
  }
}
