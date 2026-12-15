// Which reducer applies which server event (M4 spec §8.3, §8.5). Sync keeps the ordering, tombstones and bootstrap;
// each package registers its reducers here (reducers/lists.dart, messages.dart, trust.dart), so the packages never
// edit sync.dart. A REST response that returns a row goes through the same reducer (`Sync.applyRow`).
import 'sync.dart';

/// Applies one server event's data.
typedef EventReducer = Future<void> Function(Sync sync, Object? data);

/// Applies one row of a kind ('user', 'server', 'dm', 'relationship', 'channelMessage', 'dmMessage').
typedef RowReducer = Future<void> Function(Sync sync, Map<String, dynamic> row);

class SyncRegistry {
  final _events = <String, EventReducer>{};
  final _rows = <String, RowReducer>{};

  void event(String name, EventReducer r) {
    if (_events.containsKey(name)) throw StateError('two reducers for $name');
    _events[name] = r;
  }

  void row(String kind, RowReducer r) {
    if (_rows.containsKey(kind)) throw StateError('two row reducers for $kind');
    _rows[kind] = r;
  }

  EventReducer? eventReducer(String name) => _events[name];
  RowReducer? rowReducer(String kind) => _rows[kind];
  Iterable<String> get events => _events.keys;
}

String? asStr(Object? v) => v is String ? v : null;
int? asInt(Object? v) => v is num ? v.toInt() : null;
Map<String, dynamic> asMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Object?> asList(Object? v) => v is List ? v : const [];
