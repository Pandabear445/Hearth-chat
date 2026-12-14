// Plain Dart tests that need no Rust library. The Rust calls are tested in integration_test/ on each platform.
import 'package:cindrly/checks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the smoke-test vector is the one apps/vectors made from e2ee.js', () {
    expect(smokeSaltB64, 'Y2luZHJseS1tMC1zYWx0IQ==');
    expect(smokeAuthKey, hasLength(64));
  });

  test('platformLabel names the system', () {
    expect(platformLabel(), matches(RegExp(r'^(Linux|macOS|Windows|iOS|Android) ')));
  });
}
