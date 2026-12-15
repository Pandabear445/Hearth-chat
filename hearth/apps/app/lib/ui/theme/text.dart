// The type scale (M4 spec §4.3). Figtree and Bricolage are variable fonts and Flutter does not map fontWeight to the
// wght axis on every platform, so every style sets both (and Figtree's default instance is Light 300, which is what
// a style without the axis would show).
import 'package:flutter/widgets.dart';

import 'tokens.dart';

abstract final class Fonts {
  static const text = 'Figtree';
  static const textFallback = ['FigtreeExt', 'NotoEmoji'];
  static const display = 'Bricolage';
  static const displayFallback = ['BricolageExt', 'FigtreeExt', 'NotoEmoji'];
  static const mono = 'CindrlyMono';
  static const monoFallback = ['CindrlyMonoExt', 'NotoEmoji'];
}

/// A text style in one of the bundled families with [weight] on both fontWeight and the wght axis.
TextStyle cindrlyStyle({
  String family = Fonts.text,
  required double size,
  double weight = 400,
  double? height,
  double letterSpacingEm = 0,
  Color? color,
  FontStyle? fontStyle,
}) {
  final fallback = switch (family) {
    Fonts.display => Fonts.displayFallback,
    Fonts.mono => Fonts.monoFallback,
    _ => Fonts.textFallback,
  };
  return TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: size,
    fontWeight: FontWeight.values[((weight / 100).round() - 1).clamp(0, 8)],
    fontVariations: [FontVariation('wght', weight)],
    height: height,
    letterSpacing: letterSpacingEm == 0 ? null : letterSpacingEm * size,
    color: color,
    fontStyle: fontStyle,
  );
}

/// The named styles of §4.3, coloured for one theme.
class CindrlyText {
  CindrlyText(this.t, {this.phone = false});
  final CindrlyTokens t;
  final bool phone;

  TextStyle get body => cindrlyStyle(size: 15, height: 1.45, color: t.text);
  TextStyle get message => cindrlyStyle(size: 15, height: 1.5, color: t.msgText);
  TextStyle get messageName => cindrlyStyle(size: 15, height: 1.35, weight: 600, color: t.text);
  TextStyle get meta => cindrlyStyle(size: 12, color: t.muted);
  TextStyle get metaStrong => cindrlyStyle(size: 12, weight: 600, color: t.muted);
  TextStyle get rowLabel => cindrlyStyle(size: 15, weight: 600, color: t.text2);
  TextStyle get rowLabelSmall => cindrlyStyle(size: 14, weight: 600, color: t.text2);
  TextStyle get groupLabel => cindrlyStyle(size: 12, weight: 700, letterSpacingEm: 0.02, color: t.muted);
  TextStyle get button => cindrlyStyle(size: 14, weight: 600);
  TextStyle get badge => cindrlyStyle(size: 11, height: 18 / 11, weight: 700, color: const Color(0xFFFFFFFF));
  TextStyle get title => cindrlyStyle(family: Fonts.display, size: 15, weight: 700, letterSpacingEm: -0.015, color: t.text);
  TextStyle get dialogTitle =>
      cindrlyStyle(family: Fonts.display, size: 19, weight: 800, letterSpacingEm: -0.02, color: t.text);
  TextStyle get display =>
      cindrlyStyle(family: Fonts.display, size: phone ? 32 : 30, weight: 800, letterSpacingEm: -0.015, color: t.text);
  TextStyle get code => cindrlyStyle(family: Fonts.mono, size: 13, height: 1.5, color: t.msgText);
  TextStyle get safety =>
      cindrlyStyle(family: Fonts.mono, size: phone ? 15 : 17, letterSpacingEm: 0.04, color: t.text);
  TextStyle get small => cindrlyStyle(size: 13, height: 1.4, color: t.text2);
  TextStyle get label => cindrlyStyle(size: 13, weight: 600, color: t.text2);
}
