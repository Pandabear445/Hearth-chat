// The server's error replies ({error, code, codeUsed} with Retry-After on a 429), as one exception type the app can
// act on. Pure Dart: no Flutter, so the headless client (apps/tools/headless) uses it too.

/// A failed API call: the HTTP status, the server's machine-readable code (when it sent one) and its message.
class ApiError implements Exception {
  ApiError(this.status, this.message, {this.code, this.retryAfter, this.codeUsed = false, this.authRoute = false});

  /// 0 when the request never got an answer (no network, TLS failure, timeout).
  final int status;
  final String message;

  /// The server's `code`: need_2fa, bad_2fa, bad_password, captcha, captcha_harder, rate_limited, signed_out,
  /// suspended, maintenance, ip_banned, keys_unverified, ... (see [ApiErrorKind]).
  final String? code;

  /// Seconds to wait before trying again (a 429's Retry-After).
  final int? retryAfter;

  /// The two-factor code or step-up ticket sent was used up: ask for a new one, never send it again.
  final bool codeUsed;

  /// The request was to /auth/* (sign-in, sign-up): its 401 without a code is a wrong password, not a lost session.
  final bool authRoute;

  ApiErrorKind get kind => classify(status, code, authRoute: authRoute);

  /// The session is gone (expired, revoked, signed out elsewhere): drop the token and show sign-in.
  bool get signedOut => kind == ApiErrorKind.signedOut;

  /// Ask for a two-factor code (and resend the request with it).
  bool get needsCode => code == 'need_2fa';

  @override
  String toString() => 'ApiError($status${code == null ? '' : ' $code'}: $message)';

  static ApiErrorKind classify(int status, String? code, {bool authRoute = false}) {
    switch (code) {
      case 'signed_out':
        return ApiErrorKind.signedOut;
      case 'need_2fa':
      case 'bad_2fa':
        return ApiErrorKind.twoFactor;
      case 'bad_password':
        return ApiErrorKind.password;
      case 'captcha':
      case 'captcha_harder':
        return ApiErrorKind.captcha;
      case 'rate_limited':
        return ApiErrorKind.rateLimited;
      case 'maintenance':
        return ApiErrorKind.maintenance;
      case 'suspended':
      case 'ip_banned':
        return ApiErrorKind.blocked;
    }
    if (status == 0) return ApiErrorKind.network;
    if (status == 401 && authRoute) return ApiErrorKind.password;
    if (status == 401) return ApiErrorKind.signedOut;
    if (status == 429) return ApiErrorKind.rateLimited;
    if (status == 503) return ApiErrorKind.maintenance;
    if (status >= 500) return ApiErrorKind.server;
    return ApiErrorKind.refused;
  }
}

/// What the app does about an [ApiError].
enum ApiErrorKind {
  /// No answer: retry later, keep the session.
  network,

  /// The session ended: sign out this device.
  signedOut,

  /// Ask for (another) two-factor code.
  twoFactor,

  /// The password was wrong (sign-in or step-up).
  password,

  /// The robot check failed or the server wants a harder one.
  captcha,

  /// Too many tries: wait [ApiError.retryAfter] seconds.
  rateLimited,

  /// The server is in maintenance: poll /config.
  maintenance,

  /// The account or network is suspended or banned.
  blocked,

  /// The server had a problem.
  server,

  /// The server refused this request (bad input, not allowed): show the message.
  refused,
}
