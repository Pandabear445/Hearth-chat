// The KeyRunner (M4 spec §8.6, plan §6's M2/M3 open items): the account's server keys through cindrly-keys' KeyStore.
// It replaces LegacyGroupKeys at session start. Every decision (what to unwrap, when to rotate, who is held back, who
// to warn about) is the key manager's; the runner only carries its requests to the server and the answers back, runs
// its timers, and keeps its state in the database (Meta 'keys.state') so pins and held lists survive a restart.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';

import '../account/account.dart';
import '../api/api_client.dart';
import '../api/api_error.dart';
import '../store/database.dart';
import '../sync/registry.dart';
import '../sync/sync.dart';
import '../store/secure_store.dart';
import '../trust/trust_policy.dart';
import 'key_engine.dart';

/// Starts a timer; tests pass one they control.
typedef Schedule = Timer Function(Duration after, void Function() run);

/// The Meta row the key manager's state is kept in.
const keysStateMeta = 'keys.state';

class KeyRunner extends ChangeNotifier implements GroupKeys {
  KeyRunner({
    required this.engine,
    required this.api,
    required this.db,
    this.feed,
    Schedule? schedule,
    int Function()? nowMs,
    Random? random,
    this.persistAfter = const Duration(milliseconds: 500),
  }) : _schedule = schedule ?? ((d, f) => Timer(d, f)),
       _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _random = random ?? Random();

  final KeyEngine engine;
  final ApiClient api;
  final CindrlyDatabase db;

  /// Gives a full user record to the trust policy (which keeps it and passes it to the key manager).
  final String Function(Map<String, dynamic> user)? feed;
  final Schedule _schedule;
  final int Function() _now;
  final Random _random;
  final Duration persistAfter;

  /// People whose keys changed and aren't accepted (keyWarning), newest last.
  final warnings = <String>[];

  /// Why the password is needed once (needPassword), or null.
  String? needPassword;

  /// Bumped whenever keys arrive or a held list changes (keysChanged, dmKeysArrived, pqUpgraded): screens that show
  /// "waiting for the key" listen to the runner itself.
  int keysVersion = 0;

  /// What happened, for the diagnostics screen and tests (never a key).
  final log = <String>[];

  final _timers = <String, Timer>{};
  final _pqSoon = <String>{};
  Timer? _pqTimer;
  Timer? _persistTimer;
  Future<void> _queue = Future.value();
  bool _closed = false;

  double get _nowD => _now().toDouble();

  // ------------------------------------------------------------------------------------------------ GroupKeys

  @override
  int? currentEpoch(String serverId) => engine.currentEpoch(serverId);

  @override
  Uint8List? key(String serverId, int epoch) => engine.groupKey(serverId, epoch);

  @override
  Future<void> onKeyState(Map<String, dynamic> state) => _serial(() async {
    final sid = state['serverId'];
    if (sid is! String) return;
    await syncServers();
    await _run(() => engine.applyState(jsonEncode(state), _nowD));
    final e = engine.currentEpoch(sid);
    if (e != null) {
      await (db.update(db.servers)..where((t) => t.id.equals(sid))).write(ServersCompanion(keyEpoch: Value(e)));
    }
  });

  @override
  void clear() => close();

  // ------------------------------------------------------------------------------------------------ wiring

  /// Hooks the runner into [sync]: later /bootstraps update the lists, user records go to the key manager, and
  /// membership changes reach it before the next key state.
  void attach(Sync sync) {
    sync.bootstrapHooks.add((boot) => _serial(() => takeBootstrap(boot)));
    sync.eventObservers.add(_observe);
  }

  /// The lists and records of a /bootstrap (the hook; also called once at start with the one already applied).
  Future<void> takeBootstrap(Map<String, dynamic> boot) async {
    final me = boot['me'];
    if (me is Map) engine.ownUpdate(jsonEncode(me));
    await syncServers();
    await syncDms();
    for (final e in asMap(boot['users']).entries) {
      _handle(_feedUser({...asMap(e.value), 'id': e.key}));
    }
    _persistSoon();
  }

