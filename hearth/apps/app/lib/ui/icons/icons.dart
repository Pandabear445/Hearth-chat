// The app's icons. Decision (spec §4.4, recorded in README.md here): Material Icons, which Flutter already bundles
// (no new dependency, no font to build), mapped one place so a converted copy of the web's Lucide-style set can
// replace them later without touching screens. The flame mark is the web's own boot-mark path.
import 'package:material_ui/material_ui.dart';

import 'svg_path.dart';

abstract final class CindrlyIcons {
  static const settings = Icons.settings_outlined;
  static const add = Icons.add;
  static const close = Icons.close;
  static const back = Icons.arrow_back;
  static const more = Icons.more_horiz;
  static const people = Icons.people_alt_outlined;
  static const person = Icons.person_outline;
  static const home = Icons.home_outlined;
  static const homeFilled = Icons.home;
  static const messages = Icons.chat_bubble_outline;
  static const messagesFilled = Icons.chat_bubble;
  static const inbox = Icons.notifications_none;
  static const inboxFilled = Icons.notifications;
  static const you = Icons.account_circle_outlined;
  static const youFilled = Icons.account_circle;
  static const hash = Icons.tag;
  static const lock = Icons.lock_outline;
  static const lockOpen = Icons.lock_open;
  static const shield = Icons.shield_outlined;
  static const warning = Icons.warning_amber_rounded;
  static const error = Icons.error_outline;
  static const check = Icons.check;
  static const eye = Icons.visibility_outlined;
  static const eyeOff = Icons.visibility_off_outlined;
  static const server = Icons.dns_outlined;
  static const logout = Icons.logout;
  static const swap = Icons.swap_horiz;
  static const palette = Icons.palette_outlined;
  static const info = Icons.info_outline;
  static const desktop = Icons.desktop_windows_outlined;
  static const accounts = Icons.manage_accounts_outlined;
  static const key = Icons.key_outlined;
  static const wifiOff = Icons.wifi_off;
  static const chevronRight = Icons.chevron_right;
  static const minimize = Icons.remove;
  static const maximize = Icons.crop_square;
  static const restore = Icons.filter_none;
  static const search = Icons.search;
  static const refresh = Icons.refresh;
}

/// The Cindrly flame (index.html .boot-mark, viewBox 24×24).
const flameMarkPath =
    'M12.8 1.6a1 1 0 0 0-1.6.6c-.5 2.9-2 4.6-3.6 6.3C6 10.2 4.5 12 4.5 15a7.5 7.5 0 0 0 15 0c0-2.4-1-4.4-2.2-6a1 1 0 '
    '0 0-1.7.4c-.2 1-.6 1.8-1.2 2.3.2-3.7-.9-7.3-1.6-10.1M12 21a3.5 3.5 0 0 1-3.5-3.5c0-1.8 1.4-3 2.5-4.4.3 1.2 1 2 2 '
    '2.2.2 0 .4 0 .5-.2 1.3 1 2 1.9 2 2.9A3.5 3.5 0 0 1 12 21';

class FlameMark extends StatelessWidget {
  const FlameMark({super.key, this.size = 24, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _FlamePainter(color ?? IconTheme.of(context).color ?? const Color(0xFFF2A541))),
  );
}

class _FlamePainter extends CustomPainter {
  _FlamePainter(this.color);
  final Color color;
  static final _path = parseSvgPath(flameMarkPath);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(_path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_FlamePainter old) => old.color != color;
}
