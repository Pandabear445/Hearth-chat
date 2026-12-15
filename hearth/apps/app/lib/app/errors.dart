// The shared error mapper (M4 spec §5.5): ApiError and AccountError codes into the web client's sentences. Messages
// never include secrets: the server's own message is shown only where the web shows it too.
import '../core/account/account.dart';
import '../core/api/api_error.dart';
import '../core/net/pinning.dart';
import 'contracts/ports.dart';

/// Why this device was signed out, in the web client's words (app.js onSignedOut), or null for nothing to explain
/// (this device's own "Log out").
String? signedOutSentence(String reason) {
  if (reason == 'logged_out' || reason == 'signed_out') return null;
  const why = {
    'password_changed': 'Your password was changed',
    'password_reset': 'Your password was reset',
    '2fa_enabled': 'Two-factor sign-in was turned on',
    'expired': 'Your sign-in expired',
    'account_deleted': 'This account was deleted',
    'suspended': 'This account was suspended',
    'staff': 'A server admin signed you out',
    'token_rotated': 'This sign-in was renewed on another device',
    'revoked': 'This device was signed out from another device',
  };
  return '${why[reason] ?? 'This device was signed out'}. Sign in again.';
}

/// Plain words for any error an action threw.
String describe(Object e) {
  if (e is UserFacingError) return e.message;
  if (e is CertificateProblem) {
    return e.changed
        ? 'This server’s certificate changed since you trusted it.'
        : 'This server’s certificate isn’t trusted by this device.';
  }
  if (e is ApiError) {
    switch (e.kind) {
      case ApiErrorKind.network:
        return 'Couldn’t reach the server. Check your connection and try again.';
      case ApiErrorKind.rateLimited:
        return e.message.isNotEmpty ? e.message : 'Too many tries. Wait a moment and try again.';
      case ApiErrorKind.maintenance:
        return e.message.isNotEmpty ? e.message : 'This server is down for maintenance.';
      case ApiErrorKind.server:
        return 'The server had a problem. Try again in a moment.';
      case ApiErrorKind.signedOut:
        return signedOutSentence(e.code ?? 'expired') ?? 'You were signed out.';
      default:
        return e.message;
    }
  }
  if (e is AccountError) {
    switch (e.code) {
      case 'own_keys':
        return 'This account’s keys don’t match what the server lists. Sign-in was stopped to keep your messages safe.';
      case 'crypto':
        return 'Your keys couldn’t be opened with that password.';
      case 'no_session':
        return 'This device isn’t signed in to that account any more.';
      default:
        return 'Something went wrong (${e.code}).';
    }
  }
  return 'Something went wrong.';
}
