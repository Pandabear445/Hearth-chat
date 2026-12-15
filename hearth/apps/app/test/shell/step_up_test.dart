// A8 "Confirm it’s you" (M4 spec §2.1): password, plus the code when two-factor is on; the web's error sentences;
// the proof handed back (the ticket in place of a code already used).
import 'package:cindrly/app/contracts/ports.dart';
import 'package:cindrly/core/account/account.dart';
import 'package:cindrly/core/api/api_error.dart';
import 'package:cindrly/features/auth/step_up_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/golden.dart';
import '../support/harness.dart';

class _Host extends StatelessWidget {
  const _Host({required this.stepUp, required this.onProof});
  final StepUp stepUp;
  final void Function(StepUpProof?) onProof;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () async => onProof(await stepUp.ask(context, reason: 'Deleting your account needs your password.')),
        child: const Text('go'),
      ),
    ),
  );
}

Future<List<StepUpProof?>> open(
  WidgetTester tester,
  StepUpCheck check, {
  bool twoFactor = false,
  Brightness brightness = Brightness.dark,
}) async {
  final world = TestWorld.create();
  final proofs = <StepUpProof?>[];
  await tester.pumpWidget(
    TestFrame(
      world: world,
      brightness: brightness,
      child: _Host(
        stepUp: AccountStepUp(check: check, twoFactorOn: () async => twoFactor),
        onProof: proofs.add,
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
  return proofs;
}

void main() {
  testWidgets('without two-factor: password only, and the proof carries its key', (tester) async {
    final seen = <(String, String?)>[];
    final proofs = await open(tester, (pw, code) async {
      seen.add((pw, code));
      return (authKey: 'ak-1', ticket: null);
    });
    expect(find.text('Confirm it’s you'), findsOneWidget);
    expect(find.byKey(const Key('stepup-code')), findsNothing);
    await tester.tap(find.byKey(const Key('stepup-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Enter your password.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('stepup-password')), 'hunter22');
    await tester.tap(find.byKey(const Key('stepup-confirm')));
    await tester.pumpAndSettle();
    expect(seen, [('hunter22', null)]);
    expect(proofs.single!.body(), {'authKey': 'ak-1'});
  });

  testWidgets('a wrong password says so and keeps the dialog open', (tester) async {
    final proofs = await open(tester, (pw, code) async => throw AccountError('bad_password', 'x'));
    await tester.enterText(find.byKey(const Key('stepup-password')), 'nope');
    await tester.tap(find.byKey(const Key('stepup-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('That password isn’t right.'), findsOneWidget);
    expect(proofs, isEmpty);
  });

  testWidgets('with two-factor: asks for the code; a used code asks for a new one; the ticket stands in', (
    tester,
  ) async {
    var n = 0;
    final proofs = await open(tester, twoFactor: true, (pw, code) async {
      if (n++ == 0) throw ApiError(401, 'used', code: 'bad_2fa', codeUsed: true);
      return (authKey: 'ak-2', ticket: 'tk-9');
    });
    expect(find.text('Code from your app (or a backup code)'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('stepup-password')), 'hunter22');
    await tester.tap(find.byKey(const Key('stepup-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Enter the code from your app.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('stepup-code')), '123456');
    await tester.tap(find.byKey(const Key('stepup-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('That code has been used. Enter a new one to try again.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('stepup-code')), '654321');
    await tester.tap(find.byKey(const Key('stepup-confirm')));
    await tester.pumpAndSettle();
    expect(proofs.single!.body(), {'authKey': 'ak-2', 'stepUpTicket': 'tk-9'});
  });

  testWidgets('Cancel returns null', (tester) async {
    final proofs = await open(tester, (pw, code) async => (authKey: 'x', ticket: null));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(proofs, [null]);
  });

  goldenMatrix('A8', (tester, c) async {
    await open(tester, twoFactor: true, brightness: c.brightness, (pw, code) async => (authKey: 'x', ticket: null));
  });
}
