// Stand-ins for the Rust core in TRUST's widget tests (the app's tests don't load the library): a key engine whose
// answers the test sets, and a word filter core that matches whole words. Rust-backed checks are in
// rust_core_test.dart.
import 'dart:convert';
import 'dart:typed_data';

import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/api/transport.dart';
import 'package:cindrly/core/filter/filter_service.dart';
import 'package:cindrly/core/keys/key_engine.dart';
import 'package:cindrly/features/safety/register.dart';

import 'package:cindrly/app/app_services.dart';
import 'package:cindrly/ui/theme/theme.dart';
import 'package:cindrly/ui/widgets/toaster.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cindrly/core/trust/trust_policy.dart';

import '../support/harness.dart';

class FakeKeyEngine implements KeyEngine {
  final trust = <String, UserTrust>{};
  final held = <String>{}; // 'sid/uid'
  final epochs = <String, int>{};
  final keys = <String, Uint8List>{};
  final awaiting = <String>{};
  SafetyView? view;
  Object? viewError;
  TrustSummary summary = const TrustSummary(ownProven: true, fingerprint: null, pinned: 3, verified: 1, changed: []);
  final calls = <String>[];
  final shared = <String, List<String>>{};

  /// What the next call returning actions answers (then "[]").
  final queued = <String>[];
  String _next() => queued.isEmpty ? '[]' : queued.removeAt(0);

  ({List<String> users, List<String> pq}) missing = (users: const [], pq: const []);
  String state = '{"v":1}';

  @override
  String applyState(String stateJson, double nowMs) {
    calls.add('applyState $stateJson');
    return _next();
  }

  @override
  String userUpdate(String userJson, double nowMs) {
    calls.add('userUpdate ${(jsonDecode(userJson) as Map)['id']}');
    return _next();
  }

  @override
  bool userFetched(String userId, String userJson) {
    calls.add('userFetched $userId');
    return true;
  }

  @override
  void serveUser(String userId, String userJson) => calls.add('serveUser $userId');
  @override
  void servePqBatch(String keysJson) => calls.add('servePqBatch $keysJson');
  @override
  ({List<String> users, List<String> pq}) takeMissing() {
    final m = missing;
    missing = (users: const [], pq: const []);
    return m;
  }

  @override
  void setServers(String serversJson) => calls.add('setServers $serversJson');
  @override
  void setDms(String dmsJson) => calls.add('setDms $dmsJson');
  @override
  void ownUpdate(String meJson) => calls.add('ownUpdate');
  @override
  void holdPqSeed(Uint8List? seed) => calls.add('holdPqSeed');
  @override
  String adoptSigningKey(String meJson, Uint8List signPkcs8) => '[]';
  @override
  String maintain(String serverId, {bool late = false, required double nowMs}) {
    calls.add('maintain $serverId');
    return _next();
  }

  @override
  String backupFired(String serverId, double nowMs) {
    calls.add('backupFired $serverId');
    return _next();
  }

  @override
  String rotateDone(String serverId, String? stateJson, double nowMs) {
    calls.add('rotateDone $serverId $stateJson');
    return _next();
  }

  @override
  String rotateFailed(String serverId, String? code, double nowMs) {
    calls.add('rotateFailed $serverId $code');
    return _next();
  }

  @override
  String shareDone(String serverId, List<String> stale) {
    calls.add('shareDone $serverId $stale');
    return _next();
  }

  @override
  String jobDone(String serverId, double nowMs) {
    calls.add('jobDone $serverId');
    return _next();
  }

  @override
  void keepDone(String serverId, List<int> epochs, bool ok) => calls.add('keepDone $serverId $epochs $ok');
  @override
  int? currentEpoch(String serverId) => epochs[serverId];
  @override
  Uint8List? groupKey(String serverId, int epoch) => keys['$serverId@$epoch'];
  @override
  String exportState() => state;
  @override
  UserTrust userTrust(String userId, double nowMs) => trust[userId] ?? UserTrust.unverified;
  @override
  bool isHeld(String serverId, String userId) => held.contains('$serverId/$userId');
  @override
  bool heldBack(String serverId, String userId) => held.contains('$serverId/$userId');
  @override
  bool awaitingVerify(String userId) => awaiting.contains(userId);
  @override
  SafetyView safetyView(String userId, double nowMs) {
    if (viewError != null) throw viewError!;
    return view ??
        const SafetyView(
          groups: [],
          changed: false,
          vouch: false,
          madeTheLink: false,
          meAwaiting: false,
          publicKey: '',
        );
  }

  @override
  bool acceptUser(String userId, double nowMs) {
    calls.add('acceptUser $userId');
    trust[userId] = UserTrust.ok;
    return true;
  }

  /// The record's keys as the key manager holds them now (acceptShown refuses others).
  final current = <String, String>{};

