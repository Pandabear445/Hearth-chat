// S1-S5, S10, A15 (M4 spec §2.5): the safety number with its warnings and buttons, Get verified, the header badge,
// Your keys, the welcome card, and what registerTrust puts in the registries. Goldens per form factor and theme.
import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/keys/key_engine.dart';
import 'package:cindrly/core/moderation/moderation_service.dart';
import 'package:cindrly/core/trust/trust_service.dart';
import 'package:cindrly/features/safety/own_keys.dart';
import 'package:cindrly/features/safety/safety_number_page.dart';
import 'package:drift/drift.dart' show Value;
import 'package:cindrly/core/store/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/golden.dart';
import '../support/harness.dart';
import 'fakes.dart';

/// An overlay page as OverlayLayer shows it (a 480-wide card on wider screens, the page on phones).
class OverlayHost extends StatelessWidget {
  const OverlayHost({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width <= 760;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: phone
          ? SafeArea(child: child)
          : Center(
              child: Container(
                width: 480,
                decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(18)),
                clipBehavior: Clip.antiAlias,
                child: Material(type: MaterialType.transparency, child: child),
              ),
            ),
    );
  }
}

Future<({AppSession s, FakeKeyEngine engine, FakeTransport http, TestWorld world})> _setup(
  WidgetTester tester, {
  FakeKeyEngine? engine,
  Map<String, Object> answers = const {},
  bool storedStateRefused = false,
}) async {
  final world = TestWorld.create();
  late ({AppSession s, FakeKeyEngine engine, FakeFilterCore core, FakeTransport http}) a;
  await tester.runAsync(() async {
    a = await trustAccount(
      world,
      engine: engine,
      storedStateRefused: storedStateRefused,
      route: routes({
        'GET /users/u_sam': {'id': 'u_sam'},
        ...answers,
      }),
    );
    await a.s.db.into(a.s.db.users).insert(UsersCompanion.insert(id: 'u_sam', username: const Value('sam')));
  });
  addTearDown(() => tester.runAsync(world.dispose));
  return (s: a.s, engine: a.engine, http: a.http, world: world);
}

Future<void> _pump(
  WidgetTester tester,
  TestWorld world,
  Session s,
  Widget child, {
  Brightness b = Brightness.dark,
}) async {
  await tester.pumpWidget(TrustFrame(world: world, session: s, brightness: b, child: child));
  await settle(tester);
  await settle(tester);
}

FakeKeyEngine _engine({bool changed = false, bool vouch = false}) => FakeKeyEngine()
  ..view = SafetyView(
    groups: sampleGroups,
    changed: changed,
    vouch: vouch,
    madeTheLink: false,
    meAwaiting: false,
    publicKey: 'K1',
  );

Widget _page(Session s, String uid, {VoidCallback? onClose}) => OverlayHost(
  child: SafetyNumberPage(userId: uid, service: s.service<TrustService>(), onClose: onClose ?? () {}),
);

