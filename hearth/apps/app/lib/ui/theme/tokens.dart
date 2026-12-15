// Cindrly's design tokens (M4 spec §4.2, §4.4), copied from the web client's CSS variables (public/css/app.css
// 8-175). The dark palette is the base `:root` one; light is `[data-theme='light']`. Everything Cindrly-specific that
// Material 3's ColorScheme has no role for lives here, read with `context.tokens`.
import 'package:material_ui/material_ui.dart';

class CindrlyTokens extends ThemeExtension<CindrlyTokens> {
  const CindrlyTokens({
    required this.brightness,
    required this.bg,
    required this.s1,
    required this.s2,
    required this.s3,
    required this.field,
    required this.elev,
    required this.text,
    required this.text2,
    required this.muted,
    required this.msgText,
    required this.line,
    required this.line2,
    required this.hover,
    required this.active,
    required this.accent,
    required this.accentInk,
    required this.onAccent,
    required this.focus,
    required this.ok,
    required this.okInk,
    required this.idle,
    required this.dnd,
    required this.offline,
    required this.danger,
    required this.dangerFill,
    required this.board,
    required this.scrim,
    required this.nameDarken,
    required this.islandShadow,
    required this.popShadow,
    required this.islandHighlight,
    required this.titleBar,
    required this.titleBarText,
    required this.titleBarTextInactive,
  });

  final Brightness brightness;
  final Color bg, s1, s2, s3, field, elev;
  final Color text, text2, muted, msgText;
  final Color line, line2, hover, active;
  final Color accent, accentInk, onAccent, focus;
  final Color ok, okInk, idle, dnd, offline, danger, dangerFill, board;
  final Color scrim;

  /// How much role colours are darkened for contrast (0 dark, 0.28 light).
  final double nameDarken;
  final List<BoxShadow> islandShadow;
  final List<BoxShadow> popShadow;

  /// The 1 px inset top highlight of islands and popovers (`--hl`).
  final Color islandHighlight;

  /// The custom title bar on Windows and Linux (desktop/titlebar.html).
  final Color titleBar, titleBarText, titleBarTextInactive;

  bool get isDark => brightness == Brightness.dark;

  // Shared values (§4.2).
  static const _accent = Color(0xFFF2A541);
  static const _onAccent = Color(0xFF1A1407);
  static const _okInk = Color(0xFF0B1F14);
  static const _danger = Color(0xFFEF5466);
  static const _dangerFill = Color(0xFFD03449);
  static const _board = Color(0xFFB07CFF);

  static const darkTokens = CindrlyTokens(
    brightness: Brightness.dark,
    bg: Color(0xFF0D0C13),
    s1: Color(0xFF16141E),
    s2: Color(0xFF1B1925),
    s3: Color(0xFF272434),
    field: Color(0xFF111019),
    elev: Color(0xFF1E1C29),
    text: Color(0xFFEEEBF6),
    text2: Color(0xFFB9B2C9),
    muted: Color(0xFF918AA3),
    msgText: Color(0xFFDEDAE9),
    line: Color(0x12FFFFFF),
    line2: Color(0x1FFFFFFF),
    hover: Color(0x0DFFFFFF),
    active: Color(0x17FFFFFF),
    accent: _accent,
    accentInk: _accent,
    onAccent: _onAccent,
    focus: _accent,
    ok: Color(0xFF3FCF83),
    okInk: _okInk,
    idle: Color(0xFFF0C24B),
    dnd: Color(0xFFEF5466),
    offline: Color(0xFF7A7290),
    danger: _danger,
    dangerFill: _dangerFill,
    board: _board,
    scrim: Color(0x8C06040A),
    nameDarken: 0,
    // --island-shadow: --hl, 0 1px 2px rgb(0 0 0 / .25), 0 14px 34px -14px rgb(0 0 0 / .55)
    islandShadow: [
      BoxShadow(color: Color(0x40000000), offset: Offset(0, 1), blurRadius: 2),
      BoxShadow(color: Color(0x8C000000), offset: Offset(0, 14), blurRadius: 34, spreadRadius: -14),
    ],
    // --pop-shadow: --hl, 0 0 0 1px rgb(0 0 0 / .18), 0 10px 20px -6px rgb(0 0 0 / .4), 0 28px 60px -16px rgb(0 0 0 / .6)
    popShadow: [
      BoxShadow(color: Color(0x2E000000), spreadRadius: 1),
      BoxShadow(color: Color(0x66000000), offset: Offset(0, 10), blurRadius: 20, spreadRadius: -6),
      BoxShadow(color: Color(0x99000000), offset: Offset(0, 28), blurRadius: 60, spreadRadius: -16),
    ],
    islandHighlight: Color(0x0BFFFFFF),
    titleBar: Color(0xFF100E16),
    titleBarText: Color(0xFFB6AFC6),
    titleBarTextInactive: Color(0xFF847C97),
  );

