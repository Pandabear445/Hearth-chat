// One Toaster for the whole app (spec §5.6): info, success and error toasts, at the top on phones (under the header)
// and bottom-right on desktop, announced to screen readers (live region). Packages call Toaster.of(context).show(...).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../icons/icons.dart';
import '../layout/form_factor.dart';
import '../theme/text.dart';
import '../theme/tokens.dart';

enum ToastKind { info, success, error }

class Toast {
  Toast(this.text, this.kind);
  final String text;
  final ToastKind kind;
}

class ToasterController extends ChangeNotifier {
  final List<Toast> toasts = [];

  void show(String text, {ToastKind kind = ToastKind.info, Duration duration = const Duration(seconds: 4)}) {
    final t = Toast(text, kind);
    toasts.add(t);
    if (toasts.length > 3) toasts.removeAt(0);
    notifyListeners();
    Timer(duration, () => dismiss(t));
  }

  void error(String text) => show(text, kind: ToastKind.error, duration: const Duration(seconds: 6));

  void dismiss(Toast t) {
    if (toasts.remove(t)) notifyListeners();
  }
}

/// Puts the toasts over [child]; Toaster.of(context) reaches the controller.
///
/// The toasts sit in an Overlay of their own: the Toaster is above the app's Navigator (MaterialApp.builder), and a
/// toast's Dismiss tooltip needs an Overlay to show in.
class Toaster extends StatelessWidget {
  const Toaster({super.key, required this.controller, required this.child});
  final ToasterController controller;
  final Widget child;

  static ToasterController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ToasterScope>()!.controller;

  static ToasterController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ToasterScope>()?.controller;

  @override
  Widget build(BuildContext context) {
    final phone = FormFactor.of(context).isPhone;
    return _ToasterScope(
      controller: controller,
      child: Stack(
        children: [
          child,
          Positioned.fill(
            child: Overlay.wrap(
              clipBehavior: Clip.none,
              child: Stack(
                children: [
                  Positioned(
                    left: phone ? 12 : null,
                    right: 12,
                    top: phone ? MediaQuery.paddingOf(context).top + 60 : null,
                    bottom: phone ? null : 16,
                    child: ListenableBuilder(
                      listenable: controller,
                      builder: (c, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [for (final t in controller.toasts) _ToastView(t, () => controller.dismiss(t))],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToasterScope extends InheritedWidget {
  const _ToasterScope({required this.controller, required super.child});
  final ToasterController controller;
  @override
  bool updateShouldNotify(_ToasterScope old) => old.controller != controller;
}

class _ToastView extends StatelessWidget {
  const _ToastView(this.toast, this.onClose);
  final Toast toast;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final colour = switch (toast.kind) {
      ToastKind.error => t.danger,
      ToastKind.success => t.ok,
      ToastKind.info => t.accent,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        child: Material(
          color: t.elev,
          borderRadius: BorderRadius.circular(Sizes.rMd),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 380),
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Sizes.rMd),
              border: Border(left: BorderSide(color: colour, width: 3)),
              boxShadow: t.popShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text(toast.text, style: CindrlyText(t).body.copyWith(fontSize: 14))),
                IconButton(
                  onPressed: onClose,
                  tooltip: 'Dismiss',
                  iconSize: 16,
                  icon: Icon(CindrlyIcons.close, color: t.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
