// TRUST's TrustPort (M4 spec §8.3) and the safety screens' service (S1-S5, S10). Everything it says comes from the
// key manager (KeyEngine: cindrly-keys' KeyStore); the screens only show it. Accepting and vouching go through here
// so the key manager, the server and the KeyRunner's upkeep stay in step.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../app/contracts/contracts.dart';
import '../api/api_client.dart';
import '../api/api_error.dart';
import '../store/database.dart';
import '../sync/registry.dart';
import '../keys/key_engine.dart';

/// The web's sentences (app.js) the screens and badges use.
abstract final class TrustText {
  static const keyChanged = 'Key changed';
  static const notVerified = 'Not verified · compare safety numbers';
  static const encrypted = 'End-to-end encrypted';
  static const resetTip =
      'Reset their password without their recovery key — verify them before they can read new messages';
  static String changedComposer(String name) =>
      '$name’s security key changed. Compare safety numbers before you send anything more.';
  static const held =
      'You reset your password without your recovery key, so members’ apps share this conversation’s key with you '
      'once someone who knew you before verifies you here.';
  static String changedWarning(String name) =>
      '$name\'s keys are different from the ones this device saw before. That happens if someone — including whoever '
      'runs this server — tries to listen in. Only continue once the numbers match on both screens.';
  static String vouchWarning(String name) =>
      '$name reset their password without their recovery key, so their keys are new. Anyone who got into their email '
      'could have done that, so nobody’s app shares a server’s or group’s keys with them until someone there who knew '
      'them before verifies them. Verifying them shares the keys of the servers and groups you’re both in.';
  static String madeTheLink(String name) =>
      '$name’s keys came from a password reset link you made, so someone else has to verify them: a member who knew '
      'them before, or another admin.';
  static String meAwaiting(String name) =>
      'To get verified, ask $name to open your profile (⋯ → Verify encryption), check these same numbers and press '
      '“Numbers match — verify and share keys”.';
  static String compare(String name) =>
      'Compare these numbers with $name in person or on a call. If they match on both screens, nobody — not even the '
      'server — can read or fake your messages.';
  static String verifiedHere(String name) => '$name is verified on this device.';
  static String vouchedEverywhere(String name) =>
      '$name is verified. Everyone’s apps share the keys to their servers and groups with them again.';
  static String vouchedShared(String name) =>
      '$name is verified in the servers and groups you share. Where you aren’t a member, someone there has to verify '
      'them too.';
  static String vouchedAlready(String name) =>
      '$name was already verified in the servers and groups you share. Where you aren’t a member, someone there has to '
      'verify them.';
  static String vouchFailed(String name, String msg) => '$name is verified on this device, but not for everyone: $msg';
}

/// What S1 shows for one person.
class SafetyNumberView {
  const SafetyNumberView({
    required this.userId,
    required this.name,
    required this.groups,
    required this.changed,
    required this.vouch,
    required this.madeTheLink,
    required this.meAwaiting,
    required this.self,
    this.publicKey = '',
    this.signPublicKey,
  });
  final String userId;

  /// The keys these numbers were worked out from: "Numbers match" accepts (and a vouch sends) these, never a record
  /// that arrived while the person compared.
  final String publicKey;
  final String? signPublicKey;
  final String name;
  final List<String> groups;
  final bool changed;
  final bool vouch;
  final bool madeTheLink;
  final bool meAwaiting;
  final bool self;

  String get title => changed ? 'Security key changed' : 'Verify encryption';
  String get confirmLabel => vouch
      ? 'Numbers match — verify and share keys'
      : changed
      ? 'Numbers match — trust new key'
      : 'Numbers match';
  String get dismissLabel => changed || vouch ? 'Not now' : 'Close';
}

/// "Numbers match" was pressed after their keys changed: nothing was trusted; the page shows the new numbers.
class KeysMovedError extends UserFacingError {
  const KeysMovedError(super.message);
}

/// One person who can vouch for this account (S4), with the servers and groups they share.
class Verifier {
  const Verifier(this.userId, this.name, this.places);
  final String userId;
  final String name;
  final List<String> places;
}

class Verifiers {
  const Verifiers({required this.waiting, required this.people});
  final bool waiting;
  final List<Verifier> people;
}

