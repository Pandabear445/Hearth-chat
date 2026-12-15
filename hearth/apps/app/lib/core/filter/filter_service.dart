// TRUST's word filter (M4 spec §2.5 S8, §6.7): wordfilter-app.js over cindrly-filter. The own list is sealed with
// the personal vault key (in Rust) and synced through GET/PUT /me/word-filter; servers' suggested lists come with
// their records and `server:wordfilter`. Matching is cindrly-filter's; this keeps the lists and answers MESSAGES.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../app/contracts/contracts.dart';
import '../../src/rust/api/filter.dart' as rf;
import '../api/api_client.dart';
import '../api/api_error.dart';
import '../store/database.dart';
import '../sync/registry.dart';

/// cindrly-filter's limits (wordfilter.js LIMITS).
const filterMaxEntries = 200;

/// wordfilter-app.js HOW.
const filterHow =
    '“cat” catches Cat and CAT but not category. A * stands for any letters inside a word: “cat*” also catches '
    'category, “*cat” catches bobcat. Chinese, Japanese and Thai entries match inside longer runs of text. Accents, '
    'look-alike letters, formatting, invisible characters, spaced-out (c a t) and stretched letters (caaat) don’t get '
    'around it, but a letter written just twice is another word (“god” doesn’t catch “good”, so “caat” isn’t cat): '
    'add that spelling if it matters.';

/// cindrly-filter's TOO_COSTLY match.
const filterTooCostly = '…';

/// Words for a verdict on a folded row or blurred message (wordfilter-app.js filterLabel).
String filterLabel(FilterVerdict v) =>
    '${v.action == FilterAction.blur ? 'Blurred' : 'Hidden'} by ${v.by == 'me' ? 'your' : 'this server’s'} word filter';

/// The "Try it" line (wordfilter-app.js tryIt).
String tryItLine(String? hit, {required bool blur}) {
  final done = blur ? 'Blurred' : 'Hidden';
  if (hit == null) return 'Not filtered: nothing on the list matches.';
  if (hit == filterTooCostly) {
    return '$done: it would take too long to check against this list, so it counts as a match.';
  }
  return '$done: it matches “$hit”.';
}

class FilterEntryProblem {
  const FilterEntryProblem(this.entry, this.error);
  final String entry;
  final String error;
  String get line => entry.isEmpty ? error : '“$entry”: $error';
}

class ParsedList {
  const ParsedList(this.entries, this.errors);
  final List<String> entries;
  final List<FilterEntryProblem> errors;
}

/// A compiled set of lists.
abstract class FilterMatcher {
  FilterVerdict check(String text);
}

/// The parts of cindrly-filter the service uses: the Rust core in the app, a stand-in in tests without it.
abstract class FilterCore {
  FilterMatcher compile(List<Map<String, Object?>> lists);
  ParsedList parse(String input);
  String? tryIt(List<String> entries, String text);
  String seal(Uint8List identity, String myId, String bodyJson);
  String unseal(Uint8List identity, String myId, String sealed);
}

class RustFilterCore implements FilterCore {
  const RustFilterCore();
  @override
  FilterMatcher compile(List<Map<String, Object?>> lists) => _RustMatcher(rf.WordFilter(listsJson: jsonEncode(lists)));
  @override
  ParsedList parse(String input) {
    final p = rf.filterParseList(input: input);
    return ParsedList(p.entries, [for (final e in p.errors) FilterEntryProblem(e.entry, e.error)]);
  }

  @override
  String? tryIt(List<String> entries, String text) => rf.filterTry(entries: entries, text: text);
  @override
  String seal(Uint8List identity, String myId, String bodyJson) =>
      rf.filterSeal(identityPkcs8: identity, myId: myId, bodyJson: bodyJson);
  @override
  String unseal(Uint8List identity, String myId, String sealed) =>
      rf.filterUnseal(identityPkcs8: identity, myId: myId, sealed: sealed);
}

class _RustMatcher implements FilterMatcher {
  _RustMatcher(this.f);
  final rf.WordFilter f;
  @override
  FilterVerdict check(String text) {
    final v = f.check(text: text);
    return switch (v.action) {
      rf.FilterAction.none => FilterVerdict.none,
      rf.FilterAction.hide_ => FilterVerdict(FilterAction.hide, by: v.by),
      rf.FilterAction.blur => FilterVerdict(FilterAction.blur, by: v.by),
    };
  }
}

