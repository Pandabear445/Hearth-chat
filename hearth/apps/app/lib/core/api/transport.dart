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
