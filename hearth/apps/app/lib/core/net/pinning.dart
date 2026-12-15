// Certificate pinning for servers whose certificate the system does not trust (M4 spec §5.3, A2/A3; the M3 TODO in
// api/transport.dart). One dart:io HttpClient per origin, handed to both the REST transport and the realtime socket
// (WebSocket.connect(customClient:)), so both follow the same rule:
//
//  - a certificate the system trusts is accepted as the system says, and never pinned;
//  - one it does not trust is accepted only if the SHA-256 of its SubjectPublicKeyInfo equals the pin for that origin;
//  - with no pin, the connection fails and [PinnedClients.problems] says which key was presented (A2: the person may
//    trust it, which pins it); with a different pin, it fails the same way and the problem is a change (A3: blocking,
//    no "continue").
//
// The SPKI is found and hashed in Rust (cindrly-ffi api/net.rs cert_spki_sha256, a fuzzed DER reader); this file only
// compares the hex strings. Pins are not secret but must not be changed behind the person's back, so they live in the
// app-level secure store.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../store/secure_store.dart';

/// SHA-256 of a DER certificate's SubjectPublicKeyInfo, 64 lowercase hex digits; throws for a malformed certificate.
typedef SpkiHasher = String Function(Uint8List der);

/// What went wrong with a server's certificate.
class CertificateProblem implements Exception {
  const CertificateProblem({required this.origin, required this.presented, this.pinned});

  /// scheme://host:port
  final String origin;

  /// The presented certificate's SPKI SHA-256 (hex), or '' when the certificate could not be read at all.
  final String presented;

  /// The pin this origin has; null when it has none (first sight: A2).
  final String? pinned;

  /// A pinned origin presented a different key (A3).
  bool get changed => pinned != null;

  @override
  String toString() => changed
      ? 'CertificateProblem($origin: the certificate changed)'
      : 'CertificateProblem($origin: not trusted by this system)';
}

/// Where pins are kept: origin -> SPKI SHA-256 hex.
abstract class PinStore {
  Future<String?> read(String origin);
  Future<void> write(String origin, String spkiHex);
  Future<void> forget(String origin);
}

class SecurePinStore implements PinStore {
  SecurePinStore(this.store);
  final SecureStore store;
  static String _key(String origin) => 'tls.pin.${base64Url.encode(utf8.encode(origin)).replaceAll('=', '')}';

  @override
  Future<String?> read(String origin) => store.readText(_key(origin));
  @override
  Future<void> write(String origin, String spkiHex) => store.writeText(_key(origin), spkiHex);
  @override
  Future<void> forget(String origin) => store.delete(_key(origin));
}

class MemoryPinStore implements PinStore {
  final pins = <String, String>{};
  @override
  Future<String?> read(String origin) async => pins[origin];
  @override
  Future<void> write(String origin, String spkiHex) async => pins[origin] = spkiHex;
  @override
  Future<void> forget(String origin) async => pins.remove(origin);
}

/// The origin of a URL as pins are keyed: lower-case scheme and host, explicit port.
String originOf(Uri u) {
  final scheme = u.scheme.toLowerCase();
  final port = u.hasPort ? u.port : (scheme == 'https' || scheme == 'wss' ? 443 : 80);
  final s = scheme == 'wss' ? 'https' : (scheme == 'ws' ? 'http' : scheme);
  return '$s://${u.host.toLowerCase()}:$port';
}

/// The decision the HttpClient's badCertificateCallback makes (pure, so it is tested without sockets).
/// Returns the problem, or null when the certificate is accepted.
CertificateProblem? judgeCertificate({
  required String origin,
  required Uint8List der,
  required String? pin,
  required SpkiHasher hash,
}) {
  String presented;
  try {
    presented = hash(der);
  } catch (_) {
    return CertificateProblem(origin: origin, presented: '', pinned: pin);
  }
  if (pin != null && _equal(pin, presented)) return null;
  return CertificateProblem(origin: origin, presented: presented, pinned: pin);
}

bool _equal(String a, String b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return d == 0;
}

/// One HttpClient per origin with the pin rule above.
class PinnedClients {
  PinnedClients({required this.pins, required this.hash, HttpClient Function()? makeClient})
    : _make = makeClient ?? HttpClient.new;

  final PinStore pins;
  final SpkiHasher hash;
  final HttpClient Function() _make;
  final _clients = <String, HttpClient>{};
  final _pinCache = <String, String?>{};
  final _last = <String, CertificateProblem>{};
  final _problems = StreamController<CertificateProblem>.broadcast();

  /// Every refused certificate, as it happens.
  Stream<CertificateProblem> get problems => _problems.stream;

  /// The last refused certificate for [origin] (the server picker reads it after a failed /config).
  CertificateProblem? lastProblem(Uri url) => _last[originOf(url)];

  /// [lastProblem], cleared: the caller handles it now, so a later unrelated failure is not mistaken for it.
  CertificateProblem? takeProblem(Uri url) => _last.remove(originOf(url));

  /// The client for [url]'s origin, with its pin loaded.
  Future<HttpClient> clientFor(Uri url) async {
    final origin = originOf(url);
    final have = _clients[origin];
    if (have != null) return have;
    _pinCache[origin] = await pins.read(origin);
    final c = _make();
    c.badCertificateCallback = (cert, host, port) {
      // The callback is per client and each client serves one origin; a redirect elsewhere is refused.
      if (originOf(Uri(scheme: 'https', host: host, port: port)) != origin) return false;
      final p = judgeCertificate(origin: origin, der: cert.der, pin: _pinCache[origin], hash: hash);
      if (p == null) return true;
      _last[origin] = p;
      _problems.add(p);
      return false;
    };
    _clients[origin] = c;
    return c;
  }

  /// A2 "Trust this server": pins [spkiHex] for [url]'s origin. The next connection uses it.
  Future<void> trust(Uri url, String spkiHex) async {
    final origin = originOf(url);
    await pins.write(origin, spkiHex);
    _pinCache[origin] = spkiHex;
    _last.remove(origin);
  }

  /// Settings → Accounts → "Forget the certificate" (the only way past A3).
  Future<void> forget(Uri url) async {
    final origin = originOf(url);
    await pins.forget(origin);
    _pinCache[origin] = null;
    _last.remove(origin);
  }

  Future<String?> pinFor(Uri url) => pins.read(originOf(url));

  void close() {
    for (final c in _clients.values) {
      c.close(force: true);
    }
    _clients.clear();
    _problems.close();
  }
}
