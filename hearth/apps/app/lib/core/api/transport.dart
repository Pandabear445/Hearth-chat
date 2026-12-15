// The HTTP layer under ApiClient, behind an interface so tests can answer requests without a server and the app can
// put certificate pinning into the dart:io client it hands over.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class HttpReply {
  HttpReply(this.status, this.body, [this.headers = const {}]);
  final int status;
  final String body;

  /// Lower-case header names.
  final Map<String, String> headers;
}

/// The transport policy for every connection to a server (REST and the realtime socket): https/wss only, so the
/// Bearer token, password keys (authKey) and two-factor codes never go in cleartext. Plain http is allowed only to
/// this machine (loopback: the test servers) or with [allowInsecure] (a debug build pointed at a LAN server).
/// Throws ArgumentError otherwise.
///
/// TODO(M4): certificate pinning (proposal-kmp.md). Until then IoTransport and ioConnector trust the platform's
/// store; the app must hand them the pinned HttpClient once it exists.
void requireSecureBase(Uri base, {bool allowInsecure = false}) {
  if (allowInsecure) return;
  final scheme = base.scheme.toLowerCase();
  if (scheme == 'https' || scheme == 'wss') return;
  if ((scheme == 'http' || scheme == 'ws') && isLoopbackHost(base.host)) return;
  throw ArgumentError.value(
    '$base',
    'base',
    'not https: the session token and password keys would be sent in cleartext',
  );
}

/// 127.0.0.0/8, ::1 and localhost.
bool isLoopbackHost(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' || h == '::1' || h == '[::1]') return true;
  final parts = h.split('.');
  return parts.length == 4 && parts.first == '127' && parts.every((x) => int.tryParse(x) != null);
}

abstract class HttpTransport {
  Future<HttpReply> send(String method, Uri url, Map<String, String> headers, String? body);
  void close();
}

/// dart:io's HttpClient. [client] can be one with a custom SecurityContext / badCertificateCallback (pinning).
class IoTransport implements HttpTransport {
  IoTransport({HttpClient? client, this.timeout = const Duration(seconds: 30)}) : _client = client ?? HttpClient();

  final HttpClient _client;
  final Duration timeout;

  @override
  Future<HttpReply> send(String method, Uri url, Map<String, String> headers, String? body) async {
    final req = await _client.openUrl(method, url).timeout(timeout);
    headers.forEach(req.headers.set);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(body));
    }
    final res = await req.close().timeout(timeout);
    final text = await res.transform(utf8.decoder).join().timeout(timeout);
    final h = <String, String>{};
    res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(','));
    return HttpReply(res.statusCode, text, h);
  }

  @override
  void close() => _client.close(force: true);
}