/// The own list as it is used.
class OwnFilter {
  const OwnFilter({this.words = const [], this.action = 'hide', this.off = const []});
  final List<String> words;
  final String action;

  /// Servers whose suggested list is off for this account.
  final List<String> off;
  static const empty = OwnFilter();

  OwnFilter copyWith({List<String>? words, String? action, List<String>? off}) =>
      OwnFilter(words: words ?? this.words, action: action ?? this.action, off: off ?? this.off);
}

/// A server's suggested list (its record's wordFilter).
class ServerFilter {
  const ServerFilter(this.serverId, this.name, this.words, this.action);
  final String serverId;
  final String name;
  final List<String> words;
  final String action;
}

class FilterService implements ContentFilterPort {
  FilterService({
    required this.api,
    required this.db,
    required this.myId,
    this.identity,
    this.core = const RustFilterCore(),
  });

  final ApiClient api;
  final CindrlyDatabase db;
  final String myId;

  /// The identity key the vault key is derived from (in Rust), or null when this device has none.
  Uint8List? identity;
  final FilterCore core;

  final _changed = _Notifier();
  @override
  Listenable get changed => _changed;

  OwnFilter mine = OwnFilter.empty;
  Map<String, ServerFilter> servers = const {};

  /// The saved list's version (the server's updatedAt).
  int at = 0;
  int _seq = 0;

  /// A saved list this device couldn't open.
  bool unreadable = false;

  /// The server's copy is older than one this device opened, so this device's is used.
  bool behind = false;

  /// Another device saved while the editor was open.
  final elsewhere = ValueNotifier<bool>(false);

  final _matchers = <String, FilterMatcher?>{};
  final _cache = <String, FilterVerdict>{};
  final _shown = <String>{};

  static const _localMeta = 'wordfilter.local';

  void _bump() {
    _matchers.clear();
    _cache.clear();
    // A load still in flight when the session closed (sign-out) ends here quietly.
    if (!_disposed) _changed.fire();
  }

  // ------------------------------------------------------------------------------------------------ check

  @override
  FilterVerdict check(String messageId, String text, String? serverId) {
    if (_shown.contains(messageId) || text.isEmpty) return FilterVerdict.none;
    final key = '$messageId\u0000${serverId ?? ''}';
    final hit = _cache[key];
    if (hit != null) return hit;
    final m = _matcherFor(serverId);
    final v = m == null ? FilterVerdict.none : m.check(text);
    _cache[key] = v;
    return v;
  }

  /// "Show" on a hidden or blurred message (until the app restarts, as the web).
  void reveal(String messageId) {
    _shown.add(messageId);
    _cache.removeWhere((k, _) => k.startsWith('$messageId\u0000'));
    _changed.fire();
  }

  FilterMatcher? _matcherFor(String? serverId) => _matchers.putIfAbsent(serverId ?? '', () {
    final lists = <Map<String, Object?>>[
      if (mine.words.isNotEmpty) {'by': 'me', 'action': mine.action, 'words': mine.words},
      if (serverId != null && !mine.off.contains(serverId) && (servers[serverId]?.words.isNotEmpty ?? false))
        {'by': serverId, 'action': servers[serverId]!.action, 'words': servers[serverId]!.words},
    ];
    if (lists.isEmpty) return null;
    try {
      return core.compile(lists);
    } catch (_) {
      return null;
    }
  });

  // ------------------------------------------------------------------------------------------------ servers

  /// Servers' suggested lists from their stored records.
  Future<void> loadServers() async {
    final next = <String, ServerFilter>{};
    for (final s in await db.select(db.servers).get()) {
      Map<String, dynamic> j;
      try {
        j = asMap(jsonDecode(s.json));
      } catch (_) {
        continue;
      }
      final wf = asMap(j['wordFilter']);
      final words = asList(wf['words']).whereType<String>().toList();
      if (words.isEmpty) continue;
      next[s.id] = ServerFilter(s.id, s.name, words, wf['action'] == 'blur' ? 'blur' : 'hide');
    }
    servers = next;
    _bump();
  }

  // ------------------------------------------------------------------------------------------------ own list

