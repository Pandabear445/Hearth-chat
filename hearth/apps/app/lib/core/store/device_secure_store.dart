// The platform keystores behind SecureStore (M4 spec §5.3, plan §4.10), through flutter_secure_storage 11.2.0
// (pinned exactly). How each platform's option meets plan §4.10 ("every secret is sealed under a random device key
// held by the OS"):
//
//  - iOS / macOS: Keychain items with kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly (`first_unlock_this_device`):
//    readable after the first unlock (the notification extension needs that in M5), never in backups or on another
//    device. The shared access group with the NotificationService extension is set from M5, with signing
//    ([appleGroupId]); until then the app's default group.
//  - Android: values encrypted with AES-GCM under a key wrapped by an Android Keystore RSA key (the package's default
//    cipher pair), in the app's private storage. Backups: the manifest turns Android backup off (allowBackup false)
//    and its backup and data-extraction rules exclude every file, for cloud backup and device transfer alike.
//    StrongBox is the Keystore's choice.
//  - Windows: the package writes each value encrypted with DPAPI (CryptProtectData, the current user's key) to a file
//    in the app's data folder. This is plan §4.10's "DPAPI through our own small wrapper" in effect; we keep the
//    package rather than our own wrapper because its code is the same call and is reviewed with every update.
//  - Linux: libsecret (the desktop's Secret Service: GNOME Keyring, KWallet), the collection unlocked with the login.
//
// Values are bytes in SecureStore and strings in the package, so they are stored as base64. Names are kept to
// [A-Za-z0-9._/-] (the Windows file names allow them).
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'secure_store.dart';

class DeviceSecureStore implements ListableSecureStore {
  DeviceSecureStore({String? appleGroupId})
    : _s = FlutterSecureStorage(
        iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device, groupId: appleGroupId),
        mOptions: MacOsOptions(accessibility: KeychainAccessibility.first_unlock_this_device, groupId: appleGroupId),
        aOptions: const AndroidOptions(),
        lOptions: const LinuxOptions(),
        wOptions: const WindowsOptions(),
      );

  final FlutterSecureStorage _s;

  /// Every name the app uses starts with this, so names() never lists another app's (Linux shares one collection).
  static const _ns = 'cindrly/';

  static final _allowed = RegExp(r'^[A-Za-z0-9._/-]+$');

  String _name(String key) {
    if (!_allowed.hasMatch(key)) throw ArgumentError.value(key, 'key', 'not a secure-store name');
    return '$_ns$key';
  }

  @override
  Future<Uint8List?> read(String key) async {
    final v = await _s.read(key: _name(key));
    return v == null ? null : base64Decode(v);
  }

  @override
  Future<void> write(String key, Uint8List value) => _s.write(key: _name(key), value: base64Encode(value));

  @override
  Future<void> delete(String key) => _s.delete(key: _name(key));

  @override
  Future<void> clear() async {
    for (final n in await names()) {
      await delete(n);
    }
  }

  @override
  Future<List<String>> names() async => [
    for (final k in (await _s.readAll()).keys)
      if (k.startsWith(_ns)) k.substring(_ns.length),
  ];
}
