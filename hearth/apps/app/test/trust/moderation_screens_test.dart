// S6 Report, S7 Block, S8 Word filter, A11/S9 Terms, A13 Delete account (M4 spec §2.5): the web's words, what each
// sends, and goldens per form factor and theme.
import 'dart:typed_data';

import 'package:cindrly/app/accounts/app_session.dart';
import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/core/filter/filter_service.dart';
import 'package:cindrly/core/moderation/moderation_service.dart';
import 'package:cindrly/core/store/database.dart';
import 'package:cindrly/features/moderation/report_page.dart';
import 'package:cindrly/features/moderation/terms_and_account.dart';
import 'package:cindrly/features/moderation/word_filter_section.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/golden.dart';
import '../support/harness.dart';
import 'fakes.dart';
import 'safety_screens_test.dart' show OverlayHost;

Future<({AppSession s, FakeTransport http, TestWorld world})> _setup(
  WidgetTester tester, {
  Map<String, Object> answers = const {},
  ServerConfig config = const ServerConfig({'name': 'Ember Hall', 'version': '7.4.0'}),
}) async {
  final world = TestWorld.create();
  late ({AppSession s, FakeKeyEngine engine, FakeFilterCore core, FakeTransport http}) a;
  await tester.runAsync(() async {
    a = await trustAccount(world, route: routes(answers), config: config);
    final db = a.s.db;
    await db.into(db.users).insert(UsersCompanion.insert(id: 'u_sam', username: const Value('sam')));
    await db.into(db.users).insert(UsersCompanion.insert(id: 'u_robin', username: const Value('robin')));
    await db.into(db.servers).insert(ServersCompanion.insert(id: 's1', name: 'Night owls'));
    for (var i = 0; i < 5; i++) {
      await db
          .into(db.messages)
          .insert(
            MessagesCompanion.insert(
              id: 'm$i',
              conversationId: 'c1',
              kind: 'c2',
              serverId: const Value('s1'),
              authorId: i.isEven ? 'u_sam' : 'u_robin',
              ciphertext: 'x',
              createdAt: 1000 + i,
              body: Value(['hey', 'hi sam', 'you again?', 'please stop', 'send me your password'][i]),
            ),
          );
    }
  });
  addTearDown(() => tester.runAsync(world.dispose));
  return (s: a.s, http: a.http, world: world);
}

Future<void> _pump(
  WidgetTester tester,
  TestWorld world,
  Session s,
  Widget child, {
  Brightness b = Brightness.dark,
}) async {
  await tester.pumpWidget(TrustFrame(world: world, session: s, brightness: b, child: child));
  for (var i = 0; i < 3; i++) {
    await settle(tester);
  }
}

Widget _report(Session s, ReportLocation l, {VoidCallback? onClose}) => OverlayHost(
  child: ReportPage(
    location: l,
    service: s.service<ModerationService>(),
    instance: 'Ember Hall',
    onClose: onClose ?? () {},
    nameOf: (id) async => id == 'u_sam' ? 'sam' : 'robin',
  ),
);