void main() {
  goldenMatrix('safety_number', (tester, c) async {
    final x = await _setup(tester, engine: _engine());
    await _pump(tester, x.world, x.s, _page(x.s, 'u_sam'), b: c.brightness);
  });

  goldenMatrix('safety_changed', textScaleVariant: false, (tester, c) async {
    final x = await _setup(tester, engine: _engine(changed: true));
    await _pump(tester, x.world, x.s, _page(x.s, 'u_sam'), b: c.brightness);
  });

  testWidgets('S1: the web’s words, 12 groups, and “Numbers match” accepts', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final x = await _setup(tester, engine: _engine());
    var closed = 0;
    await _pump(tester, x.world, x.s, _page(x.s, 'u_sam', onClose: () => closed++));
    expect(find.text('Verify encryption'), findsOneWidget);
    expect(find.textContaining('Compare these numbers with sam in person or on a call.'), findsOneWidget);
    for (final g in sampleGroups) {
      expect(find.text(g), findsOneWidget);
    }
    expect(find.text('Close'), findsOneWidget);
    await tester.tap(find.byKey(const Key('safety-confirm')));
    await settle(tester);
    expect(x.engine.calls, contains('acceptShown u_sam K1'));
    expect(toasts(x.world), ['sam is verified on this device.']);
    expect(closed, 1);
    await tester.pump(const Duration(seconds: 7)); // the toast's timer
  });

  testWidgets('S1: a changed key warns; a held person is vouched for with the server', (tester) async {
    useWindow(tester, TestFF.phone.size);
    final x = await _setup(
      tester,
      engine: _engine(changed: true, vouch: true),
      answers: {
        'POST /users/u_sam/keys/verify': {'ok': true, 'verified': true, 'everywhere': true},
      },
    );
    await _pump(tester, x.world, x.s, _page(x.s, 'u_sam'));
    expect(find.text('Security key changed'), findsOneWidget);
    expect(find.textContaining('keys are different from the ones this device saw before'), findsOneWidget);
    expect(find.textContaining('reset their password without their recovery key'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    expect(find.text('Numbers match — verify and share keys'), findsOneWidget);
    await tester.tap(find.byKey(const Key('safety-confirm')));
    await settle(tester);
    expect(x.http.reqs.where((r) => r.url.path.endsWith('/keys/verify')), hasLength(1));
    expect(toasts(x.world).single, startsWith('sam is verified. Everyone’s apps share the keys'));
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('S1: keys that change while the numbers are read out are not trusted; the new numbers load', (
    tester,
  ) async {
    useWindow(tester, TestFF.desktop.size);
    final x = await _setup(tester, engine: _engine());
    var closed = 0;
    await _pump(tester, x.world, x.s, _page(x.s, 'u_sam', onClose: () => closed++));
    expect(find.text('Verify encryption'), findsOneWidget);
    // The server swaps in another key: the key manager's record now has K2, and its numbers say so.
    x.engine
      ..current['u_sam'] = 'K2'
      ..view = SafetyView(
        groups: sampleGroups.reversed.toList(),
        changed: true,
        vouch: false,
        madeTheLink: false,
        meAwaiting: false,
        publicKey: 'K2',
      );
    await tester.tap(find.byKey(const Key('safety-confirm')));
    await settle(tester);
    expect(x.engine.calls, contains('refused u_sam'));
    expect(x.engine.calls, isNot(contains('acceptShown u_sam K2')));
    expect(closed, 0);
    expect(toasts(x.world).single, startsWith('sam’s keys changed while you were comparing.'));
    expect(find.text('Security key changed'), findsOneWidget);
    expect(find.text('Numbers match — trust new key'), findsOneWidget);
    await tester.tap(find.byKey(const Key('safety-confirm')));
    await settle(tester);
    expect(x.engine.calls, contains('acceptShown u_sam K2'));
    expect(closed, 1);
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('S1: no numbers to compare shows the key manager’s sentence', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final x = await _setup(tester, engine: FakeKeyEngine()..viewError = 'Your own keys haven’t been checked.');
    await _pump(tester, x.world, x.s, _page(x.s, 'u_sam'));
    expect(find.text('Your own keys haven’t been checked.'), findsOneWidget);
  });

  goldenMatrix('get_verified', (tester, c) async {
    final world = TestWorld.create();
    await tester.pumpWidget(
      TrustFrame(
        world: world,
        brightness: c.brightness,
        child: OverlayHost(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: GetVerifiedBody(
              verifiers: const Verifiers(
                waiting: true,
                people: [
                  Verifier('u1', 'Alex', ['Ember Hall', 'Night owls']),
                  Verifier('u2', 'Sam', ['Ember Hall', 'Book club', 'Gamers', 'Hikers']),
                ],
              ),
              onCompare: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('S4: the server’s verifiers, and the fallbacks', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final opened = <String>[];
    final world = TestWorld.create();
    Future<void> show(Verifiers v) async {
      await tester.pumpWidget(
        TrustFrame(
          world: world,
          child: Scaffold(
            body: GetVerifiedBody(verifiers: v, onCompare: opened.add),
          ),
        ),
      );
    }

    await show(const Verifiers(waiting: false, people: []));
    expect(find.text('You’re verified everywhere already.'), findsOneWidget);
    await show(const Verifiers(waiting: true, people: []));
    expect(find.textContaining('Ask an admin of this Cindrly server to verify you'), findsOneWidget);
    await show(
      const Verifiers(
        waiting: true,
        people: [
          Verifier('u1', 'Alex', ['Ember Hall']),
        ],
      ),
    );
    await tester.tap(find.text('Compare safety numbers'));
    expect(opened, ['u1']);
  });

  testWidgets('S2/S5: the header badge says Key changed or Not verified and opens S1', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final e = FakeKeyEngine()..trust['u_sam'] = UserTrust.keyChanged;
    final x = await _setup(tester, engine: e);
    await tester.runAsync(() => x.s.db.into(x.s.db.dms).insert(DmsCompanion.insert(id: 'd1', userId: 'u_sam')));
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(
        body: Builder(builder: (c) => x.s.registries.headerSlots.build(HeaderSlot.encryption, c, const DmRef('d1'))!),
      ),
    );
    expect(find.text('Key changed'), findsOneWidget);
    await tester.tap(find.byKey(const Key('encryption-badge')));
    await settle(tester);
    expect(x.s.nav.overlays.value, [const SafetyLocation('u_sam')]);
    // The composer gate says why sending waits.
    late String? reason;
    await tester.runAsync(
      () async => reason = await x.s.registries.composerGates.reasonFor(const DmRef('d1')).firstWhere((r) => r != null),
    );
    expect(reason, contains('sam’s security key changed'));
  });

  goldenMatrix('own_keys', (tester, c) async {
    final e = FakeKeyEngine()
      ..summary = const TrustSummary(ownProven: true, fingerprint: null, pinned: 12, verified: 3, changed: ['u9']);
    final x = await _setup(tester, engine: e);
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: OwnKeysGroup(service: x.s.service<TrustService>(), actions: x.s.service<TrustActions>()),
        ),
      ),
      b: c.brightness,
    );
  });

  goldenMatrix('welcome', (tester, c) async {
    final world = TestWorld.create();
    await tester.pumpWidget(
      TrustFrame(
        world: world,
        brightness: c.brightness,
        child: WelcomeCard(onDone: () {}, onOwnNumber: () {}),
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('A15 shows once: Got it is remembered', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final x = await _setup(tester);
    final gate = x.s.registries.appGates.gates.firstWhere((g) => g.id == 'welcome');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(gate.active.value, isTrue);
    await _pump(tester, x.world, x.s, Builder(builder: gate.builder));
    await tester.tap(find.text('Got it'));
    await settle(tester);
    expect(gate.active.value, isFalse);
    late String? kept;
    await tester.runAsync(() async => kept = await x.s.db.getMeta(WelcomeGate.meta));
    expect(kept, '1');
  });

  testWidgets('A15 reset notice: stored pins that could not be read back are announced until Got it', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final quiet = await _setup(tester);
    final none = quiet.s.registries.appGates.gates.firstWhere((g) => g.id == 'trust-reset');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(none.active.value, isFalse, reason: 'pins read back: no notice');

    final x = await _setup(tester, storedStateRefused: true);
    final gate = x.s.registries.appGates.gates.firstWhere((g) => g.id == 'trust-reset');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(gate.active.value, isTrue);
    late String? kept;
    await tester.runAsync(() async => kept = await x.s.db.getMeta(TrustResetGate.meta));
    expect(kept, '1', reason: 'kept across a restart until acknowledged');
    await _pump(tester, x.world, x.s, Builder(builder: gate.builder));
    expect(find.text('Your verified contacts were reset'), findsOneWidget);
    expect(find.textContaining('Compare safety numbers again'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await settle(tester);
    expect(gate.active.value, isFalse);
    await tester.runAsync(() async => kept = await x.s.db.getMeta(TrustResetGate.meta));
    expect(kept, '0');
  });

  goldenMatrix('trust_reset', textScaleVariant: false, (tester, c) async {
    final world = TestWorld.create();
    await tester.pumpWidget(
      TrustFrame(
        world: world,
        brightness: c.brightness,
        child: WelcomeCard(reset: true, onDone: () {}, onOwnNumber: () {}),
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('registerTrust fills the registries and replaces the stub ports', (tester) async {
    final x = await _setup(tester);
    final r = x.s.registries;
    expect(x.s.service<TrustPort>(), isA<TrustService>());
    expect(x.s.service<ModerationActions>(), isA<ModerationService>());
    expect(r.routes.handles(const SafetyLocation('u')), isTrue);
    expect(r.routes.handles(const ReportLocation(userId: 'u')), isTrue);
    expect(r.settings.entry(SettingsSection.privacy)!.title, 'Privacy & safety');
    expect(r.settings.slots(SettingsSection.about), isNotEmpty);
    expect(r.appGates.gates.map((g) => g.id), ['terms', 'trust-reset', 'welcome']);
    final other = r.userActions.forUser(const UserActionContext(userId: 'u_sam')).map((a) => a.label);
    expect(other, ['Verify encryption', 'Report', 'Block']);
    expect(r.userActions.forUser(const UserActionContext(userId: 'u_robin', isSelf: true)), isEmpty);
    final msg = r.messageActions.forMessage(
      const MessageActionContext(messageId: 'm', conversation: DmRef('d'), authorId: 'u_sam', own: false),
    );
    expect(msg.map((a) => a.label), ['Report message']);
  });
}
