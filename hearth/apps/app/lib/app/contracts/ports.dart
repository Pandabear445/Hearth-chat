// Ports between packages (M4 spec §8.3). A package implements one and registers it with Session.provide at session
// start; others reach it with session.service<T>(). SHELL registers the stubs below first, so every screen works
// before the implementing package lands (the stubs never claim more trust than "unknown").
import 'package:flutter/widgets.dart';

import '../../src/rust/api/trust.dart' show UserTrust;
import 'nav.dart';

export '../../src/rust/api/trust.dart' show UserTrust;

/// A conversation's encryption badge and composer gate, as TRUST decides from KeyStore.
class ConversationTrust {
  const ConversationTrust({required this.badge, this.composerBlocked});

  /// "End-to-end encrypted", "Key changed", "Not verified", or null for no badge.
  final String? badge;

  /// Why sending is blocked here, or null.
  final String? composerBlocked;

  static const unknown = ConversationTrust(badge: null);
}

/// binding.js: what to flag on a message whose binding did not check out.
enum BindingFlag { mismatch, unbound }

/// Trust, for display. TRUST implements (from KeyStore, through KeyRunner); SHELL ships [StubTrustPort].
abstract class TrustPort {
  Stream<UserTrust> watchUser(String userId);
  Stream<ConversationTrust> watchConversation(ConversationRef c);
  Stream<bool> watchHeld(String serverId, String userId);
  Stream<BindingFlag?> bindingFlag(String messageId);
}

class StubTrustPort implements TrustPort {
  const StubTrustPort();
  @override
  Stream<UserTrust> watchUser(String userId) => Stream.value(UserTrust.unverified);
  @override
  Stream<ConversationTrust> watchConversation(ConversationRef c) => Stream.value(ConversationTrust.unknown);
  @override
  Stream<bool> watchHeld(String serverId, String userId) => Stream.value(false);
  @override
  Stream<BindingFlag?> bindingFlag(String messageId) => Stream.value(null);
}

/// Trust actions others start (a profile card's "Verify encryption"). TRUST implements.
abstract class TrustActions {
  Future<void> openSafetyNumber(String userId);
}

/// Opens the safety-number overlay; TRUST registers the page for SafetyLocation.
class NavTrustActions implements TrustActions {
  NavTrustActions(this.nav);
  final Nav nav;
  @override
  Future<void> openSafetyNumber(String userId) async => nav.openOverlay(SafetyLocation(userId));
}

/// Blocking and reporting. TRUST implements; LISTS and MESSAGES call.
abstract class ModerationActions {
  Future<void> block(String userId);
  Future<void> unblock(String userId);
  Future<void> report({String? messageId, String? userId});
  Stream<bool> isBlocked(String userId);
}

class StubModerationActions implements ModerationActions {
  const StubModerationActions();
  static Never _no() => throw const UserFacingError('This isn’t available in this version yet.');
  @override
  Future<void> block(String userId) async => _no();
  @override
  Future<void> unblock(String userId) async => _no();
  @override
  Future<void> report({String? messageId, String? userId}) async => _no();
  @override
  Stream<bool> isBlocked(String userId) => Stream.value(false);
}

enum FilterAction { none, hide, blur }

/// The word filter's answer for one message (cindrly-filter decides).
class FilterVerdict {
  const FilterVerdict(this.action, {this.by});
  final FilterAction action;

  /// "me" or the server id whose list matched.
  final String? by;
  static const none = FilterVerdict(FilterAction.none);
}

/// The word filter. TRUST implements; MESSAGES asks per message.
abstract class ContentFilterPort {
  FilterVerdict check(String messageId, String text, String? serverId);

  /// Fires when lists change (messages re-check).
  Listenable get changed;
}

class StubContentFilter implements ContentFilterPort {
  StubContentFilter();
  final _changed = ChangeNotifier();
  @override
  FilterVerdict check(String messageId, String text, String? serverId) => FilterVerdict.none;
  @override
  Listenable get changed => _changed;
}

/// List-side actions others need (open a DM from a profile card in the message list, mark read). LISTS implements.
abstract class ListsActions {
  Future<void> openDm(String userId);
  Future<void> markRead(ConversationRef c, String messageId);

  /// "Mark as read" (the unread bar, the header menu): everything up to the newest message, threads included.
  Future<void> markConversationRead(ConversationRef c);
}

class StubListsActions implements ListsActions {
  const StubListsActions();
  @override
  Future<void> openDm(String userId) async => throw const UserFacingError('This isn’t available in this version yet.');
  @override
  Future<void> markRead(ConversationRef c, String messageId) async {}
  @override
  Future<void> markConversationRead(ConversationRef c) async {}
}

/// A step-up that succeeded: the proof a sensitive request carries (password key, and a code or ticket).
class StepUpProof {
  const StepUpProof({required this.authKey, this.totp, this.ticket});
  final String authKey;
  final String? totp;
  final String? ticket;

  Map<String, dynamic> body([String field = 'authKey']) => {
    field: authKey,
    if (totp != null) 'totp': totp,
    if (ticket != null) 'stepUpTicket': ticket,
  };
}

/// A8: asks for the password (+ a two-factor code when on) for a sensitive action. SHELL implements
/// (features/auth/step_up_dialog.dart); null when cancelled.
abstract class StepUp {
  Future<StepUpProof?> ask(BuildContext context, {required String reason});
}

/// An error whose message is already in plain words for people (spec §5.5).
class UserFacingError implements Exception {
  const UserFacingError(this.message);
  final String message;
  @override
  String toString() => message;
}
