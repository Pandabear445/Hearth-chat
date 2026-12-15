// TRUST's services over the fakes: the KeyRunner carries the key manager's requests (rotation jobs, keep-for-myself,
// timers, lookups, state), TrustService's badges, composer gates and vouching sentences, the moderation requests,
// and the word filter's sealed sync.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/api/api_client.dart';
import 'package:cindrly/core/filter/filter_service.dart';
import 'package:cindrly/core/keys/key_runner.dart';
import 'package:cindrly/core/moderation/moderation_service.dart';
import 'package:cindrly/core/store/database.dart';
import 'package:cindrly/core/trust/trust_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import 'fakes.dart';

CindrlyDatabase _db() => CindrlyDatabase.memory(Uint8List.fromList(List.filled(32, 5)));

({ApiClient api, FakeTransport http}) _api(Map<String, Object> m) {
  final http = FakeTransport(routes(m));
  return (
    api: ApiClient(Uri.parse('https://ember.example'), transport: http, solveCaptcha: (s, d) async => 1),
    http: http,
  );
}

/// A timer the test fires by hand.
class _Timers {
  final due = <(Duration, void Function())>[];
  Timer schedule(Duration d, void Function() f) {
    due.add((d, f));
    return _NoTimer();
  }

  void fireAll() {
    final l = List.of(due);
    due.clear();
    for (final (_, f) in l) {
      f();
    }
  }
}

class _NoTimer implements Timer {
  @override
  void cancel() {}
  @override
  bool get isActive => false;
  @override
  int get tick => 0;
}

