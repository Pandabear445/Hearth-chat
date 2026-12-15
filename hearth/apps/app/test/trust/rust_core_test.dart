// TRUST over the real Rust library: cindrly-filter through FilterService's core (parse, try, match, seal and open)
// and cindrly-keys through RustKeyEngine (own keys proven, safety numbers, accept, the summary). Needs a built
// libcindrly_ffi.so ($CINDRLY_FFI_LIB, else apps/core/target/release); skipped without one.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cindrly/app/contracts/ports.dart';
import 'package:cindrly/core/crypto/rust_core.dart';
import 'package:cindrly/core/filter/filter_service.dart';
import 'package:cindrly/core/keys/key_engine.dart';
import 'package:cindrly/core/trust/trust_policy.dart';
import 'package:cindrly/src/rust/api/proto.dart' as p;
import 'package:flutter_test/flutter_test.dart';

String _lib() =>
    Platform.environment['CINDRLY_FFI_LIB'] ?? '${Directory.current.path}/../core/target/release/libcindrly_ffi.so';

void main() {
  final lib = _lib();
  final skip = File(lib).existsSync() ? false : 'no $lib (build cindrly_ffi with --release first)';

  setUpAll(() async {
    if (skip == false) await initRustCore(libraryPath: lib);
  });

  test('cindrly-filter: entries, try it, matching per list, sealed round trip', () {
    const core = RustFilterCore();
    final parsed = core.parse('Cat*\n!!\ncat*\nspoiler');
    expect(parsed.entries, ['Cat*', 'spoiler'], reason: 'kept as typed; the same entry again is dropped');
    expect(parsed.errors, hasLength(1));
    expect(core.tryIt(parsed.entries, 'my category'), 'Cat*');
    expect(core.tryIt(parsed.entries, 'a dog'), isNull);
    final m = core.compile([
      {
        'by': 'me',
        'action': 'blur',
        'words': ['spoiler'],
      },
      {
        'by': 's1',
        'action': 'hide',
        'words': ['leak'],
      },
    ]);
    final v1 = m.check('big S P O I L E R here');
    expect((v1.action, v1.by), (FilterAction.blur, 'me'));
    final v2 = m.check('a spoiler and a leak');
    expect(v2.action, FilterAction.hide, reason: 'hiding wins');
    expect(m.check('nothing').action, FilterAction.none);

    final id = p.createIdentity(wrapKey: List.filled(32, 7));
    final sealed = core.seal(
      id.identityPkcs8,
      'u1',
      jsonEncode({
        'v': 1,
        'n': 2,
        'words': ['cats'],
        'action': 'hide',
        'off': ['s9'],
      }),
    );
    expect(sealed, startsWith('x1:'));
    final open = jsonDecode(core.unseal(id.identityPkcs8, 'u1', sealed)) as Map;
    expect(open['words'], ['cats']);
    expect(open['n'], 2);
    expect(() => core.unseal(id.identityPkcs8, 'u2', sealed), throwsA(anything), reason: 'bound to the account');
  }, skip: skip);

  test('cindrly-keys: safety numbers need proven own keys; accept clears a changed key', () {
    ({String publicKey, Uint8List pkcs8, String signPublicKey, Uint8List sign}) person() {
      final id = p.createIdentity(wrapKey: List.filled(32, 7));
      final s = p.createSigningKey(identityPkcs8: id.identityPkcs8, publicKey: id.publicKey);
      return (publicKey: id.publicKey, pkcs8: id.identityPkcs8, signPublicKey: s.signPublicKey, sign: s.signPkcs8);
    }

    final me = person();
    final bob = person();
    final bob2 = person();
    var now = 1765700000000;
    final mine = KeysTrustPolicy(nowMs: () => now)..openAccount('ua', me.pkcs8);
    final engine = RustKeyEngine(mine.store);
    expect(() => engine.safetyView('ub', now.toDouble()), throwsA(anything), reason: 'own keys not proven yet');
    engine.adoptSigningKey(
      jsonEncode({'id': 'ua', 'publicKey': me.publicKey, 'signPublicKey': me.signPublicKey}),
      me.sign,
    );
    expect(engine.trustSummary(now.toDouble()).ownProven, isTrue);
    mine.feed({'id': 'ub', 'publicKey': bob.publicKey, 'signPublicKey': bob.signPublicKey});
    final v = engine.safetyView('ub', now.toDouble());
    expect(v.groups, hasLength(12));
    expect(v.groups.every((g) => RegExp(r'^\d{5}$').hasMatch(g)), isTrue);
    expect(v.changed, isFalse);
    expect(engine.userTrust('ub', now.toDouble()), UserTrust.unverified);
    // Their key changes: warned, and S1 says so until the numbers are accepted.
    now += 1000;
    mine.feed({'id': 'ub', 'publicKey': bob2.publicKey, 'signPublicKey': bob2.signPublicKey});
    expect(mine.warnings, ['ub']);
    expect(engine.userTrust('ub', now.toDouble()), UserTrust.keyChanged);
    expect(engine.safetyView('ub', now.toDouble()).changed, isTrue);
    engine.acceptUser('ub', now.toDouble());
    expect(engine.userTrust('ub', now.toDouble()), UserTrust.ok);
    expect(engine.trustSummary(now.toDouble()).verified, greaterThanOrEqualTo(1));
    expect(jsonDecode(engine.exportState()), isA<Map>());
  }, skip: skip);
}
