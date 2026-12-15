// ThemeData for both palettes (M4 spec §4.1): Material 3 with a ColorScheme built from the tokens (never fromSeed,
// which shifts the hues), component themes set so the defaults already look like the web client, and the tokens as a
// ThemeExtension. Platform adaptation: Cupertino transitions on iOS/macOS, Material elsewhere; the look stays Cindrly's.
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'text.dart';
import 'tokens.dart';

ThemeData buildTheme(Brightness brightness, {bool phone = false}) {
  final t = brightness == Brightness.dark ? CindrlyTokens.darkTokens : CindrlyTokens.lightTokens;
  final text = CindrlyText(t, phone: phone);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.isDark ? t.accent : t.accentInk,
    onPrimary: t.isDark ? t.onAccent : Colors.white,
    primaryContainer: t.accent,
    onPrimaryContainer: t.onAccent,
    secondary: t.accent,
    onSecondary: t.onAccent,
    tertiary: t.ok,
    onTertiary: t.okInk,
    error: t.danger,
    onError: Colors.white,
    errorContainer: t.dangerFill,
    onErrorContainer: Colors.white,
    surface: t.s2,
    onSurface: t.text,
    onSurfaceVariant: t.text2,
    surfaceContainerLowest: t.bg,
    surfaceContainerLow: t.s1,
    surfaceContainer: t.s2,
    surfaceContainerHigh: t.s3,
    surfaceContainerHighest: t.elev,
    outline: t.line2,
    outlineVariant: t.line,
    shadow: Colors.black,
    scrim: t.scrim,
    inverseSurface: t.text,
    onInverseSurface: t.s2,
    inversePrimary: t.accent,
    surfaceTint: Colors.transparent,
  );
  final radius = BorderRadius.circular(Sizes.rMd);
  final textTheme = TextTheme(
    displayLarge: text.display,
    displayMedium: text.display,
    displaySmall: text.display,
    headlineLarge: text.display,
    headlineMedium: text.dialogTitle,
    headlineSmall: text.dialogTitle,
    titleLarge: text.dialogTitle,
    titleMedium: text.title,
    titleSmall: text.rowLabelSmall,
    bodyLarge: text.body,
    bodyMedium: text.body.copyWith(fontSize: 14),
    bodySmall: text.meta,
    labelLarge: text.button,
    labelMedium: text.label,
    labelSmall: text.meta,
  );
  ButtonStyle button(Color bg, Color fg) => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(64, Sizes.buttonH)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius)),
    textStyle: WidgetStatePropertyAll(text.button),
    backgroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.disabled) ? bg.withValues(alpha: 0.45) : bg,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.disabled) ? fg.withValues(alpha: 0.7) : fg,
    ),
    elevation: const WidgetStatePropertyAll(0),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.bg,
    canvasColor: t.s2,
    fontFamily: Fonts.text,
    fontFamilyFallback: Fonts.textFallback,
    textTheme: textTheme,
    extensions: [t],
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    splashFactory: NoSplash.splashFactory,
    hoverColor: t.hover,
    highlightColor: t.active,
    focusColor: t.focus.withValues(alpha: 0.22),
    dividerColor: t.line,
    dividerTheme: DividerThemeData(color: t.line, thickness: 1, space: 1),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    filledButtonTheme: FilledButtonThemeData(style: button(t.accent, t.onAccent)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: button(t.s3, t.text)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button(Colors.transparent, t.text).copyWith(side: WidgetStatePropertyAll(BorderSide(color: t.line2))),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(t.accentInk),
        textStyle: WidgetStatePropertyAll(text.button),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius)),
        minimumSize: const WidgetStatePropertyAll(Size(40, Sizes.buttonSmH)),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: t.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      hintStyle: text.body.copyWith(color: t.muted),
      labelStyle: text.label,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      helperStyle: text.meta,
      errorStyle: text.meta.copyWith(color: t.danger),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: t.line2),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: t.line2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: t.accent.withValues(alpha: 0.85), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: t.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: t.danger, width: 1.5),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.accent,
      selectionColor: t.accent.withValues(alpha: 0.3),
      selectionHandleColor: t.accent,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? t.accent : null),
      checkColor: WidgetStatePropertyAll(t.onAccent),
      side: BorderSide(color: t.line2, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? t.onAccent : t.text2),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? t.accent : t.s3),
      trackOutlineColor: WidgetStatePropertyAll(t.line2),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? t.accent : t.text2),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.elev,
      surfaceTintColor: Colors.transparent,
      barrierColor: t.scrim,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Sizes.rXl),
        side: BorderSide(color: t.line),
      ),
      titleTextStyle: text.dialogTitle,
      contentTextStyle: text.body.copyWith(color: t.text2),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.elev,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: t.scrim,
      showDragHandle: true,
      dragHandleColor: t.line2,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Sizes.rXl))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.elev,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Sizes.rLg),
        side: BorderSide(color: t.line),
      ),
      textStyle: text.rowLabelSmall.copyWith(color: t.text),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: t.isDark ? const Color(0xFF0B0A10) : t.text,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: cindrlyStyle(size: 13, weight: 600, color: t.isDark ? t.text : t.s2),
      waitDuration: const Duration(milliseconds: 400),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(t.line2),
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.s1,
      surfaceTintColor: Colors.transparent,
      indicatorColor: t.active,
      height: Sizes.tabBarH,
      labelTextStyle: WidgetStatePropertyAll(cindrlyStyle(size: 11, weight: 600, color: t.text2)),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? t.text : t.muted, size: 24),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: t.elev,
      contentTextStyle: text.body,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Sizes.rMd)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.accent, linearTrackColor: t.s3),
    iconTheme: IconThemeData(color: t.text2, size: 20),
    listTileTheme: ListTileThemeData(
      iconColor: t.text2,
      textColor: t.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
  );
}

/// Status bar and navigation bar colours to match the theme (phones).
SystemUiOverlayStyle overlayStyle(Brightness b) =>
    b == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;
