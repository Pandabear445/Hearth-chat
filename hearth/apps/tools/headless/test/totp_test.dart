import 'dart:convert';
import 'dart:typed_data';

import 'package:cindrly_headless/totp.dart';
import 'package:test/test.dart';

void main() {
  test('RFC 6238 SHA-1 vectors (6 digits)', () {
    final key = Uint8List.fromList(utf8.encode('12345678901234567890'));
    expect(codeAtStep(key, 59 ~/ 30), '287082');
    expect(codeAtStep(key, 1111111109 ~/ 30), '081804');
    expect(codeAtStep(key, 1234567890 ~/ 30), '005924');
    expect(codeAtStep(key, 2000000000 ~/ 30), '279037');
  });

  test('base32', () {
    expect(utf8.decode(base32Decode('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ')), '12345678901234567890');
    expect(() => base32Decode('1!'), throwsFormatException);
  });

  test('fresh codes use each step once, within the server window', () async {
    final s = TotpSource('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ');
    final a = await s.next();
    final b = await s.next();
    final c = await s.next();
    expect({a, b, c}, hasLength(3));
  });
}
