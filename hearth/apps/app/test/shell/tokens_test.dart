// The colour tokens (M4 spec §4.2) meet WCAG contrast where text sits on them, in both themes.
import 'package:cindrly/ui/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (name, t) in [('dark', CindrlyTokens.darkTokens), ('light', CindrlyTokens.lightTokens)]) {
    group(name, () {
      test('body text and secondary text: 4.5:1 on every surface', () {
        for (final bg in [t.bg, t.s1, t.s2, t.s3, t.field]) {
          expect(contrastRatio(t.text, bg), greaterThanOrEqualTo(4.5));
          expect(contrastRatio(t.text2, bg), greaterThanOrEqualTo(4.5));
        }
      });

      test('muted text (meta lines): 3:1 on the surfaces it is used on', () {
        for (final bg in [t.bg, t.s1, t.s2]) {
          expect(contrastRatio(t.muted, bg), greaterThanOrEqualTo(3.0));
        }
      });

      test('accent: links 4.5:1, labels on the accent button 4.5:1, danger text 3:1', () {
        for (final bg in [t.s1, t.s2]) {
          expect(contrastRatio(t.accentInk, bg), greaterThanOrEqualTo(4.5));
          expect(contrastRatio(t.danger, bg), greaterThanOrEqualTo(3.0));
        }
        expect(contrastRatio(t.onAccent, t.accent), greaterThanOrEqualTo(4.5));
      });

      test('title bar text: 4.5:1 focused, 3:1 unfocused', () {
        expect(contrastRatio(t.titleBarText, t.titleBar), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(t.titleBarTextInactive, t.titleBar), greaterThanOrEqualTo(3.0));
      });
    });
  }
}
