// KeysTrustPolicy (lib/core/trust) over the real Rust library: cindrly-keys pins on first sight, refuses and warns
// once on a changed identity key, fills a signing key in later, and round-trips its state. Needs a built
// libcindrly_ffi.so ($CINDRLY_FFI_LIB, else apps/core/target/release); skipped without one.
import 'dart:io';
import 'dart:typed_data';

import 'package:cindrly/core/crypto/rust_core.dart';
import 'package:cindrly/core/trust/trust_policy.dart';
import 'package:cindrly/src/rust/api/proto.dart' as p;
import 'package:test/test.dart';

String _lib() {
  final env = Platform.environment['CINDRLY_FFI_LIB'];
  if (env != null) return env;
  return '${Directory.current.path}/../../core/target/release/libcindrly_ffi.so';
}

({String publicKey, Uint8List pkcs8, String signPublicKey}) _person() {
  final id = p.createIdentity(wrapKey: List.filled(32, 7));
  final sign = p.createSigningKey(identityPkcs8: id.identityPkcs8, publicKey: id.publicKey);
  return (publicKey: id.publicKey, pkcs8: id.identityPkcs8, signPublicKey: sign.signPublicKey);
}

void main() {
  final lib = _lib();
  final skip = File(lib).existsSync() ? false : 'no $lib (build cindrly_ffi with --release first)';

  setUpAll(() async {
    if (skip == false) await initRustCore(libraryPath: lib);
  });

  test('pins on first sight, refuses a changed key and warns once, keeps its state', () {
    final me = _person();
    final bob = _person();
    final mallory = _person();
    var now = 1765700000000;
    final trust = KeysTrustPolicy(nowMs: () => now);
    expect(() => trust.see('ub', bob.publicKey, null), throwsStateError, reason: 'no account open yet');
    trust.openAccount('ua', me.pkcs8);
    trust.pinSelf('ua', me.publicKey, me.signPublicKey);
    expect(trust.keysOf('ua')?.signPublicKey, me.signPublicKey);
    expect(trust.see('ua', mallory.publicKey, null), TrustVerdict.same, reason: 'own keys are proven, not pinned');

    expect(trust.keysOf('ub'), isNull);
    expect(trust.see('ub', bob.publicKey, null), TrustVerdict.pinned);
    expect(trust.keysOf('ub')?.publicKey, bob.publicKey);
    expect(trust.see('ub', bob.publicKey, bob.signPublicKey), TrustVerdict.same);
    expect(trust.keysOf('ub')?.signPublicKey, bob.signPublicKey, reason: 'a signing key is filled in later');

    now += 1000;
    expect(trust.see('ub', mallory.publicKey, mallory.signPublicKey), TrustVerdict.changed);
    expect(trust.see('ub', mallory.publicKey, mallory.signPublicKey), TrustVerdict.changed);
    expect(trust.keysOf('ub')?.publicKey, bob.publicKey, reason: 'the pinned key stays');
    expect(trust.warnings, ['ub'], reason: 'one warning per person');

    final saved = trust.store.exportState();
    final again = KeysTrustPolicy(stateFor: (id) => id == 'ua' ? saved : null, nowMs: () => now);
    again.openAccount('ua', me.pkcs8);
    expect(again.keysOf('ub')?.publicKey, bob.publicKey);
    expect(again.see('ub', mallory.publicKey, mallory.signPublicKey), TrustVerdict.changed);
  }, skip: skip);
}
