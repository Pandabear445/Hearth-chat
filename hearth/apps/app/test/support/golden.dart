// goldenMatrix (M4 spec §7.1): one golden per form factor and theme, plus a 1.5× text-scale variant, at
// test/<package>/goldens/<id>_<formFactor>_<theme>[_<variant>].png. Linux only (tag `golden`); exact match.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// What one golden case renders.
class GoldenCase {
  const GoldenCase(this.ff, this.brightness, this.textScale);
  final TestFF ff;
  final Brightness brightness;
  final double textScale;
  String get theme => brightness == Brightness.dark ? 'dark' : 'light';
}

/// [pump] builds the screen for the case and brings it to the state to capture (it may tap and type). The golden
/// is taken of the whole window.
void goldenMatrix(
  String id,
  Future<void> Function(WidgetTester tester, GoldenCase c) pump, {
  List<TestFF> formFactors = TestFF.values,
  List<Brightness> themes = const [Brightness.dark, Brightness.light],
  bool textScaleVariant = true,
  String? variant,
}) {
  final cases = <(GoldenCase, String)>[
    for (final ff in formFactors)
      for (final b in themes) (GoldenCase(ff, b, 1.0), ''),
    if (textScaleVariant) (GoldenCase(formFactors.first, themes.first, 1.5), '_text150'),
  ];
  for (final (c, extra) in cases) {
    final name = '${id}_${c.ff.name}_${c.theme}${variant == null ? '' : '_$variant'}$extra';
    testWidgets(
      'golden $name',
      (tester) async {
        useWindow(tester, c.ff.size, textScale: c.textScale);
        await pump(tester, c);
        await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/$name.png'));
      },
      tags: const ['golden'],
      skip: !Platform.isLinux,
      variant: TargetPlatformVariant.only(c.ff.platform),
    );
  }
}
