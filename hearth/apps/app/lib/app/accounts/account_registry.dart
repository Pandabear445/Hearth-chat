// The accounts signed in on this device (M4 spec §5.3): a small JSON file in the app support directory with no
// secrets in it, at most [maxAccounts]. Each account's own database, secure-store part and connection are opened by
// SessionManager from its [AccountEntry.accountKey].
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

const maxAccounts = 5;

class AccountEntry {
  const AccountEntry({
    required this.accountKey,
    required this.origin,
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarHash,
  });

  final String accountKey;

  /// The server's base URL (scheme://host[:port]).
  final String origin;
  final String userId;
  final String username;
  final String? displayName;
  final String? avatarHash;

  Uri get originUri => Uri.parse(origin);
  String get host => originUri.hasPort ? '${originUri.host}:${originUri.port}' : originUri.host;
  String get shownName => (displayName == null || displayName!.isEmpty) ? username : displayName!;

  Map<String, Object?> toJson() => {
    'accountKey': accountKey,
    'origin': origin,
    'userId': userId,
    'username': username,
    if (displayName != null) 'displayName': displayName,
    if (avatarHash != null) 'avatarHash': avatarHash,
  };

  static AccountEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final k = j['accountKey'], o = j['origin'], u = j['userId'], n = j['username'];
    if (k is! String || o is! String || u is! String || n is! String) return null;
    return AccountEntry(
      accountKey: k,
      origin: o,
      userId: u,
      username: n,
      displayName: j['displayName'] is String ? j['displayName'] as String : null,
      avatarHash: j['avatarHash'] is String ? j['avatarHash'] as String : null,
    );
  }

  AccountEntry copyWith({String? displayName, String? avatarHash, String? username}) => AccountEntry(
    accountKey: accountKey,
    origin: origin,
    userId: userId,
    username: username ?? this.username,
    displayName: displayName ?? this.displayName,
    avatarHash: avatarHash ?? this.avatarHash,
  );
}

const _b32 = 'abcdefghijklmnopqrstuvwxyz234567';

/// base32(sha256(origin + "\n" + userId))[0..16] (lower case, so it is also a safe directory name).
String accountKeyFor(String origin, String userId) {
  final d = sha256.convert(utf8.encode('$origin\n$userId')).bytes;
  final out = StringBuffer();
  var buf = 0, bits = 0;
  for (final b in d) {
    buf = (buf << 8) | b;
    bits += 8;
    while (bits >= 5 && out.length < 16) {
      out.write(_b32[(buf >> (bits - 5)) & 31]);
      bits -= 5;
    }
    buf &= (1 << bits) - 1;
    if (out.length >= 16) break;
  }
  return out.toString();
}

/// The list, its order (the active account first) and the file it lives in.
class AccountRegistry extends ChangeNotifier {
  AccountRegistry(this.file);

  /// null: in memory only (tests).
  final File? file;
  final List<AccountEntry> _accounts = [];
  String? _active;

  List<AccountEntry> get accounts => List.unmodifiable(_accounts);
  String? get activeKey => _active;
  AccountEntry? get active => _accounts.where((a) => a.accountKey == _active).firstOrNull;
  bool get full => _accounts.length >= maxAccounts;

  Future<void> load() async {
    final f = file;
    if (f == null || !await f.exists()) return;
    try {
      final j = jsonDecode(await f.readAsString());
      _accounts
        ..clear()
        ..addAll([for (final a in (j is Map ? j['accounts'] : null) as List? ?? const []) ?AccountEntry.fromJson(a)]);
      final act = j is Map ? j['active'] : null;
      _active = act is String && _accounts.any((a) => a.accountKey == act) ? act : _accounts.firstOrNull?.accountKey;
    } catch (_) {
      // A damaged file lists no accounts; their data stays on disk until signed in again.
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'active': _active,
        'accounts': [for (final a in _accounts) a.toJson()],
      }),
    );
    await tmp.rename(f.path);
  }

  /// Adds or updates an account and makes it the active one.
  Future<void> put(AccountEntry e) async {
    final i = _accounts.indexWhere((a) => a.accountKey == e.accountKey);
    if (i >= 0) {
      _accounts[i] = e;
    } else {
      if (full) throw StateError('at most $maxAccounts accounts');
      _accounts.add(e);
    }
    _active = e.accountKey;
    await _save();
    notifyListeners();
  }

  Future<void> setActive(String accountKey) async {
    if (!_accounts.any((a) => a.accountKey == accountKey)) return;
    _active = accountKey;
    await _save();
    notifyListeners();
  }

  Future<void> remove(String accountKey) async {
    _accounts.removeWhere((a) => a.accountKey == accountKey);
    if (_active == accountKey) _active = _accounts.firstOrNull?.accountKey;
    await _save();
    notifyListeners();
  }
}
