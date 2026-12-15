// Small parts the trust and moderation screens share: the overlay page frame (S1, S6), the web's key bar, and the
// toast helper.
import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../app/errors.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';

/// An overlay page from the RouteRegistry: a title row with Close, the body scrolling, the actions at the bottom.
class OverlayPage extends StatelessWidget {
  const OverlayPage({super.key, required this.title, required this.body, this.onClose, this.actions});
  final String title;

  /// Null: no Close (a gate).
  final VoidCallback? onClose;
  final Widget body;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(header: true, child: Text(title, style: CindrlyText(t).dialogTitle)),
              ),
              if (onClose != null) IconBtn(icon: CindrlyIcons.close, label: 'Close', onPressed: onClose),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 12), child: body),
        ),
        if (actions != null && actions!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: actions!),
          ),
      ],
    );
  }
}

/// The web's `key-bar` (`bad`: a warning).
class KeyBar extends StatelessWidget {
  const KeyBar({super.key, required this.text, this.bad = false, this.action});
  final String text;
  final bool bad;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: NoticeCard(
        tone: bad ? t.danger : t.line,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(CindrlyIcons.shield, size: 18, color: bad ? t.danger : t.text2),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text, style: CindrlyText(t).small.copyWith(color: t.text)),
                  if (action != null) Padding(padding: const EdgeInsets.only(top: 6), child: action),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The 12 groups of 5 digits, 3 columns on phones and 4 wider, in the mono font (S1, S10).
class SafetyDigits extends StatelessWidget {
  const SafetyDigits({super.key, required this.groups});
  final List<String> groups;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final phone = FormFactor.of(context).isPhone;
    final cols = phone ? 3 : 4;
    final style = CindrlyText(t, phone: phone).safety;
    final rows = <Widget>[];
    for (var i = 0; i < groups.length; i += cols) {
      rows.add(
        Row(
          children: [
            for (var j = i; j < i + cols; j++)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(j < groups.length ? groups[j] : '', style: style),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return Semantics(
      label: 'Safety number: ${groups.join(' ')}',
      excludeSemantics: true,
      child: Container(
        key: const Key('safety-digits'),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: t.s1,
          borderRadius: BorderRadius.circular(Sizes.rLg),
          border: Border.all(color: t.line),
        ),
        child: Column(children: rows),
      ),
    );
  }
}

/// A secondary (ghost) button as the dialogs use.
class GhostButton extends StatelessWidget {
  const GhostButton({super.key, required this.label, this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: ButtonStyle(foregroundColor: WidgetStatePropertyAll(context.tokens.text2)),
    child: Text(label),
  );
}

/// A red confirm button.
class DangerButton extends StatelessWidget {
  const DangerButton({super.key, required this.label, this.onPressed, this.busy = false});
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(t.dangerFill),
        foregroundColor: const WidgetStatePropertyAll(Color(0xFFFFFFFF)),
      ),
      child: busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFFFFFFF)),
            )
          : Text(label),
    );
  }
}

void toast(BuildContext context, String text, {bool error = false}) {
  final t = AppScope.of(context).toaster;
  error ? t.error(text) : t.show(text);
}

void toastError(BuildContext context, Object e) => toast(context, describe(e), error: true);