class TrustService extends ChangeNotifier implements TrustPort {
  TrustService({
    required this.engine,
    required this.api,
    required this.db,
    required this.myId,
    Listenable? changes,
    this.warnings = const [],
    this.feed,
    this.afterTrustChange,
    int Function()? nowMs,
  }) : _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _changes = changes;
    changes?.addListener(notifyListeners);
  }

  final KeyEngine engine;
  final ApiClient api;
  final CindrlyDatabase db;
  final String myId;

  /// The KeyRunner's warning list (keyWarning actions), newest last.
  final List<String> warnings;

  /// Gives a fresh record to the trust policy (and the key manager) before the numbers are worked out.
  final String Function(Map<String, dynamic> user)? feed;

  /// After an accept or vouch: the servers shared with them are looked after again (KeyRunner.maintainShared).
  final Future<void> Function(String userId)? afterTrustChange;
  final int Function() _now;
  Listenable? _changes;
  bool _disposed = false;

  double get _nowD => _now().toDouble();

  @override
  void dispose() {
    _disposed = true;
    _changes?.removeListener(notifyListeners);
    _changes = null;
    super.dispose();
  }

  /// A stream of [f]'s value now and after every change, without repeats.
  Stream<T> _watch<T>(T Function() f) {
    late StreamController<T> c;
    T? last;
    var has = false;
    void push() {
      final T v;
      try {
        v = f();
      } catch (e) {
        return;
      }
      if (has && v == last) return;
      has = true;
      last = v;
      c.add(v);
    }

    c = StreamController<T>(
      // A widget may still subscribe while the session closes (sign-out rebuilds): it gets no updates then.
      onListen: () {
        if (_disposed) return;
        push();
        addListener(push);
      },
      onCancel: () {
        if (!_disposed) removeListener(push);
      },
    );
    return c.stream;
  }

  // ------------------------------------------------------------------------------------------------ TrustPort

  UserTrust trustOf(String userId) => userId == myId ? UserTrust.ok : engine.userTrust(userId, _nowD);

  @override
  Stream<UserTrust> watchUser(String userId) => _watch(() => trustOf(userId));

  @override
  Stream<ConversationTrust> watchConversation(ConversationRef c) {
    switch (c) {
      case DmRef(:final dmId):
        // The DM's person and name are read once (a DM's person never changes); the verdict follows the key manager.
        return () async* {
          final dm = await (db.select(db.dms)..where((t) => t.id.equals(dmId))).getSingleOrNull();
          if (dm == null) {
            yield ConversationTrust.unknown;
            return;
          }
          final name = await nameOf(dm.userId);
          yield* _watch(() => dmTrust(dm.userId, name));
        }();
      case ChannelRef(:final serverId) || GroupRef(:final serverId):
        return _watch(() => serverTrust(serverId));
    }
  }

  ConversationTrust dmTrust(String userId, String name) => switch (trustOf(userId)) {
    UserTrust.keyChanged => ConversationTrust(
      badge: TrustText.keyChanged,
      composerBlocked: TrustText.changedComposer(name),
    ),
    UserTrust.awaitingVerify => const ConversationTrust(badge: TrustText.notVerified),
    _ => const ConversationTrust(badge: TrustText.encrypted),
  };

  ConversationTrust serverTrust(String serverId) {
    final held = engine.isHeld(serverId, myId) && engine.currentEpoch(serverId) == null;
    if (held) return const ConversationTrust(badge: TrustText.encrypted, composerBlocked: TrustText.held);
    return ConversationTrust(badge: engine.currentEpoch(serverId) == null ? null : TrustText.encrypted);
  }

  /// This account is held back in [serverId] (S3's banner).
  Stream<bool> watchSelfHeld(String serverId) => _watch(() => engine.isHeld(serverId, myId));

  @override
  Stream<bool> watchHeld(String serverId, String userId) => _watch(() => engine.heldBack(serverId, userId));

  @override
  Stream<BindingFlag?> bindingFlag(String messageId) =>
      (db.selectOnly(db.messages)
            ..addColumns([db.messages.bindingFlag])
            ..where(db.messages.id.equals(messageId)))
          .watchSingleOrNull()
          .map(
            (r) => switch (r?.read(db.messages.bindingFlag)) {
              'mismatch' => BindingFlag.mismatch,
              'unbound' => BindingFlag.unbound,
              _ => null,
            },
          )
          .distinct();

  static String _shown(User? u) => u == null
      ? 'Someone'
      : (u.displayName != null && u.displayName!.isNotEmpty)
      ? u.displayName!
      : u.username.isEmpty
      ? 'Someone'
      : u.username;

  Future<String> nameOf(String userId) async =>
      _shown(await (db.select(db.users)..where((t) => t.id.equals(userId))).getSingleOrNull());

  // ------------------------------------------------------------------------------------------------ S1

  /// The safety numbers with [userId] (or this account's own, for S10). Throws a [UserFacingError] with the web's
  /// sentence when there are none to compare.
  Future<SafetyNumberView> safetyNumber(String userId) async {
    final self = userId == myId;
    if (!self) {
      try {
        final u = await api.get('/users/${Uri.encodeComponent(userId)}');
        if (u['id'] == userId) feed?.call(u);
      } on ApiError {
        // The record this device has is used (offline): the key manager says if there is none.
      }
    }
    final name = await nameOf(userId);
    try {
      final v = engine.safetyView(userId, _nowD);
      return SafetyNumberView(
        userId: userId,
        name: name,
        groups: v.groups,
        changed: v.changed,
        vouch: v.vouch,
        madeTheLink: v.madeTheLink,
        meAwaiting: v.meAwaiting,
        self: self,
        publicKey: v.publicKey,
        signPublicKey: v.signPublicKey,
      );
    } catch (e) {
      throw UserFacingError(_message(e).replaceAll('{name}', name));
    }
  }

  /// "Numbers match": the key manager accepts the keys [v] showed; for a held person this account may vouch for, the
  /// server is told too, with those same keys. Returns the sentence to show (and whether it is an error). Throws
  /// [KeysMovedError] when their keys changed while the numbers were on screen: nothing is accepted or sent, and the
  /// page loads the new numbers.
  Future<({String text, bool error})> confirm(SafetyNumberView v) async {
    try {
      engine.acceptShown(v.userId, v.publicKey, v.signPublicKey, _nowD);
    } catch (e) {
      notifyListeners();
      throw KeysMovedError(_message(e).replaceAll('{name}', v.name));
    }
    notifyListeners();
    var out = (text: TrustText.verifiedHere(v.name), error: false);
    if (v.vouch) {
      try {
        final r = await api.post('/users/${Uri.encodeComponent(v.userId)}/keys/verify', {'publicKey': v.publicKey});
        out = (
          text: r['everywhere'] == true
              ? TrustText.vouchedEverywhere(v.name)
              : r['verified'] == true
              ? TrustText.vouchedShared(v.name)
              : TrustText.vouchedAlready(v.name),
          error: false,
        );
      } on ApiError catch (e) {
        out = (text: TrustText.vouchFailed(v.name, e.message), error: true);
      }
    }
    await afterTrustChange?.call(v.userId);
    notifyListeners();
    return out;
  }

  // ------------------------------------------------------------------------------------------------ S4, S10

  Future<Verifiers> verifiers() async {
    final r = await api.get('/me/verifiers');
    final servers = {for (final s in await db.select(db.servers).get()) s.id: s.name};
    final people = <Verifier>[];
    for (final x in asList(r['users'])) {
      final u = asMap(x);
      final id = u['id'];
      if (id is! String) continue;
      final dn = u['displayName'];
      final name = dn is String && dn.isNotEmpty ? dn : (u['username'] as String? ?? 'Someone');
      people.add(Verifier(id, name, [for (final s in asList(u['serverIds'])) ?servers[s]]));
    }
    people.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Verifiers(waiting: r['waiting'] == true, people: people);
  }

  TrustSummary summary() => engine.trustSummary(_nowD);

  /// This account waits to be verified somewhere (S3, S4).
  bool get meAwaiting => engine.awaitingVerify(myId);

  static String _message(Object e) {
    final s = e.toString();
    // flutter_rust_bridge's AnyhowException / String errors carry the sentence as is.
    final m = RegExp(r'^(?:AnyhowException\()?(.*?)\)?$', dotAll: true).firstMatch(s);
    return (m?.group(1) ?? s).trim();
  }

  /// The DM's other person (the header slot's tap target).
  Future<String?> dmUser(String dmId) async =>
      (await (db.select(db.dms)..where((t) => t.id.equals(dmId))).getSingleOrNull())?.userId;

  /// For logs and diagnostics only.
  String describe() => jsonEncode({'warnings': warnings.length});
}