  static const lightTokens = CindrlyTokens(
    brightness: Brightness.light,
    bg: Color(0xFFE8E6F0),
    s1: Color(0xFFF6F5FB),
    s2: Color(0xFFFFFFFF),
    s3: Color(0xFFEDEBF4),
    field: Color(0xFFF4F3F9),
    elev: Color(0xFFFFFFFF),
    text: Color(0xFF1E1A28),
    text2: Color(0xFF4F4860),
    muted: Color(0xFF6E697E),
    msgText: Color(0xFF2C2738),
    line: Color(0x17281450),
    line2: Color(0x29281450),
    hover: Color(0x0B281450),
    active: Color(0x16281450),
    accent: _accent,
    // The accent mixed 68% with black in OKLab (app.css: color-mix(in oklab, var(--accent) 68%, #000)), as Chromium
    // computes it for `a` on the light theme: rgb(144, 97, 35).
    accentInk: Color(0xFF906123),
    onAccent: _onAccent,
    focus: Color(0xFF906123),
    ok: Color(0xFF2E965F),
    okInk: _okInk,
    idle: Color(0xFF9F8132),
    dnd: Color(0xFFE04B5D),
    offline: Color(0xFF888297),
    danger: _danger,
    dangerFill: _dangerFill,
    board: _board,
    scrim: Color(0x4D1E1432),
    nameDarken: 0.28,
    // --island-shadow: 0 1px 2px rgb(40 20 80 / .05), 0 12px 32px -14px rgb(40 20 80 / .16)
    islandShadow: [
      BoxShadow(color: Color(0x0D281450), offset: Offset(0, 1), blurRadius: 2),
      BoxShadow(color: Color(0x29281450), offset: Offset(0, 12), blurRadius: 32, spreadRadius: -14),
    ],
    // --pop-shadow: 0 0 0 1px rgb(40 20 80 / .04), 0 8px 18px -6px rgb(40 20 80 / .14), 0 28px 60px -18px rgb(40 20 80 / .28)
    popShadow: [
      BoxShadow(color: Color(0x0A281450), spreadRadius: 1),
      BoxShadow(color: Color(0x24281450), offset: Offset(0, 8), blurRadius: 18, spreadRadius: -6),
      BoxShadow(color: Color(0x47281450), offset: Offset(0, 28), blurRadius: 60, spreadRadius: -18),
    ],
    islandHighlight: Color(0xCCFFFFFF),
    titleBar: Color(0xFFE3E1EA),
    titleBarText: Color(0xFF4E5058),
    titleBarTextInactive: Color(0xFF5C5E66),
  );

  /// The colour of a presence state (online, idle, dnd, offline/invisible).
  Color presence(String? state) => switch (state) {
    'online' => ok,
    'idle' => idle,
    'dnd' => dnd,
    _ => offline,
  };

  @override
  CindrlyTokens copyWith() => this;

  @override
  CindrlyTokens lerp(covariant CindrlyTokens? other, double t) => t < 0.5 || other == null ? this : other;
}

/// Sizes, radii and motion (§4.4). One place; widgets never hard-code these.
abstract final class Sizes {
  static const railW = 72.0;
  static const sideW = 256.0;
  static const membersW = 272.0;
  static const threadW = 400.0;
  static const headH = 52.0;
  static const gap = 6.0;
  static const islandR = 16.0;
  static const rXs = 6.0, rSm = 8.0, rMd = 10.0, rLg = 14.0, rXl = 18.0;
  static const buttonH = 38.0, buttonSmH = 32.0, buttonBlockH = 42.0;
  static const inputH = 42.0;
  static const rowH = 38.0;
  static const titleBarH = 32.0;
  static const tabBarH = 60.0;
  static const railTile = 44.0;
  static const phoneRailTile = 48.0;

  /// Touch targets: 40 on touch tablets, 44 on phones (ux-layout.css).
  static const touchTarget = 40.0;
  static const phoneTouchTarget = 44.0;
}

abstract final class Motion {
  static const dur1 = Duration(milliseconds: 120);
  static const dur2 = Duration(milliseconds: 180);
  static const phoneStack = Duration(milliseconds: 260);
  static const ease = Cubic(.2, .8, .2, 1);
  static const easeOut = Cubic(.16, 1, .3, 1);
  static const phoneEase = Cubic(.25, .8, .25, 1);

  /// Durations scaled to zero when the platform or Appearance asks for reduced motion.
  static Duration of(BuildContext context, Duration d) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return reduce || ReduceMotion.of(context) ? Duration.zero : d;
  }
}

/// Appearance → Reduce motion, above MaterialApp (the system's own setting is MediaQuery.disableAnimations).
class ReduceMotion extends InheritedWidget {
  const ReduceMotion({super.key, required this.reduce, required super.child});
  final bool reduce;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ReduceMotion>()?.reduce ?? false;

  @override
  bool updateShouldNotify(ReduceMotion old) => old.reduce != reduce;
}

extension CindrlyTokensContext on BuildContext {
  CindrlyTokens get tokens => Theme.of(this).extension<CindrlyTokens>() ?? CindrlyTokens.darkTokens;
}

/// WCAG contrast ratio of two opaque colours (the token contrast test, §4.2).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