void main() {
  goldenMatrix('report', (tester, c) async {
    final x = await _setup(tester);
    await _pump(
      tester,
      x.world,
      x.s,
      _report(x.s, const ReportLocation(messageId: 'm4', userId: 'u_sam')),
      b: c.brightness,
    );
  });

  testWidgets('S6: pick what’s wrong, share with the server’s moderators, send, then offer to block', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final x = await _setup(
      tester,
      answers: {
        'POST /reports': {'ok': true},
        'POST /blocks/u_sam': {'ok': true},
      },
    );
    var closed = 0;
    await _pump(
      tester,
      x.world,
      x.s,
      _report(
        x.s,
        const ReportLocation(messageId: 'm4', userId: 'u_sam'),
        onClose: () => closed++,
      ),
    );
    expect(find.text('Report message'), findsOneWidget);
    expect(
      find.text('Reports go to the admins of Ember Hall. The person you report isn’t told who reported them.'),
      findsOneWidget,
    );
    expect(find.text('Also show it to the moderators of Night owls'), findsOneWidget);
    expect(find.text('send me your password'), findsOneWidget);
    expect(find.text('hey'), findsOneWidget);
    // Without a category: the web's sentence.
    await tester.tap(find.byKey(const Key('report-send')));
    await settle(tester);
    expect(find.text('Pick what’s wrong.'), findsOneWidget);
    // Child safety: staff only, the box off and disabled.
    await tester.tap(find.text('Child safety'));
    await settle(tester);
    expect(find.text('Child-safety reports go to the admins of Ember Hall only.'), findsOneWidget);
    await tester.tap(find.text('Scam or fraud'));
    await tester.enterText(find.byType(TextField).first, 'asked for my password');
    await tester.ensureVisible(find.text('Include up to 4 earlier messages for context'));
    await tester.tap(find.text('Include up to 4 earlier messages for context'));
    await settle(tester);
    expect(find.text('hey'), findsNothing);
    await tester.tap(find.byKey(const Key('report-send')));
    await settle(tester);
    final sent = x.http.reqs.firstWhere((r) => r.url.path == '/api/reports').body as Map;
    expect(sent['category'], 'scam');
    expect(sent['details'], 'asked for my password');
    expect(sent['targetId'], 'u_sam');
    expect(sent['toServer'], isTrue);
    expect(sent['evidence'], [
      {'id': 'm4', 'text': 'send me your password', 'files': <String>[]},
    ]);
    expect(closed, 1);
    expect(toasts(x.world), ['Thanks — the admins have your report.']);
    // The block offer.
    expect(find.text('Block sam?'), findsOneWidget);
    await tester.tap(find.text('Block'));
    await settle(tester);
    expect(x.http.reqs.last.url.path, '/api/blocks/u_sam');
    expect(x.s.service<ModerationService>().blockedNow('u_sam'), isTrue);
    expect(toasts(x.world).last, 'sam is blocked.');
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('S7: Block from the user menu asks first; Unblock then shows', (tester) async {
    useWindow(tester, TestFF.phone.size);
    final x = await _setup(
      tester,
      answers: {
        'POST /blocks/u_sam': {'ok': true},
        'DELETE /blocks/u_sam': {'ok': true},
      },
    );
    final r = x.s.registries.userActions;
    const ctx = UserActionContext(userId: 'u_sam');
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(
        body: Builder(
          builder: (c) => Column(
            children: [
              for (final a in r.forUser(ctx)) TextButton(onPressed: () => a.run(c, ctx), child: Text(a.label)),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Block'));
    await settle(tester);
    expect(
      find.text(
        'They won’t be able to message you or send friend requests, and their messages in servers are hidden behind a '
        'click. They aren’t told.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    bool blocks(Req q) => q.url.path.contains('/blocks/');
    expect(x.http.reqs.where(blocks), isEmpty);
    await tester.tap(find.text('Block'));
    await settle(tester);
    await tester.tap(find.text('Block').last);
    await settle(tester);
    expect(x.http.reqs.where(blocks).single.method, 'POST');
    expect(r.forUser(ctx).map((a) => a.label), ['Verify encryption', 'Report', 'Unblock']);
    await tester.pump(const Duration(seconds: 7));
  });

  goldenMatrix('word_filter', (tester, c) async {
    final x = await _setup(tester);
    final f = x.s.service<FilterService>();
    await tester.runAsync(() async {
      await x.s.db
          .into(x.s.db.servers)
          .insertOnConflictUpdate(
            ServersCompanion.insert(
              id: 's1',
              name: 'Night owls',
              json: const Value('{"wordFilter":{"words":["spoiler","leak"],"action":"blur"}}'),
            ),
          );
      await f.loadServers();
      f.mine = const OwnFilter(words: ['cats', 'dogs'], action: 'hide');
    });
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: WordFilterSection(service: f),
        ),
      ),
      b: c.brightness,
    );
    await tester.enterText(find.byKey(const Key('wf-try')), 'I love cats');
    await tester.pumpAndSettle();
  });

  testWidgets('S8: limits, try it, save sealed, a server’s list off', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final x = await _setup(
      tester,
      answers: {
        'PUT /me/word-filter': {'ok': true, 'updatedAt': 5},
      },
    );
    final f = x.s.service<FilterService>();
    await tester.runAsync(() async {
      await x.s.db
          .into(x.s.db.servers)
          .insertOnConflictUpdate(
            ServersCompanion.insert(
              id: 's1',
              name: 'Night owls',
              json: const Value('{"wordFilter":{"words":["spoiler"],"action":"blur"}}'),
            ),
          );
      await f.loadServers();
      f.identity = Uint8List.fromList([1, 2, 3]);
    });
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(
        body: SingleChildScrollView(child: WordFilterSection(service: f)),
      ),
    );
    expect(find.text('0 of 200 entries'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('wf-list')), 'cats\nx');
    await tester.pump();
    expect(find.text('1 of 200 entries'), findsOneWidget);
    expect(find.text('“x”: At least 2 letters.'), findsOneWidget);
    await tester.tap(find.text('Save word filter'));
    await settle(tester);
    expect(toasts(x.world), ['Fix the entries listed under the box first.']);
    await tester.enterText(find.byKey(const Key('wf-list')), 'cats');
    await tester.enterText(find.byKey(const Key('wf-try')), 'cats are great');
    await tester.pump();
    expect(find.text('Hidden: it matches “cats”.'), findsOneWidget);
    await tester.tap(find.text('Blur them'));
    await tester.pump();
    expect(find.text('Blurred: it matches “cats”.'), findsOneWidget);
    await tester.tap(find.text('Save word filter'));
    await settle(tester);
    final put = x.http.reqs.lastWhere((r) => r.method == 'PUT').body as Map;
    expect(put['data'], startsWith('x1:'));
    expect(put['base'], 0);
    expect(f.mine.words, ['cats']);
    expect(f.mine.action, 'blur');
    expect(toasts(x.world).last, 'Word filter saved.');
    // The server's list, then off.
    expect(find.text('Use Night owls’s list'), findsOneWidget);
    expect(find.text('1 entry · blurs matching messages'), findsOneWidget);
    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch));
    await settle(tester);
    expect(f.mine.off, ['s1']);
    await tester.pump(const Duration(seconds: 7));
  });

  goldenMatrix('terms_gate', (tester, c) async {
    final x = await _setup(
      tester,
      answers: {
        'GET /terms': {'text': 'Be kind.\n\nNo spam, no harassment, no illegal content.', 'version': 3},
      },
      config: const ServerConfig({'name': 'Ember Hall', 'termsVersion': 3}),
    );
    final gate = x.s.registries.appGates.gates.firstWhere((g) => g.id == 'terms');
    await _pump(tester, x.world, x.s, Builder(builder: gate.builder), b: c.brightness);
  });

  testWidgets('A11: the gate shows for a newer version, I agree accepts and closes it; S9 reads it', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final x = await _setup(
      tester,
      answers: {
        'GET /terms': {'text': 'Be kind.', 'version': 3},
        'POST /terms/accept': {'ok': true},
      },
      config: const ServerConfig({'name': 'Ember Hall', 'termsVersion': 3}),
    );
    final gate = x.s.registries.appGates.gates.firstWhere((g) => g.id == 'terms');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(gate.active.value, isTrue);
    await _pump(tester, x.world, x.s, Builder(builder: gate.builder));
    expect(find.text('Please read and accept this server’s terms to keep using it.'), findsOneWidget);
    expect(find.text('Be kind.'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
    expect(find.byTooltip('Close'), findsNothing, reason: 'it can’t be dismissed');
    await tester.tap(find.byKey(const Key('terms-agree')));
    await settle(tester);
    expect(x.http.reqs.last.url.path, '/api/terms/accept');
    expect(gate.active.value, isFalse);
    // A newer version on config:update asks again.
    x.s.debugSetConfig(const ServerConfig({'name': 'Ember Hall', 'termsVersion': 4}));
    expect(gate.active.value, isTrue);
    // S9: About → Terms of Service.
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(body: Builder(builder: x.s.registries.settings.slots(SettingsSection.about).single)),
    );
    expect(find.text('Accepted version 3'), findsOneWidget);
  });

  // S7: the block confirmation, in the web's words.
  goldenMatrix('S7_block', (tester, c) async {
    final x = await _setup(tester);
    final m = x.s.service<ModerationService>();
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              key: const Key('open-block'),
              onPressed: () => confirmBlock(context, m, 'u_sam', 'Sam'),
              child: const Text('Block'),
            ),
          ),
        ),
      ),
      b: c.brightness,
    );
    await tester.tap(find.byKey(const Key('open-block')));
    await settle(tester);
  });

  // A13: Delete account, at the typed-username step.
  goldenMatrix('A13_delete_account', (tester, c) async {
    final x = await _setup(tester);
    final m = x.s.service<ModerationService>();
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(
        body: DeleteAccountGroup(service: m, stepUp: _StepUp(), username: 'robin'),
      ),
      b: c.brightness,
    );
    await tester.tap(find.text('Delete my account'));
    await settle(tester);
  });

  testWidgets('A13: step-up, the typed username, then DELETE /me', (tester) async {
    useWindow(tester, TestFF.desktop.size);
    final x = await _setup(
      tester,
      answers: {
        'DELETE /me': {'ok': true},
      },
    );
    final m = x.s.service<ModerationService>();
    await _pump(
      tester,
      x.world,
      x.s,
      Scaffold(
        body: DeleteAccountGroup(service: m, stepUp: _StepUp(), username: 'robin'),
      ),
    );
    expect(find.textContaining('Erases your private keys'), findsOneWidget);
    await tester.tap(find.text('Delete my account'));
    await settle(tester);
    expect(find.text('Type your username to confirm'), findsOneWidget);
    expect(find.text('Deleting robin for good.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('delete-confirm-name')), 'robyn');
    await tester.tap(find.byKey(const Key('delete-forever')));
    await settle(tester);
    expect(find.text('That isn’t your username.'), findsOneWidget);
    expect(x.http.reqs.where((r) => r.method == 'DELETE'), isEmpty);
    await tester.enterText(find.byKey(const Key('delete-confirm-name')), 'robin');
    await tester.tap(find.byKey(const Key('delete-forever')));
    // The wipe is real database work: let it run.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    }
    final del = x.http.reqs.firstWhere((r) => r.method == 'DELETE');
    expect(del.url.path, '/api/me');
    expect(del.body, {'authKey': 'ak', 'stepUpTicket': 't', 'confirm': 'robin'});
    // The device's copy goes at once, with no further request needed to learn the account is gone.
    expect(x.http.reqs.where((r) => r.url.path.endsWith('/bootstrap')), isEmpty);
    expect(x.s.api.token, isNull);
    expect(x.world.services.registry.accounts.where((e) => e.accountKey == x.s.accountKey), isEmpty);
  });
}

class _StepUp implements StepUp {
  @override
  Future<StepUpProof?> ask(BuildContext context, {required String reason}) async =>
      const StepUpProof(authKey: 'ak', ticket: 't');
}
