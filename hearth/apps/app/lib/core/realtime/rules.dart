// The web client's reconnect and sign-out rules (public/js/conn.js) plus socket.io-client's backoff, as plain
// functions so they are unit-tested. The same rules as the Rust test client (cindrly-bot sio.rs `rules`).
//
//   * Only the server saying so signs this device out: 'session:revoked' (any reason but token_rotated), or a refused
//     connection ('unauthorized') when no new token turns up within 15 s.
//   * 'session:revoked' {reason: token_rotated}: this device got a new token (2FA turned on, password changed here);
//     reconnect with it as soon as it is there.
//   * The server dropped the socket ('io server disconnect'): reconnect after 2 s, or 10 s if it sent 'flood' first.
//   * Any other refusal (maintenance, too_many_connections, rate_limited): try again after 10 s.
//   * Lost connection (transport close / error, ping timeout): socket.io-client's backoff, 1 s doubling to 5 s, with
//     ±50 % jitter; the count starts again after a successful connection.
//   * A REST call answering 401 signed_out also signs out (ApiClient.signedOut).

const retryMs = 2000;
const tokenWait = Duration(seconds: 15);

sealed class Next {
  const Next();
}

class Reconnect extends Next {
  const Reconnect(this.after);
  final Duration after;
  @override
  bool operator ==(Object other) => other is Reconnect && other.after == after;
  @override
  int get hashCode => after.hashCode;
  @override
  String toString() => 'Reconnect(${after.inMilliseconds} ms)';
}

class SignOut extends Next {
  const SignOut(this.reason);
  final String reason;
  @override
  bool operator ==(Object other) => other is SignOut && other.reason == reason;
  @override
  int get hashCode => reason.hashCode;
  @override
  String toString() => 'SignOut($reason)';
}

/// Wait up to [tokenWait] for a new token, then reconnect with it; sign out if none comes.
class AwaitToken extends Next {
  const AwaitToken();
  @override
  bool operator ==(Object other) => other is AwaitToken;
  @override
  int get hashCode => 1;
  @override
  String toString() => 'AwaitToken';
}

/// socket.io-client's default backoff: 1 s doubling up to 5 s, each with up to 50 % random jitter ([jitter] in 0..1).
Duration backoff(int attempt, double jitter) {
  final base = (1000 * (1 << attempt.clamp(0, 16))).clamp(0, 5000).toDouble();
  final deviation = (jitter.clamp(0.0, 1.0) * 2 - 1) * 0.5 * base;
  return Duration(milliseconds: (base + deviation).clamp(0, 5000).round());
}

Next onRevoked(String reason) => reason == 'token_rotated' ? const AwaitToken() : SignOut(reason);

Next onConnectError(String message) =>
    message == 'unauthorized' ? const AwaitToken() : const Reconnect(Duration(milliseconds: retryMs * 5));

Next onDisconnect(String reason, {required bool flooded, required int attempt, required double jitter}) {
  if (reason == 'io server disconnect') {
    return Reconnect(Duration(milliseconds: flooded ? retryMs * 5 : retryMs));
  }
  return Reconnect(backoff(attempt, jitter));
}

/// After [AwaitToken]: reconnect if the token changed since the one that was refused, else sign out.
Next afterTokenWait(String? refused, String? now, String reason) =>
    (now != null && now.isNotEmpty && now != refused) ? const Reconnect(Duration.zero) : SignOut(reason);