  Future<void> _observe(String name, Object? data) async {
    if (_closed) return;
    if (name == 'user:update' || name == 'relationship:update') {
      final d = asMap(data);
      final u = d['user'] is Map ? asMap(d['user']) : d;
      if (u['id'] is String && (u.containsKey('publicKey') || u.containsKey('keysReset'))) {
        await _serial(() async => _handle(_feedUser(u)));
      }
    } else if (name.startsWith('server:') || name.startsWith('member:') || name.startsWith('channel:')) {
      await _serial(syncServers);
    } else if (name.startsWith('dm:') || name.startsWith('group:')) {
      await _serial(syncDms);
    }
  }

  String _feedUser(Map<String, dynamic> u) => feed?.call(u) ?? engine.userUpdate(jsonEncode(u), _nowD);

  /// The servers this account is in, with their members and voice channels (setServers).
  Future<void> syncServers() async {
    final servers = await db.select(db.servers).get();
    final members = await db.select(db.members).get();
    final channels = await db.select(db.channels).get();
    engine.setServers(
      jsonEncode([
        for (final s in servers)
          {
            'id': s.id,
            'memberIds': [
              for (final m in members)
                if (m.serverId == s.id) m.userId,
            ],
            'channels': [
              for (final c in channels)
                if (c.serverId == s.id) {'id': c.id, 'type': c.type},
            ],
          },
      ]),
    );
  }

  Future<void> syncDms() async {
    final dms = await db.select(db.dms).get();
    engine.setDms(
      jsonEncode([
        for (final d in dms) {'id': d.id, 'userId': d.userId},
      ]),
    );
  }

  /// Runs the key manager's upkeep for one server now (a user action such as accepting someone's new key).
  Future<void> maintain(String serverId) => _serial(() => _run(() => engine.maintain(serverId, nowMs: _nowD)));

  /// After a trust change (accept, verify): every server shared with [userId] is looked after again, as the web
  /// does after "Numbers match".
  Future<void> maintainShared(String userId) async {
    for (final sid in engine.serversWith(userId)) {
      await maintain(sid);
    }
  }

  // ------------------------------------------------------------------------------------------------ actions

  /// The key manager warned about [userId] (their keys changed and aren't accepted).
  void warn(String userId) {
    warnings
      ..remove(userId)
      ..add(userId);
    notifyListeners();
  }

  /// [userId]'s new keys were accepted or verified: the warning goes.
  void cleared(String userId) {
    if (warnings.remove(userId)) notifyListeners();
  }

  /// Something the screens show changed (an accept, a verify).
  void changed() => notifyListeners();

