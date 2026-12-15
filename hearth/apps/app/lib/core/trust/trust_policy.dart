// Whose keys to believe. M3 ships the simplest policy the web client allows, trust on first use: the first identity
// and signing keys seen for a person are pinned, a different identity key later is refused (the web warns and asks).
//
// TODO(M2 integration): bind cindrly-keys here. It holds the full policy (key transparency log checks, verified
// contacts, key-change warnings, signed key history) and replaces TofuTrustPolicy behind this interface; nothing
// else in lib/core decides about trust.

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
}