  @override
  bool acceptShown(String userId, String publicKey, String? signPublicKey, double nowMs) {
    final now = current[userId];
    if (now != null && now != publicKey) {
      calls.add('refused $userId');
      throw '{name}’s keys changed while you were comparing. Nothing was trusted: compare the new numbers before you '
          'continue.';
    }
    calls.add('acceptShown $userId $publicKey');
    trust[userId] = UserTrust.ok;
    return true;
  }

  @override
  TrustSummary trustSummary(double nowMs) => summary;
  @override
  List<String> serversWith(String userId) => shared[userId] ?? const [];
}

const sampleGroups = [
  '05192',
  '83746',
  '10293',
  '57461',
  '99012',
  '34857',
  '21093',
  '48576',
  '60012',
  '77345',
  '18264',
  '93057',
];

/// Whole-word, case-insensitive matching (enough for the screens; cindrly-filter's rules are tested in Rust).
class FakeFilterCore implements FilterCore {
  final sealed = <String>[];

  @override
  FilterMatcher compile(List<Map<String, Object?>> lists) => _M(lists);

  @override
  ParsedList parse(String input) {
    final entries = <String>[];
    final errors = <FilterEntryProblem>[];
    for (final l in const LineSplitter().convert(input)) {
      final e = l.trim().toLowerCase();
      if (e.isEmpty) continue;
      if (e.length < 2) {
        errors.add(FilterEntryProblem(e, 'At least 2 letters.'));
      } else if (!entries.contains(e)) {
        entries.add(e);
      }
    }
    return ParsedList(entries, errors);
  }

  @override
  String? tryIt(List<String> entries, String text) {
    final words = text.toLowerCase().split(RegExp(r'\W+'));
    for (final e in entries) {
      if (words.contains(e)) return e;
    }
    return null;
  }

  @override
  String seal(Uint8List identity, String myId, String bodyJson) {
    sealed.add(bodyJson);
    return 'x1:${base64.encode(utf8.encode(bodyJson))}:AAAA';
  }

  @override
  String unseal(Uint8List identity, String myId, String sealed) {
    final parts = sealed.split(':');
    if (parts.length != 3 || parts[2] != 'AAAA') throw StateError('bad');
    return utf8.decode(base64.decode(parts[1]));
  }
}

class _M implements FilterMatcher {
  _M(this.lists);
  final List<Map<String, Object?>> lists;
  @override
  FilterVerdict check(String text) {
    final words = text.toLowerCase().split(RegExp(r'\W+'));
    FilterVerdict best = FilterVerdict.none;
    for (final l in lists) {
      if ((l['words'] as List).any(words.contains)) {
        final a = l['action'] == 'blur' ? FilterAction.blur : FilterAction.hide;
        if (best.action == FilterAction.none || a == FilterAction.hide) best = FilterVerdict(a, by: l['by'] as String?);
      }
    }
    return best;
  }
}

/// A test account with TRUST registered over the fakes; [route] answers its requests.
Future<({AppSession s, FakeKeyEngine engine, FakeFilterCore core, FakeTransport http})> trustAccount(
  TestWorld world, {
  HttpReply Function(Req r)? route,
  FakeKeyEngine? engine,
  ServerConfig config = const ServerConfig({'name': 'Ember Hall', 'version': '7.4.0'}),
  bool storedStateRefused = false,
}) async {
  final s = await world.addAccount(config: config);
  if (storedStateRefused) (s.account.trust as TofuTrustPolicy).storedStateRefused = true;
  final http = s.api.transport as FakeTransport;
  http.route = route;
  final e = engine ?? FakeKeyEngine();
  final core = FakeFilterCore();
  registerTrust(s, engine: e, filterCore: core);
  // Let the start-up reads (word filter, terms) finish.
  await Future<void>.delayed(Duration.zero);
  return (s: s, engine: e, core: core, http: http);
}

/// Answers requests from [m] ('GET /terms' → a body or an HttpReply), else 404.
HttpReply Function(Req r) routes(Map<String, Object> m) => (r) {
  final k = '${r.method} ${r.url.path.replaceFirst('/api', '')}';
  final v = m[k];
  if (v == null) return json(404, {'error': 'Not found.'});
  if (v is HttpReply) return v;
  return json(200, v);
};

/// TestFrame with the toaster inside the Navigator (its Dismiss button has a tooltip, which needs an Overlay).
class TrustFrame extends StatelessWidget {
  const TrustFrame({
    super.key,
    required this.world,
    required this.child,
    this.session,
    this.brightness = Brightness.dark,
  });
  final TestWorld world;
  final Widget child;
  final Session? session;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) => AppScope(
    services: world.services,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(brightness),
      builder: (context, child) => Theme(
        data: buildTheme(brightness, phone: MediaQuery.sizeOf(context).width <= 760),
        child: child!,
      ),
      home: Toaster(
        controller: world.services.toaster,
        child: session == null ? child : SessionScope(session: session!, child: child),
      ),
    ),
  );
}

/// The toasts shown, as text.
List<String> toasts(TestWorld w) => [for (final t in w.services.toaster.toasts) t.text];