  /// One thing at a time, in order (key states, events, timers): the key manager is not re-entrant.
  Future<void> _serial(Future<void> Function() f) {
    final c = Completer<void>();
    _queue = _queue.then((_) async {
      try {
        if (!_closed) await f();
        c.complete();
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  /// Calls the key manager, carries out what it asks, serves the records it was missing and asks again (at most
  /// three times; it asks for each one once).
  Future<void> _run(String Function() op) async {
    for (var i = 0; i < 3; i++) {
      await _handleAll(op());
      if (!await _serveMissing()) break;
    }
    _persistSoon();
  }

  Future<bool> _serveMissing() async {
    final m = engine.takeMissing();
    if (m.users.isEmpty && m.pq.isEmpty) return false;
    for (final id in m.users) {
      try {
        final u = await api.get('/users/${Uri.encodeComponent(id)}');
        engine.serveUser(id, jsonEncode(u));
      } on ApiError catch (e) {
        log.add('lookup $id: ${e.status}');
      }
    }
    if (m.pq.isNotEmpty) {
      try {
        final r = await api.post('/users/pq-keys', {'ids': m.pq});
        engine.servePqBatch(jsonEncode(r['keys'] ?? const {}));
      } on ApiError catch (e) {
        log.add('pq keys: ${e.status}');
      }
    }
    return true;
  }

  void _handle(String actionsJson) => unawaited(_handleAll(actionsJson));

  Future<void> _handleAll(String actionsJson) async {
    final list = jsonDecode(actionsJson);
    if (list is! List) return;
    for (final a in list) {
      if (a is Map) await _act(Map<String, dynamic>.from(a));
    }
  }

  Future<void> _act(Map<String, dynamic> a) async {
    if (_closed) return;
    final sid = a['serverId'] as String? ?? '';
    final path = '/servers/${Uri.encodeComponent(sid)}/keys';
    switch (a['type']) {
      case 'keyWarning':
        warn(a['userId'] as String);
      case 'keysChanged' || 'dmKeysArrived' || 'pqUpgraded':
        keysVersion++;
        notifyListeners();
      case 'needPassword':
        needPassword = a['why'] as String?;
        notifyListeners();
      case 'reportBadKey':
        try {
          await api.post('$path/bad', {'epoch': a['epoch']});
        } on ApiError catch (e) {
          log.add('bad key $sid: ${e.status}');
        }
      case 'keepForMyself':
        final wraps = asMap(a['wraps']);
        final epochs = [for (final k in wraps.keys) int.parse(k)];
        var ok = true;
        try {
          await api.post('$path/self', {'wraps': wraps});
        } on ApiError catch (e) {
          ok = false;
          log.add('keep $sid: ${e.status}');
        }
        engine.keepDone(sid, epochs, ok);
      case 'job':
        await _job(sid, path, asList(a['steps']));
      case 'scheduleBackup':
        final ms = (a['delayMs'] as num).toDouble() + _random.nextDouble() * (a['jitterMs'] as num).toDouble();
        _timer('backup:$sid', ms, () => _run(() => engine.backupFired(sid, _nowD)));
      case 'scheduleMaintain':
        _timer('maintain:$sid', (a['delayMs'] as num).toDouble(), () => _run(() => engine.maintain(sid, nowMs: _nowD)));
      case 'refreshUsers':
        for (final id in asList(a['ids']).whereType<String>()) {
          try {
            engine.userFetched(id, jsonEncode(await api.get('/users/${Uri.encodeComponent(id)}')));
          } on ApiError catch (e) {
            log.add('refresh $id: ${e.status}');
          }
        }
      case 'refreshServer':
        try {
          final st = await api.get(path);
          await _handleAll(engine.applyState(jsonEncode({...st, 'serverId': sid}), _nowD));
        } on ApiError catch (e) {
          log.add('refresh $sid: ${e.status}');
        }
      case 'checkPqSoon':
        _pqSoon.add(a['userId'] as String);
        _pqTimer ??= _schedule(const Duration(milliseconds: 200), () {
          _pqTimer = null;
          unawaited(_serial(_checkPq));
        });
    }
  }

  Future<void> _checkPq() async {
    final ids = _pqSoon.toList();
    _pqSoon.clear();
    if (ids.isEmpty) return;
    try {
      final r = await api.post('/users/pq-keys', {'ids': ids});
      engine.servePqBatch(jsonEncode(r['keys'] ?? const {}));
      _persistSoon();
    } on ApiError catch (e) {
      log.add('pq check: ${e.status}');
    }
  }

  /// A rotation and/or shares, one after the other, stopping at the first failure (secure.js runJob).
  Future<void> _job(String sid, String path, List<Object?> steps) async {
    for (final s in steps) {
      final step = asMap(s);
      final kind = step.remove('kind');
      if (kind == 'rotate') {
        try {
          final next = await api.post('$path/rotate', step);
          await _handleAll(engine.rotateDone(sid, jsonEncode({...next, 'serverId': sid}), _nowD));
        } on ApiError catch (e) {
          log.add('rotate $sid: ${e.code ?? e.status}');
          await _handleAll(engine.rotateFailed(sid, e.code, _nowD));
          break;
        }
      } else if (kind == 'share') {
        try {
          final r = await api.post('$path/share', step);
          await _handleAll(engine.shareDone(sid, asList(r['stale']).whereType<String>().toList()));
        } on ApiError catch (e) {
          log.add('share $sid: ${e.code ?? e.status}');
          break;
        }
      }
    }
    await _handleAll(engine.jobDone(sid, _nowD));
  }

  void _timer(String id, double ms, Future<void> Function() run) {
    _timers.remove(id)?.cancel();
    _timers[id] = _schedule(Duration(milliseconds: ms.round()), () {
      _timers.remove(id);
      unawaited(_serial(run));
    });
  }

  // ------------------------------------------------------------------------------------------------ state

  void _persistSoon() {
    if (_closed) return;
    _persistTimer?.cancel();
    _persistTimer = _schedule(persistAfter, () {
      _persistTimer = null;
      unawaited(persist());
    });
  }

  /// Writes the key manager's state now (pins, held lists, pending deferrals; never a key: exportState carries none).
  Future<void> persist() async {
    try {
      await db.setMeta(keysStateMeta, engine.exportState());
    } catch (e) {
      log.add('persist: ${e.runtimeType}');
    }
  }

  /// Stops the timers and writes the state once more (session close).
  Future<void> close() async {
    if (_closed) return;
    final pending = _persistTimer != null;
    _persistTimer?.cancel();
    _pqTimer?.cancel();
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    if (pending) await persist();
    _closed = true;
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

/// The KeyRunner for an account whose trust policy is the Rust key manager (KeysTrustPolicy), or null for any other
/// policy (the tests' TofuTrustPolicy keeps LegacyGroupKeys). Made at once (the screens can ask it); [KeyRunner.start]
/// then takes over the account's keys.
KeyRunner? keyRunnerFor(Account a, {Schedule? schedule}) {
  final policy = a.trust;
  if (policy is! KeysTrustPolicy || a.userId == null) return null;
  final runner = KeyRunner(
    engine: RustKeyEngine(policy.store),
    api: a.api,
    db: a.db,
    feed: policy.feed,
    schedule: schedule,
  );
  policy.onWarning = runner.warn;
  return runner;
}

extension KeyRunnerStart on KeyRunner {
  /// After the account's /bootstrap (or the stored rows when offline) was applied: proves and takes this account's
  /// signing key, gives the key manager the lists and records, applies the bootstrap's key states and becomes the
  /// account's [GroupKeys]. Key states that arrive meanwhile still reach LegacyGroupKeys and are replayed here.
  Future<void> start(Account a) async {
    final uid = a.userId;
    if (uid == null) return;
    final early = <Map<String, dynamic>>[];
    Future<void> catcher(String name, Object? data) async {
      if (name == 'keys:state') early.add(asMap(data));
    }

    a.sync.eventObservers.add(catcher);
    try {
      engine.holdPqSeed(await a.secure.read(SecureKeys.pqSeed));
      final boot = a.sync.lastBootstrap;
      var me = boot == null ? null : asMap(boot['me']);
      final rows = await a.db.select(a.db.users).get();
      if (me == null || me['id'] != uid) {
        final row = rows.where((r) => r.id == uid).firstOrNull;
        me = {..._json(row?.json), 'id': uid, 'publicKey': row?.publicKey, 'signPublicKey': row?.signPublicKey};
      }
      final sign = await a.secure.read(SecureKeys.signing);
      if (sign != null) {
        try {
          await _handleAll(engine.adoptSigningKey(jsonEncode(me), sign));
        } catch (e) {
          // Not proven: the safety screens say so (trustSummary.ownProven); server keys still load.
          this.log.add('own keys: not proven');
        }
      }
      final users = <String, Object?>{
        for (final r in rows)
          if (r.id != uid)
            r.id: {..._json(r.json), 'id': r.id, 'publicKey': ?r.publicKey, 'signPublicKey': ?r.signPublicKey},
        ...?(boot == null ? null : asMap(boot['users'])),
      };
      await takeBootstrap({'me': me, 'users': users});
      for (final k in asMap(boot?['keyStates']).values) {
        await onKeyState(asMap(k));
      }
      attach(a.sync);
      a.keys = this;
    } finally {
      a.sync.eventObservers.remove(catcher);
    }
    for (final k in early) {
      await onKeyState(k);
    }
    changed();
  }
}

Map<String, dynamic> _json(String? s) {
  if (s == null) return {};
  try {
    return asMap(jsonDecode(s));
  } catch (_) {
    return {};
  }
}
