// Dialogs and sheets that adapt to the form factor (spec §3.4): a centred dialog on desktop and tablets, a bottom
// sheet on phones (max height: the visible height minus 12 px, drag handle).
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../theme/text.dart';
import '../theme/tokens.dart';

/// Shows [builder]'s content as a dialog or, on phones, a bottom sheet. [title] is the dialog title (Bricolage 19).
Future<T?> showCindrlyModal<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  bool dismissible = true,
  double maxWidth = 440,
}) {
  if (FormFactor.of(context).isPhone) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      isDismissible: dismissible,
      enableDrag: dismissible,
      useSafeArea: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height - 12),
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(c).bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(header: true, child: Text(title, style: CindrlyText(c.tokens).dialogTitle)),
              const SizedBox(height: 12),
              builder(c),
            ],
          ),
        ),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    builder: (c) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(header: true, child: Text(title, style: CindrlyText(c.tokens).dialogTitle)),
                const SizedBox(height: 12),
                builder(c),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A yes/no question; true when confirmed. [danger] colours the confirm button red.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool danger = false,
}) async {
  final r = await showCindrlyModal<bool>(
    context,
    title: title,
    builder: (c) {
      final t = c.tokens;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: CindrlyText(t).body.copyWith(color: t.text2)),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                style: ButtonStyle(foregroundColor: WidgetStatePropertyAll(t.text2)),
                child: Text(cancelLabel),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                style: danger
                    ? ButtonStyle(
                        backgroundColor: WidgetStatePropertyAll(t.dangerFill),
                        foregroundColor: const WidgetStatePropertyAll(Color(0xFFFFFFFF)),
                      )
                    : null,
                child: Text(confirmLabel),
              ),
            ],
          ),
        ],
      );
    },
  );
  return r ?? false;
}
