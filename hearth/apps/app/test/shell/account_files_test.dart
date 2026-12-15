// Signing out (or a revoked session, or a deleted account) takes every file of the account with it: the database
// folder and the attachment cache and staged uploads inside it, and the messages folder earlier versions kept outside.
import 'dart:io';

import 'package:cindrly/app/accounts/account_registry.dart';
import 'package:cindrly/app/accounts/session_manager.dart';
import 'package:cindrly/core/net/pinning.dart';
import 'package:cindrly/core/store/secure_store.dart';
import 'package:cindrly/core/trust/trust_policy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';

void main() {
  test('signing out deletes the account’s folder, its attachment cache and the old messages folder', () async {
    final root = await Directory.systemTemp.createTemp('cindrly-files-');
    addTearDown(() => root.delete(recursive: true));
    final registry = AccountRegistry(null);
    final m = SessionManager(
      SessionEnvironment(
        secure: InMemorySecureStore(),
        pins: PinnedClients(pins: MemoryPinStore(), hash: fakeSpki),
        solveCaptcha: (s, d) async => 1,
        transportFor: (o) async => FakeTransport(),
        trustPolicy: TofuTrustPolicy.new,
        connectSockets: false,
        supportDir: root,
      ),
      registry,
    );
    const key = 'abc123';
    const other = 'zzz999';
    Future<File> put(String path) async => File('${root.path}/$path').create(recursive: true);
    final cache = await put('accounts/$key/messages/cache/f00d.bin');
    final staged = await put('accounts/$key/messages/out/up1.bin');
    final legacy = await put('messages/$key/cache/old.bin');
    final kept = await put('accounts/$other/messages/cache/keep.bin');
    await registry.put(AccountEntry(accountKey: key, origin: 'https://ember.example', userId: 'u', username: 'u'));
    await m.debugSignedOut(key, 'revoked');
    for (final f in [cache, staged, legacy]) {
      expect(f.existsSync(), isFalse, reason: f.path);
    }
    expect(Directory('${root.path}/accounts/$key').existsSync(), isFalse);
    expect(kept.existsSync(), isTrue, reason: 'other accounts keep theirs');
  });
}
