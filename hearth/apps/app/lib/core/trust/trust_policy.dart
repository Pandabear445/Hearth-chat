// Whose keys to believe. The app's policy is cindrly-keys (secure.js's trust rules in Rust, KeysTrustPolicy):
// pins on first sight, the key-change warning, accepted safety numbers. TofuTrustPolicy is the bare trust-on-first-use
// rule in pure Dart, for tests that run without the Rust library. Nothing else in lib/core decides about trust.
import 'dart:convert';
import 'dart:typed_data';

import '../../src/rust/api/keys.dart';

/// A person's keys as the app believes them.
class PinnedKeys {
  const PinnedKeys(this.publicKey, this.signPublicKey);

  /// Their identity key (P-256 SPKI, base64).
  final String publicKey;

  /// Their signing key, once they have one.
  final String? signPublicKey;
}

enum TrustVerdict {
  /// First time seen: now pinned.
  pinned,

  /// The keys we already hold.
  same,

  /// A different identity key than the pinned one: do not use it (ask the person).
  changed,
}

abstract class TrustPolicy {
  /// Sees a person's keys as the server lists them; pins them the first time.
  TrustVerdict see(String userId, String publicKey, String? signPublicKey);

  /// The keys to use for this person, or null if none are trusted yet.
  PinnedKeys? keysOf(String userId);

  /// This account's own keys (always trusted).
  void pinSelf(String userId, String publicKey, String signPublicKey);

  /// The account signed in on this device, with its identity key (PKCS#8 DER); called before [pinSelf] and before
  /// any [see].
  void openAccount(String userId, Uint8List identityPkcs8);
}

class TofuTrustPolicy implements TrustPolicy {
  TofuTrustPolicy([Map<String, PinnedKeys>? pins]) : pins = pins ?? {};
  final Map<String, PinnedKeys> pins;

  /// Key changes refused so far (userId -> the key offered).
  final changes = <String, String>{};

  @override
  TrustVerdict see(String userId, String publicKey, String? signPublicKey) {
    final p = pins[userId];
    if (p == null) {
      pins[userId] = PinnedKeys(publicKey, signPublicKey);
      return TrustVerdict.pinned;
    }
    if (p.publicKey != publicKey) {
      changes[userId] = publicKey;
      return TrustVerdict.changed;
    }
    if (p.signPublicKey == null && signPublicKey != null) pins[userId] = PinnedKeys(publicKey, signPublicKey);
    return TrustVerdict.same;
  }

  @override
  PinnedKeys? keysOf(String userId) => pins[userId];

  @override
  void pinSelf(String userId, String publicKey, String signPublicKey) =>
      pins[userId] = PinnedKeys(publicKey, signPublicKey);

  @override
  void openAccount(String userId, Uint8List identityPkcs8) {}
}

/// The real policy: cindrly-keys' [KeyStore] (one per signed-in account). Needs the Rust library loaded
/// (RustLib.init). [stateFor] gives the state stored for an account (KeyStore.exportState; null the first time).
class KeysTrustPolicy implements TrustPolicy {
  KeysTrustPolicy({this.stateFor, int Function()? nowMs})
    : _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);
  final String? Function(String userId)? stateFor;
  final int Function() _now;
  KeyStore? _store;
  String? _myId;
  PinnedKeys? _self;

  /// People whose keys changed and aren't accepted, in the order cindrly-keys warned (once per person).
  final warnings = <String>[];

  /// The key manager of the open account (for key states, rotations, call checks and exportState).
  KeyStore get store => _store ?? (throw StateError('KeysTrustPolicy: no account open'));

  @override
  void openAccount(String userId, Uint8List identityPkcs8) {
    if (_myId == userId && _store != null) return;
    _store?.dispose();
    _store = KeyStore(myId: userId, identityPkcs8: identityPkcs8, storedState: stateFor?.call(userId));
    _myId = userId;
    _self = null;
    warnings.clear();
  }

  @override
  TrustVerdict see(String userId, String publicKey, String? signPublicKey) {
    if (userId == _myId) return TrustVerdict.same;
    final s = store;
    final before = s.pinnedKeys(userId: userId);
    final user = jsonEncode({'id': userId, 'publicKey': publicKey, 'signPublicKey': ?signPublicKey});
    final now = _now().toDouble();
    for (final a in jsonDecode(s.userUpdate(userJson: user, nowMs: now)) as List) {
      if (a is Map && a['type'] == 'keyWarning' && a['userId'] is String) warnings.add(a['userId'] as String);
    }
    if (s.keyChanged(userJson: user, nowMs: now)) return TrustVerdict.changed;
    return before == null && s.pinnedKeys(userId: userId) != null ? TrustVerdict.pinned : TrustVerdict.same;
  }

  @override
  PinnedKeys? keysOf(String userId) {
    if (userId == _myId) return _self;
    final p = _store?.pinnedKeys(userId: userId);
    return p == null ? null : PinnedKeys(p.publicKey, p.signPublicKey);
  }

  @override
  void pinSelf(String userId, String publicKey, String signPublicKey) {
    _self = PinnedKeys(publicKey, signPublicKey);
    store.setMe(meJson: jsonEncode({'id': userId, 'publicKey': publicKey, 'signPublicKey': signPublicKey}));
  }
}
