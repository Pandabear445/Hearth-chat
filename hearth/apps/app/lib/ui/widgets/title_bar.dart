// The custom title bar on Windows and Linux (M4 spec §3.2), consistent with the Electron app's (desktop/main.js,
// titlebar.html): 32 px, a "Cindrly" button on the left that opens the app menu, the rest of the strip drags the
// window (double-click maximises), and minimise / maximise-restore / close at 46 px each on the right (close turns
// red on hover). The runner does the window work through `cindrly/window` (lib/app/platform/window.dart).
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/platform/window.dart';
import '../icons/icons.dart';
import '../theme/text.dart';
import '../theme/tokens.dart';

class TitleBar extends StatelessWidget {
  const TitleBar({super.key, required this.window, this.menu = const []});
  final WindowControls window;

  /// The app menu's entries (the same as the macOS menu bar's). A MenuAnchor, so the bar needs only an Overlay
  /// above it, not a Navigator (it sits above the app's Navigator).
  final List<TitleMenuItem> menu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ValueListenableBuilder<WindowState>(
      valueListenable: window.state,
      builder: (context, s, _) {
        final fg = s.focused ? t.titleBarText : t.titleBarTextInactive;
        return Semantics(
          container: true,
          label: 'Title bar',
          child: Container(
            height: Sizes.titleBarH,
            color: t.titleBar,
            child: Row(
              children: [
                const SizedBox(width: 6),
                _AppButton(fg: fg, menu: menu),
                Expanded(
                  child: GestureDetector(
                    key: const ValueKey('titlebar-drag'),
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => window.startDrag(),
                    onDoubleTap: window.toggleMaximize,
                  ),
                ),
                _CaptionButton(label: 'Minimize', icon: CindrlyIcons.minimize, fg: fg, onTap: window.minimize),
                _CaptionButton(
                  label: s.maximized ? 'Restore' : 'Maximize',
                  icon: s.maximized ? CindrlyIcons.restore : CindrlyIcons.maximize,
                  fg: fg,
                  onTap: window.toggleMaximize,
                ),
                _CaptionButton(label: 'Close', icon: CindrlyIcons.close, fg: fg, onTap: window.close, close: true),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One entry of the title bar's app menu.
class TitleMenuItem {
  const TitleMenuItem(this.label, this.onSelected, {this.shortcut});
  final String label;
  final VoidCallback onSelected;
  final MenuSerializableShortcut? shortcut;
}

class _AppButton extends StatelessWidget {
  const _AppButton({required this.fg, required this.menu});
  final Color fg;
  final List<TitleMenuItem> menu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return MenuAnchor(
      menuChildren: [
        for (final m in menu) MenuItemButton(shortcut: m.shortcut, onPressed: m.onSelected, child: Text(m.label)),
      ],
      builder: (context, c, _) => Semantics(
        container: true,
        button: true,
        label: 'Cindrly menu',
        onTap: menu.isEmpty ? null : () => c.isOpen ? c.close() : c.open(),
        excludeSemantics: true,
        child: InkWell(
          key: const ValueKey('titlebar-menu'),
          borderRadius: BorderRadius.circular(4),
          hoverColor: fg.withValues(alpha: .06),
          highlightColor: fg.withValues(alpha: .10),
          onTap: menu.isEmpty ? null : () => c.isOpen ? c.close() : c.open(),
          child: Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FlameMark(size: 16, color: t.accent),
                const SizedBox(width: 6),
                Text('Cindrly', style: cindrlyStyle(size: 12, weight: 600, color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.label,
    required this.icon,
    required this.fg,
    required this.onTap,
    this.close = false,
  });
  final String label;
  final IconData icon;
  final Color fg;
  final Future<void> Function() onTap;
  final bool close;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bg = !_hover
        ? Colors.transparent
        : widget.close
        ? const Color(0xFFC42B1C)
        : (t.isDark ? const Color(0x0FFFFFFF) : const Color(0x0F000000));
    final fg = _hover && widget.close ? Colors.white : widget.fg;
    return Semantics(
      container: true,
      button: true,
      label: widget.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 46,
            height: Sizes.titleBarH,
            color: bg,
            alignment: Alignment.center,
            child: Icon(widget.icon, size: defaultTargetPlatform == TargetPlatform.windows ? 14 : 15, color: fg),
          ),
        ),
      ),
    );
  }
}

/// macOS: the strip under the native traffic lights (transparent title bar over a full-size content view). It only
/// drags and zooms; the window's own buttons stay the system's.
class MacTitleStrip extends StatelessWidget {
  const MacTitleStrip({super.key, required this.window});
  final WindowControls window;
  static const height = 28.0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const ValueKey('mac-titlebar-drag'),
    behavior: HitTestBehavior.opaque,
    onPanStart: (_) => window.startDrag(),
    onDoubleTap: window.toggleMaximize,
    child: SizedBox(
      height: height,
      child: ColoredBox(color: context.tokens.bg),
    ),
  );
}
