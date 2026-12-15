// The key manager as the KeyRunner and the trust screens use it (M4 spec §8.6). The app's engine is cindrly-keys'
// KeyStore through the Rust core ([RustKeyEngine]); tests that run without the Rust library pass a fake. Every
// decision is the engine's: the Dart side only moves records, states and requests between it and the server.
import 'dart:typed_data';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Uint64List;

import '../../src/rust/api/keys.dart';
import '../../src/rust/api/trust.dart';

export '../../src/rust/api/keys.dart' show SafetyView, TrustSummary;
export '../../src/rust/api/trust.dart' show UserTrust;

/// What the key manager offers. Calls returning a String return its actions as a JSON array (cindrly_keys::Action).
abstract class KeyEngine {
  String applyState(String stateJson, double nowMs);
  String userUpdate(String userJson, double nowMs);
  bool userFetched(String userId, String userJson);
  void serveUser(String userId, String userJson);
  void servePqBatch(String keysJson);
  ({List<String> users, List<String> pq}) takeMissing();
  void setServers(String serversJson);
  void setDms(String dmsJson);
  void ownUpdate(String meJson);
  void holdPqSeed(Uint8List? seed);

  /// Proves and takes this account's signing key for its start-up record; throws when it is not this account's.
  String adoptSigningKey(String meJson, Uint8List signPkcs8);
  String maintain(String serverId, {bool late = false, required double nowMs});
  String backupFired(String serverId, double nowMs);
  String rotateDone(String serverId, String? stateJson, double nowMs);
  String rotateFailed(String serverId, String? code, double nowMs);
  String shareDone(String serverId, List<String> stale);
  String jobDone(String serverId, double nowMs);
  void keepDone(String serverId, List<int> epochs, bool ok);
  int? currentEpoch(String serverId);
  Uint8List? groupKey(String serverId, int epoch);
  String exportState();

  // Display (S1-S5, S10).
  UserTrust userTrust(String userId, double nowMs);
  bool isHeld(String serverId, String userId);
  bool heldBack(String serverId, String userId);
  bool awaitingVerify(String userId);

  /// Throws the web's sentence when there are no numbers to compare.
  SafetyView safetyView(String userId, double nowMs);
  bool acceptUser(String userId, double nowMs);

  /// "Numbers match" for the keys the screen showed (SafetyView.publicKey/signPublicKey). Throws the key manager's
  /// sentence (with `{name}`) when the record has other keys by now: nothing is accepted then.
  bool acceptShown(String userId, String publicKey, String? signPublicKey, double nowMs);
  TrustSummary trustSummary(double nowMs);
  List<String> serversWith(String userId);
}

/// [KeyEngine] over the Rust core's KeyStore (the same one KeysTrustPolicy pins with).
class RustKeyEngine implements KeyEngine {
  RustKeyEngine(this.store);
  final KeyStore store;

  @override
  String applyState(String stateJson, double nowMs) => store.applyState(stateJson: stateJson, nowMs: nowMs);
  @override
  String userUpdate(String userJson, double nowMs) => store.userUpdate(userJson: userJson, nowMs: nowMs);
  @override
  bool userFetched(String userId, String userJson) => store.userFetched(userId: userId, userJson: userJson);
  @override
  void serveUser(String userId, String userJson) => store.serveUser(userId: userId, userJson: userJson);
  @override
  void servePqBatch(String keysJson) => store.servePqBatch(keysJson: keysJson);
  @override
  ({List<String> users, List<String> pq}) takeMissing() {
    final m = store.takeMissing();
    return (users: m.users, pq: m.pq);
  }

  @override
  void setServers(String serversJson) => store.setServers(serversJson: serversJson);
  @override
  void setDms(String dmsJson) => store.setDms(dmsJson: dmsJson);
  @override
  void ownUpdate(String meJson) => store.ownUpdate(meJson: meJson);
  @override
  void holdPqSeed(Uint8List? seed) => store.holdPqSeed(seed: seed);
  @override
  String adoptSigningKey(String meJson, Uint8List signPkcs8) =>
      store.adoptSigningKey(meJson: meJson, signPkcs8: signPkcs8);
  @override
  String maintain(String serverId, {bool late = false, required double nowMs}) =>
      store.maintain(serverId: serverId, late_: late, nowMs: nowMs);
  @override
  String backupFired(String serverId, double nowMs) => store.backupFired(serverId: serverId, nowMs: nowMs);
  @override
  String rotateDone(String serverId, String? stateJson, double nowMs) =>
      store.rotateDone(serverId: serverId, stateJson: stateJson, nowMs: nowMs);
  @override
  String rotateFailed(String serverId, String? code, double nowMs) =>
      store.rotateFailed(serverId: serverId, code: code, nowMs: nowMs);
  @override
  String shareDone(String serverId, List<String> stale) => store.shareDone(serverId: serverId, stale: stale);
  @override
  String jobDone(String serverId, double nowMs) => store.jobDone(serverId: serverId, nowMs: nowMs);
  @override
  void keepDone(String serverId, List<int> epochs, bool ok) =>
      store.keepDone(serverId: serverId, epochs: Uint64List.fromList(epochs), ok: ok);
  @override
  int? currentEpoch(String serverId) => store.currentEpoch(serverId: serverId)?.toInt();
  @override
  Uint8List? groupKey(String serverId, int epoch) => store.groupKey(serverId: serverId, epoch: BigInt.from(epoch));
  @override
  String exportState() => store.exportState();
  @override
  UserTrust userTrust(String userId, double nowMs) => store.userTrust(userId: userId, nowMs: nowMs);
  @override
  bool isHeld(String serverId, String userId) => store.isHeld(serverId: serverId, userId: userId);
  @override
  bool heldBack(String serverId, String userId) => store.heldBack(serverId: serverId, userId: userId);
  @override
  bool awaitingVerify(String userId) => store.awaitingVerify(userId: userId);
  @override
  SafetyView safetyView(String userId, double nowMs) => store.safetyView(userId: userId, nowMs: nowMs);
  @override
  bool acceptUser(String userId, double nowMs) => store.acceptUser(userId: userId, nowMs: nowMs);
  @override
  bool acceptShown(String userId, String publicKey, String? signPublicKey, double nowMs) =>
      store.acceptShown(userId: userId, publicKey: publicKey, signPublicKey: signPublicKey, nowMs: nowMs);
  @override
  TrustSummary trustSummary(double nowMs) => store.trustSummary(nowMs: nowMs);
  @override
  List<String> serversWith(String userId) => store.serversWith(userId: userId);
}
