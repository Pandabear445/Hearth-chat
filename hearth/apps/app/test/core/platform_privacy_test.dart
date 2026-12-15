// The platform projects keep decrypted screens out of snapshots and every file out of backups (no runner here to
// see it happen; the settings themselves are checked).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String read(String p) => File(p).readAsStringSync();

  test('Android: FLAG_SECURE, backup off, and rules that exclude every file', () {
    expect(read('android/app/src/main/kotlin/app/hearth/mobile/MainActivity.kt'), contains('FLAG_SECURE'));
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
    final rules = read('android/app/src/main/res/xml/data_extraction_rules.xml');
    for (final part in ['cloud-backup', 'device-transfer']) {
      final body = RegExp('<$part>(.*?)</$part>', dotAll: true).firstMatch(rules)!.group(1)!;
      for (final d in ['root', 'file', 'database', 'sharedpref', 'external']) {
        expect(body, contains('<exclude domain="$d" path="." />'), reason: '$part $d');
      }
    }
  });

  test('iOS: windows are covered while the app is inactive (App Switcher snapshot)', () {
    final d = read('ios/Runner/AppDelegate.swift');
    expect(d, contains('UIScene.willDeactivateNotification'));
    expect(d, contains('UIScene.didActivateNotification'));
  });
}