Future<void> _drain() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('KeyRunner', () {
    test('a rotation job posts the rotation, hands the answer back, then the job is done', () async {
      final db = _db();
      final e = FakeKeyEngine();
      final (:api, :http) = _api({
        'POST /servers/s1/keys/rotate': {'serverId': 's1', 'keyEpoch': 4},
        'POST /servers/s1/keys/share': {'stale': <String>[]},
      });
      final timers = _Timers();
      final r = KeyRunner(engine: e, api: api, db: db, schedule: timers.schedule);
      e.queued.add(
        jsonEncode([
          {
            'type': 'job',
            'serverId': 's1',
            'steps': [
              {'kind': 'rotate', 'epoch': 4, 'check': 'c', 'wraps': {}, 'pubs': {}, 'pqs': {}, 'deferred': []},
              {'kind': 'share', 'epoch': 4, 'wraps': {}, 'pubs': {}, 'pqs': {}},
            ],
          },
        ]),
      );
      await r.onKeyState({'serverId': 's1', 'keyEpoch': 3});
      expect(http.reqs.map((x) => '${x.method} ${x.url.path}'), [
        'POST /api/servers/s1/keys/rotate',
        'POST /api/servers/s1/keys/share',
      ]);
      expect(
        (http.reqs.first.body as Map).containsKey('kind'),
        isFalse,
        reason: 'the plan only, as secure.js posts it',
      );
      expect(e.calls.where((c) => c.startsWith('rotateDone') || c.startsWith('shareDone') || c.startsWith('jobDone')), [
        'rotateDone s1 {"serverId":"s1","keyEpoch":4}',
        'shareDone s1 []',
        'jobDone s1',
      ]);
      // The state is written soon after (debounced), never a key.
      expect(timers.due, isNotEmpty);
      timers.fireAll();
      await _drain();
      expect(await db.getMeta(keysStateMeta), '{"v":1}');
      await r.close();
      await db.close();
    });

    test('a refused rotation stops the job and reports the code', () async {
      final db = _db();
      final e = FakeKeyEngine();
      final (:api, :http) = _api({
        'POST /servers/s1/keys/rotate': json(409, {'error': 'Keys changed.', 'code': 'stale_keys'}),
      });
      final r = KeyRunner(engine: e, api: api, db: db, schedule: _Timers().schedule);
      e.queued.add(
        jsonEncode([
          {
            'type': 'job',
            'serverId': 's1',
            'steps': [
              {'kind': 'rotate', 'epoch': 2},
              {'kind': 'share', 'epoch': 2},
            ],
          },
        ]),
      );
      await r.onKeyState({'serverId': 's1'});
      expect(http.reqs, hasLength(1));
      expect(e.calls, containsAllInOrder(['rotateFailed s1 stale_keys', 'jobDone s1']));
      await r.close();
      await db.close();
    });

    test('keep-for-myself, bad keys, timers, lookups and the warning list', () async {
      final db = _db();
      final e = FakeKeyEngine();
      final (:api, :http) = _api({
        'POST /servers/s1/keys/self': {'ok': true},
        'POST /servers/s1/keys/bad': {'ok': true},
        'GET /users/u2': {'id': 'u2', 'publicKey': 'pk'},
        'POST /users/pq-keys': {
          'keys': {'u3': 'pq'},
        },
      });
      final timers = _Timers();
      final r = KeyRunner(engine: e, api: api, db: db, schedule: timers.schedule);
      e.queued.add(
        jsonEncode([
          {
            'type': 'keepForMyself',
            'serverId': 's1',
            'wraps': {'3': 'w'},
          },
          {'type': 'reportBadKey', 'serverId': 's1', 'epoch': 2},
          {'type': 'scheduleMaintain', 'serverId': 's1', 'delayMs': 500},
          {'type': 'keyWarning', 'userId': 'u9'},
          {
            'type': 'refreshUsers',
            'ids': ['u2'],
          },
          {'type': 'checkPqSoon', 'userId': 'u3'},
        ]),
      );
      e.missing = (users: ['u2'], pq: <String>[]);
      var notified = 0;
      r.addListener(() => notified++);
      await r.onKeyState({'serverId': 's1'});
      expect(e.calls, contains('keepDone s1 [3] true'));
      expect(http.reqs.map((x) => x.url.path), containsAll(['/api/servers/s1/keys/self', '/api/servers/s1/keys/bad']));
      expect(e.calls, containsAll(['userFetched u2', 'serveUser u2']));
      expect(r.warnings, ['u9']);
      expect(notified, greaterThan(0));
      // The maintain timer and the batched post-quantum check.
      timers.fireAll();
      await _drain();
      expect(e.calls, contains('maintain s1'));
      expect(e.calls, contains('servePqBatch {"u3":"pq"}'));
      await r.close();
      await db.close();
    });

    test('the servers and DMs it is given come from the database', () async {
      final db = _db();
      await db.into(db.servers).insert(ServersCompanion.insert(id: 's1', name: 'Hall'));
      await db.into(db.members).insert(MembersCompanion.insert(serverId: 's1', userId: 'u1'));
      await db
          .into(db.channels)
          .insert(ChannelsCompanion.insert(id: 'c1', serverId: 's1', name: 'v', type: const Value('voice')));
      await db.into(db.dms).insert(DmsCompanion.insert(id: 'd1', userId: 'u2'));
      final e = FakeKeyEngine();
      final r = KeyRunner(engine: e, api: _api({}).api, db: db, schedule: _Timers().schedule);
      await r.syncServers();
      await r.syncDms();
      expect(e.calls, [
        'setServers [{"id":"s1","memberIds":["u1"],"channels":[{"id":"c1","type":"voice"}]}]',
        'setDms [{"id":"d1","userId":"u2"}]',
      ]);
      await r.close();
      await db.close();
    });
  });

  group('TrustService', () {
    test('DM badges and the composer gate follow the key manager', () async {
      final db = _db();
      await db.into(db.users).insert(UsersCompanion.insert(id: 'u2', username: const Value('sam')));
      await db.into(db.dms).insert(DmsCompanion.insert(id: 'd1', userId: 'u2'));
      final e = FakeKeyEngine()..trust['u2'] = UserTrust.keyChanged;
      final t = TrustService(engine: e, api: _api({}).api, db: db, myId: 'me');
      expect(t.dmTrust('u2', 'sam').badge, 'Key changed');
      expect(t.dmTrust('u2', 'sam').composerBlocked, contains('sam’s security key changed'));
      e.trust['u2'] = UserTrust.awaitingVerify;
      expect(t.dmTrust('u2', 'sam').badge, 'Not verified · compare safety numbers');
      expect(t.dmTrust('u2', 'sam').composerBlocked, isNull);
      e.trust['u2'] = UserTrust.ok;
      final first = await t.watchConversation(const DmRef('d1')).first;
      expect(first.badge, 'End-to-end encrypted');
      // Held in a server with no key: the composer says why.
      e.held.add('s1/me');
      expect(t.serverTrust('s1').composerBlocked, TrustText.held);
      e.epochs['s1'] = 3;
      expect(t.serverTrust('s1').composerBlocked, isNull);
      t.dispose();
      await db.close();
    });

    test('Numbers match: accept, vouch, and the web’s sentences', () async {
      final db = _db();
      await db
          .into(db.users)
          .insert(UsersCompanion.insert(id: 'u2', username: const Value('sam'), publicKey: const Value('PK')));
      final e = FakeKeyEngine()..shared['u2'] = ['s1'];
      var answer = <String, Object>{'ok': true, 'verified': true, 'everywhere': false};
      final http = FakeTransport((r) => r.url.path.endsWith('/keys/verify') ? json(200, answer) : json(404, {}));
      final api = ApiClient(Uri.parse('https://ember.example'), transport: http, solveCaptcha: (s, d) async => 1);
      final after = <String>[];
      final t = TrustService(engine: e, api: api, db: db, myId: 'me', afterTrustChange: (u) async => after.add(u));
      const plain = SafetyNumberView(
        userId: 'u2',
        name: 'sam',
        groups: sampleGroups,
        changed: false,
        vouch: false,
        madeTheLink: false,
        meAwaiting: false,
        self: false,
        publicKey: 'K1',
      );
      expect((await t.confirm(plain)).text, 'sam is verified on this device.');
      expect(e.calls, contains('acceptShown u2 K1'));
      expect(after, ['u2']);
      expect(http.reqs, isEmpty);
      const vouch = SafetyNumberView(
        userId: 'u2',
        name: 'sam',
        groups: sampleGroups,
        changed: false,
        vouch: true,
        madeTheLink: false,
        meAwaiting: false,
        self: false,
        publicKey: 'PK',
      );
      expect(vouch.confirmLabel, 'Numbers match — verify and share keys');
      expect((await t.confirm(vouch)).text, startsWith('sam is verified in the servers and groups you share.'));
      expect(http.reqs.single.body, {'publicKey': 'PK'});
      answer = {'ok': true, 'verified': true, 'everywhere': true};
      expect((await t.confirm(vouch)).text, startsWith('sam is verified. Everyone’s apps'));
      answer = {'ok': true, 'verified': false, 'everywhere': false};
      expect((await t.confirm(vouch)).text, startsWith('sam was already verified'));
      http.route = (r) => json(409, {'error': 'sam’s keys changed again.', 'code': 'stale_keys'});
      final err = await t.confirm(vouch);
      expect(err.error, isTrue);
      expect(err.text, 'sam is verified on this device, but not for everyone: sam’s keys changed again.');
      t.dispose();
      await db.close();
    });

    test('Numbers match trusts the keys that were shown, not a record that arrived meanwhile', () async {
      final db = _db();
      // The page showed K1; while the numbers were read out, the server pushed K2 (in the DB and the key manager).
      await db
          .into(db.users)
          .insert(UsersCompanion.insert(id: 'u2', username: const Value('sam'), publicKey: const Value('K2')));
      final e = FakeKeyEngine()..current['u2'] = 'K2';
      final http = FakeTransport((r) => json(200, {'ok': true, 'verified': true}));
      final api = ApiClient(Uri.parse('https://ember.example'), transport: http, solveCaptcha: (s, d) async => 1);
      final after = <String>[];
      final t = TrustService(engine: e, api: api, db: db, myId: 'me', afterTrustChange: (u) async => after.add(u));
      const shown = SafetyNumberView(
        userId: 'u2',
        name: 'sam',
        groups: sampleGroups,
        changed: false,
        vouch: true,
        madeTheLink: false,
        meAwaiting: false,
        self: false,
        publicKey: 'K1',
      );
      await expectLater(
        t.confirm(shown),
        throwsA(
          isA<KeysMovedError>().having((x) => x.message, 'message', startsWith('sam’s keys changed while you were')),
        ),
      );
      expect(e.calls, contains('refused u2'));
      expect(e.trust['u2'], isNull, reason: 'nothing accepted');
      expect(http.reqs, isEmpty, reason: 'no vouch for the new key');
      expect(after, isEmpty);
      // The vouch sends the shown key even though the DB holds another.
      e.current['u2'] = 'K1';
      await t.confirm(shown);
      expect(http.reqs.single.body, {'publicKey': 'K1'});
      t.dispose();
      await db.close();
    });

    test('no numbers to compare: the key manager’s sentence, with the name', () async {
      final db = _db();
      final e = FakeKeyEngine()..viewError = 'There are no safety numbers for {name}.';
      final t = TrustService(engine: e, api: _api({}).api, db: db, myId: 'me');
      await expectLater(
        t.safetyNumber('u2'),
        throwsA(isA<UserFacingError>().having((x) => x.message, 'message', 'There are no safety numbers for Someone.')),
      );
      t.dispose();
      await db.close();
    });

    test('a watch started after the session closed is quiet instead of throwing (sign-out rebuilds)', () async {
      final db = _db();
      final t = TrustService(engine: FakeKeyEngine(), api: _api({}).api, db: db, myId: 'me');
      final m = ModerationService(api: _api({}).api, db: db);
      t.dispose();
      m.dispose();
      final a = t.watchUser('u2').listen((_) {});
      final b = m.isBlocked('u2').listen((_) {});
      await a.cancel();
      await b.cancel();
      await db.close();
    });
  });

  group('ModerationService', () {
    test('block, unblock and report send what the web sends', () async {
      final db = _db();
      await db.into(db.servers).insert(ServersCompanion.insert(id: 's1', name: 'Hall'));
      await db.into(db.users).insert(UsersCompanion.insert(id: 'u2', username: const Value('sam')));
      for (var i = 0; i < 6; i++) {
        await db
            .into(db.messages)
            .insert(
              MessagesCompanion.insert(
                id: 'm$i',
                conversationId: 'c1',
                kind: 'c2',
                serverId: const Value('s1'),
                authorId: i.isEven ? 'u2' : 'me',
                ciphertext: 'x',
                createdAt: 1000 + i,
                body: Value('line $i'),
              ),
            );
      }
      final (:api, :http) = _api({
        'POST /blocks/u2': {'ok': true},
        'DELETE /blocks/u2': {'ok': true},
        'POST /reports': {'ok': true},
      });
      final opened = <OverlayLocation>[];
      final m = ModerationService(api: api, db: db, openOverlay: opened.add);
      await m.block('u2');
      expect(m.blockedNow('u2'), isTrue);
      expect(await m.isBlocked('u2').first, isTrue);
      await m.unblock('u2');
      expect(m.blockedNow('u2'), isFalse);
      await m.report(messageId: 'm4');
      expect(opened.single, const ReportLocation(messageId: 'm4', userId: 'u2'));
      final sub = await m.subject(opened.single as ReportLocation, instance: 'Ember Hall');
      expect(sub.shareServerName, 'Hall');
      final ev = await m.evidence('m4');
      expect(ev.map((x) => x.id), ['m0', 'm1', 'm2', 'm3', 'm4']);
      expect((await m.evidence('m4', context: false)).map((x) => x.id), ['m4']);
      await m.sendReport(subject: sub, category: 'child_safety', details: 'd', evidence: ev, toServer: true);
      final body = http.reqs.last.body as Map;
      expect(body['category'], 'child_safety');
      expect(body['toServer'], isFalse, reason: 'child-safety reports stay with the instance’s admins');
      expect(body['context'], {'kind': 'message', 'messageId': 'm4'});
      expect((body['evidence'] as List).last, {'id': 'm4', 'text': 'line 4', 'files': <String>[]});
      await expectLater(
        m.sendReport(subject: sub, category: '', details: '', evidence: ev, toServer: false),
        throwsA(isA<UserFacingError>()),
      );
      m.dispose();
      await db.close();
    });

    test('bootstrap’s blocked list and accepted terms; accepting and deleting', () async {
      final db = _db();
      final (:api, :http) = _api({
        'POST /terms/accept': {'ok': true},
        'DELETE /me': {'ok': true},
      });
      var deleted = false;
      final m = ModerationService(api: api, db: db, afterDeleted: () async => deleted = true);
      await m.takeBootstrap({
        'blocked': ['u5'],
        'tosAccepted': 2,
      });
      expect(m.blockedNow('u5'), isTrue);
      expect(m.tosAccepted.value, 2);
      final again = ModerationService(api: api, db: db);
      await again.load();
      expect(again.blockedNow('u5'), isTrue, reason: 'kept for an offline start');
      expect(again.tosAccepted.value, 2);
      await m.acceptTerms(3);
      expect(m.tosAccepted.value, 3);
      await m.deleteAccount(
        const StepUpProof(authKey: 'ak', totp: '123456'),
        confirm: 'robin',
      );
      expect(http.reqs.last.method, 'DELETE');
      expect(http.reqs.last.body, {'authKey': 'ak', 'totp': '123456', 'confirm': 'robin'});
      expect(deleted, isTrue);
      m.dispose();
      again.dispose();
      await db.close();
    });
  });

  group('FilterService', () {
    test('a load that finishes after the session closed (sign-out) is quiet', () async {
      final db = _db();
      final http = FakeTransport((r) => json(200, {'data': null, 'updatedAt': 0}));
      final api = ApiClient(Uri.parse('https://ember.example'), transport: http, solveCaptcha: (s, d) async => 1);
      final f = FilterService(api: api, db: db, myId: 'me', identity: Uint8List(4), core: FakeFilterCore());
      final loading = f.remoteChanged(5); // the request is answered after dispose() below
      f.dispose();
      await loading;
      await db.close();
    });

    test('saves sealed and numbered, applies server lists unless off, and keeps a newer local copy', () async {
      final db = _db();
      await db
          .into(db.servers)
          .insert(
            ServersCompanion.insert(
              id: 's1',
              name: 'Hall',
              json: Value(
                jsonEncode({
                  'wordFilter': {
                    'words': ['spoiler'],
                    'action': 'blur',
                  },
                }),
              ),
            ),
          );
      var updatedAt = 10;
      String? saved;
      final http = FakeTransport((r) {
        if (r.url.path.endsWith('/me/word-filter') && r.method == 'GET') {
          return json(200, {'data': saved, 'updatedAt': updatedAt});
        }
        if (r.method == 'PUT') {
          final b = r.body as Map;
          if (b['base'] != updatedAt) {
            return json(409, {'error': 'Your word filter was changed on another device.', 'code': 'stale'});
          }
          saved = b['data'] as String;
          return json(200, {'ok': true, 'updatedAt': ++updatedAt});
        }
        return json(404, {});
      });
      final api = ApiClient(Uri.parse('https://ember.example'), transport: http, solveCaptcha: (s, d) async => 1);
      final core = FakeFilterCore();
      final f = FilterService(api: api, db: db, myId: 'me', identity: Uint8List(4), core: core);
      await f.loadServers();
      await f.load();
      expect(f.check('m1', 'big spoiler ahead', 's1').action, FilterAction.blur);
      expect(f.check('m2', 'big spoiler ahead', null).action, FilterAction.none, reason: 'never in DMs');
      await f.save(words: ['cats'], action: 'hide');
      expect(jsonDecode(core.sealed.last), {
        'v': 1,
        'n': 1,
        'words': ['cats'],
        'action': 'hide',
        'off': <String>[],
      });
      final v = f.check('m3', 'I like cats', null);
      expect((v.action, v.by), (FilterAction.hide, 'me'));
      expect(filterLabel(f.check('m3', 'I like cats', null)), 'Hidden by your word filter');
      f.reveal('m3');
      expect(f.check('m3', 'I like cats', null).action, FilterAction.none);
      await f.save(off: ['s1']);
      expect(f.check('m4', 'spoiler', 's1').action, FilterAction.none);
      // Another device saved: a stale base is refused and the newer list loaded.
      updatedAt = 99;
      await expectLater(f.save(words: ['dogs'], base: 12), throwsA(isA<UserFacingError>()));
      expect(f.at, 99);
      // The server hands back an older copy: this device keeps its own (numbered higher).
      saved = core.seal(
        Uint8List(4),
        'me',
        jsonEncode({
          'v': 1,
          'n': 1,
          'words': ['old'],
          'action': 'hide',
          'off': [],
        }),
      );
      await f.load();
      expect(f.behind, isTrue);
      expect(f.mine.words, ['cats']);
      f.dispose();
      await db.close();
    });

    test('try-it lines', () {
      expect(tryItLine(null, blur: false), 'Not filtered: nothing on the list matches.');
      expect(tryItLine('cat', blur: true), 'Blurred: it matches “cat”.');
      expect(tryItLine(filterTooCostly, blur: false), startsWith('Hidden: it would take too long'));
    });
  });
}
