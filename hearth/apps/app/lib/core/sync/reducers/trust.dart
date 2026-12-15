// TRUST's reducers (M4 spec §8.5): key states and the word filter's sync. The KeyRunner takes `keys:state` (through
// Sync.onKeyState) and user records (Sync.eventObservers); the word filter service reloads on the two below.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;

import '../../store/database.dart';
import '../registry.dart';

void registerTrustReducers(SyncRegistry r) {
  r.event('keys:state', (sync, data) async => sync.onKeyState?.call(asMap(data)));
  // The own list changed (another device): its version, so the filter service knows whether to reload.
  r.event('wordfilter:changed', (sync, data) async {
    final at = asMap(data)['updatedAt'];
    if (at is num) await sync.db.setMeta('wordfilter.changedAt', '${at.toInt()}');
  });
  // A server's suggested list: kept in its record, as /bootstrap sends it.
  r.event('server:wordfilter', (sync, data) async {
    final d = asMap(data);
    final sid = asStr(d['serverId']);
    if (sid == null) return;
    final row = await (sync.db.select(sync.db.servers)..where((t) => t.id.equals(sid))).getSingleOrNull();
    if (row == null) return;
    Map<String, dynamic> j;
    try {
      j = asMap(jsonDecode(row.json));
    } catch (_) {
      j = {};
    }
    j['wordFilter'] = d['wordFilter'];
    await (sync.db.update(
      sync.db.servers,
    )..where((t) => t.id.equals(sid))).write(ServersCompanion(json: Value(jsonEncode(j))));
  });
}