  OwnFilter _clean(Map<String, dynamic> v) => OwnFilter(
    words: core.parse(asList(v['words']).whereType<String>().join('\n')).entries,
    action: v['action'] == 'blur' ? 'blur' : 'hide',
    off: asList(v['off']).whereType<String>().where((x) => x.length <= 64).toSet().toList(),
  );

  ({OwnFilter list, int n}) _open(String data) {
    final id = identity ?? (throw StateError('no identity'));
    final body = asMap(jsonDecode(core.unseal(id, myId, data)));
    final n = body['n'];
    return (list: _clean(body), n: n is int && n > 0 ? n : 0);
  }

  Future<({int n, String data})?> _local() async {
    try {
      final v = asMap(jsonDecode(await db.getMeta(_localMeta) ?? 'null'));
      if (v['n'] is int && v['data'] is String) return (n: v['n'] as int, data: v['data'] as String);
    } catch (_) {}
    return null;
  }

  Future<void> _setLocal(int n, String data) => db.setMeta(_localMeta, jsonEncode({'n': n, 'data': data}));

  /// What GET /me/word-filter answered (wordfilter-app.js apply).
  Future<void> apply(Map<String, dynamic> r) async {
    at = (r['updatedAt'] as num?)?.toInt() ?? 0;
    unreadable = false;
    behind = false;
    var next = OwnFilter.empty;
    var n = 0;
    final data = r['data'];
    if (data is String && data.isNotEmpty) {
      try {
        final o = _open(data);
        next = o.list;
        n = o.n;
      } catch (_) {
        unreadable = true;
      }
    }
    final local = await _local();
    if (local != null && local.n > n) {
      try {
        final kept = _open(local.data);
        if (kept.n == local.n) {
          next = kept.list;
          n = kept.n;
          behind = true;
          unreadable = false;
        }
      } catch (_) {}
    } else if (data is String && data.isNotEmpty && !unreadable && n > 0) {
      await _setLocal(n, data);
    }
    _seq = n;
    mine = next;
    _bump();
  }

  Future<void> load() async {
    try {
      await apply(await api.get('/me/word-filter'));
    } on ApiError {
      // Offline: the copy this device keeps.
      final local = await _local();
      if (local != null) {
        try {
          final o = _open(local.data);
          mine = o.list;
          _seq = o.n;
          _bump();
        } catch (_) {}
      }
    }
  }

  /// Seals, numbers, pads (in Rust) and saves the own list (wordfilter-app.js save). A change saved on another device
  /// since [base] is refused by the server; the newer list is loaded and the refusal's sentence thrown.
  Future<void> save({List<String>? words, String? action, List<String>? off, int? base}) async {
    final id = identity;
    if (id == null) throw const UserFacingError('This device can’t open your keys, so it can’t save a word filter.');
    final ids = (await db.select(db.servers).get()).map((s) => s.id).toSet();
    var next = mine.copyWith(words: words, action: action, off: off);
    next = next.copyWith(off: next.off.where(ids.contains).toList());
    final local = await _local();
    final n = (local != null && local.n > _seq ? local.n : _seq) + 1;
    final sealed = core.seal(
      id,
      myId,
      jsonEncode({'v': 1, 'n': n, 'words': next.words, 'action': next.action, 'off': next.off}),
    );
    try {
      final r = await api.request('PUT', '/me/word-filter', {'data': sealed, 'base': base ?? at});
      at = (asMap(r)['updatedAt'] as num?)?.toInt() ?? at;
      await _setLocal(n, sealed);
      _seq = n;
      unreadable = false;
      behind = false;
      mine = next;
      elsewhere.value = false;
      _bump();
    } on ApiError catch (e) {
      if (e.code == 'stale') await load();
      throw UserFacingError(e.message);
    }
  }

  /// `wordfilter:changed` from another device (or this one's own save coming back).
  Future<void> remoteChanged(int updatedAt) async {
    if (updatedAt == at) return;
    await load();
    if (!_disposed) elsewhere.value = true;
  }

  bool _disposed = false;

  void dispose() {
    _disposed = true;
    _changed.dispose();
    elsewhere.dispose();
  }
}

class _Notifier extends ChangeNotifier {
  void fire() => notifyListeners();
}
