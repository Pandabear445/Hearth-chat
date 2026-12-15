// Where secrets live: the session token, this device's private keys (identity, signing, post-quantum seed) and the
// local database's SQLCipher key. On a device this is the platform keystore (Keychain, Android Keystore, DPAPI /
// libsecret), wired up with the UI in a later milestone; tests and the headless client use the in-memory one.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

abstract class SecureStore {
  Future<Uint8List?> read(String key);
  Future<void> write(String key, Uint8List value);
  Future<void> delete(String key);

  /// Removes everything (signing out of the account on this device).
  Future<void> clear();
}

extension SecureStoreText on SecureStore {
  Future<String?> readText(String key) async {
    final b = await read(key);
    return b == null ? null : utf8.decode(b);
  }

  Future<void> writeText(String key, String value) => write(key, Uint8List.fromList(utf8.encode(value)));

  /// The local database's key: made once (32 random bytes) and kept here.
  Future<Uint8List> databaseKey() async {
    final have = await read(SecureKeys.databaseKey);
    if (have != null && have.length == 32) return have;
    final r = Random.secure();
    final k = Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)));
    await write(SecureKeys.databaseKey, k);
    return k;
  }
}

/// The secure store's names.
class SecureKeys {
  static const databaseKey = 'db.key';
  static const token = 'session.token';
  static const identity = 'keys.identity'; // P-256 PKCS#8
  static const signing = 'keys.signing'; // signing key PKCS#8
  static const pqSeed = 'keys.pq'; // ML-KEM 64-byte seed
  static String deviceNote(String username) => 'device.${username.toLowerCase()}';
}

class InMemorySecureStore implements SecureStore {
  final _m = <String, Uint8List>{};

  @override
  Future<Uint8List?> read(String key) async {
    final v = _m[key];
    return v == null ? null : Uint8List.fromList(v);
  }

  @override
  Future<void> write(String key, Uint8List value) async => _m[key] = Uint8List.fromList(value);

  @override
  Future<void> delete(String key) async => _m.remove(key);

  @override
  Future<void> clear() async => _m.clear();

  Iterable<String> get keys => _m.keys;
}
