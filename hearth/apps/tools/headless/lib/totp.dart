// RFC 6238 TOTP (SHA-1, 6 digits, 30 s), as the server's accounts.js checks it, for the test client's own
// two-factor codes.
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

Uint8List base32Decode(String s) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final out = <int>[];
  var bits = 0;
  var value = 0;
  for (final ch in s.toUpperCase().replaceAll(RegExp(r'[\s=]'), '').split('')) {
    final i = alphabet.indexOf(ch);
    if (i < 0) throw FormatException('not base32: $ch');
    value = (value << 5) | i;
    bits += 5;
    if (bits >= 8) {
      out.add((value >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return Uint8List.fromList(out);
}

String codeAtStep(Uint8List key, int step) {
  final msg = ByteData(8)..setUint64(0, step);
  final h = Hmac(sha1, key).convert(msg.buffer.asUint8List()).bytes;
  final o = h[h.length - 1] & 0x0f;
  final n = ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return (n % 1000000).toString().padLeft(6, '0');
}

int stepNow([DateTime? now]) => (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 30000;

/// Fresh codes for one secret: a code works once, and the server takes the steps just before and after this one
/// (accounts.js totpOk), so each call uses the next step not used yet, waiting only when all three are used.
class TotpSource {
  TotpSource(String secret) : key = base32Decode(secret);
  final Uint8List key;
  int _last = 0;

  Future<String> next() async {
    while (true) {
      final now = stepNow();
      final step = (now - 1) > _last + 1 ? now - 1 : _last + 1;
      if (step <= now + 1) {
        _last = step;
        return codeAtStep(key, step);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }
}
