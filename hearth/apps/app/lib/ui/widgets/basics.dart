// Shared widgets every package uses (M4 spec §8.2, SHELL's lib/ui): islands, avatars, presence dots, badges, icon
// buttons, fields, empty and error states, skeleton rows. They read the theme's tokens and never hard-code colours.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/icons.dart';
import '../layout/form_factor.dart';
import '../theme/text.dart';
import '../theme/tokens.dart';

/// One of the desktop's rounded columns (app.css #app grid): background, 1 px line border, island shadow and the top
/// highlight. On phones islands are flat (gap and radius 0).
class Island extends StatelessWidget {
  const Island({super.key, required this.child, this.color, this.radius = Sizes.islandR});
  final Widget child;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final r = BorderRadius.circular(radius);
    // A Material (not a coloured box), so list rows and ink inside paint on the island itself.
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: radius == 0 ? null : t.islandShadow),
      child: Material(
        color: color ?? t.s2,
        shape: RoundedRectangleBorder(
          borderRadius: r,
          side: BorderSide(color: t.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.islandHighlight)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A person's avatar: their image bytes when the caller has them, else initials on a colour picked from their id (no
/// network images in M4 widgets; LISTS loads avatar bytes through the session).
class CindrlyAvatar extends StatelessWidget {
  const CindrlyAvatar({super.key, required this.name, this.id = '', this.size = 32, this.image, this.presence});
  final String name;
  final String id;
  final double size;
  final ImageProvider? image;

  /// online / idle / dnd / offline, or null for no dot.
  final String? presence;

  static const _palette = [
    Color(0xFFE5865B),
    Color(0xFF5B8DE5),
    Color(0xFF4FB286),
    Color(0xFFB07CFF),
    Color(0xFFE0B04A),
    Color(0xFFE05B87),
    Color(0xFF4AB3C9),
  ];

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'[\s_.]+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first.toUpperCase();
    return parts.length == 1 ? first : first + parts[1].characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final key = id.isEmpty ? name : id;
    final colour = _palette[key.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff) % _palette.length];
    final circle = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colour,
        image: image == null ? null : DecorationImage(image: image!, fit: BoxFit.cover),
      ),
      child: image != null
          ? null
          : Text(
              initials(name),
              style: cindrlyStyle(size: size * 0.4, weight: 700, color: const Color(0xFFFFFFFF)),
              textScaler: TextScaler.noScaling,
            ),
    );
    final avatar = Semantics(label: name, image: true, excludeSemantics: true, child: circle);
    if (presence == null) return avatar;
    final dot = (size * 0.32).clamp(8.0, 16.0);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            right: -1,
            bottom: -1,
            child: PresenceDot(state: presence, size: dot),
          ),
        ],
      ),
    );
  }
}

class PresenceDot extends StatelessWidget {
  const PresenceDot({super.key, required this.state, this.size = 10});
  final String? state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: t.presence(state),
        border: Border.all(color: t.s1, width: size > 10 ? 3 : 2),
      ),
    );
  }
}

/// A count badge (unread mentions): red pill, white text, grows with the count and the text scale.
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(color: t.dangerFill, borderRadius: BorderRadius.circular(9)),
      alignment: Alignment.center,
      child: Text(count > 99 ? '99+' : '$count', style: CindrlyText(t).badge),
    );
  }
}

/// An icon button with a tooltip and a semantics label (the web's aria-label), at least the touch target size on
/// touch platforms.
class IconBtn extends StatelessWidget {
  const IconBtn({super.key, required this.icon, required this.label, this.onPressed, this.size = 20, this.color});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final phone = FormFactor.of(context).isPhone;
    final target = isTouchPlatform ? (phone ? Sizes.phoneTouchTarget : Sizes.touchTarget) : 32.0;
    return Tooltip(
      message: label,
      // excludeSemantics drops the InkWell's own tap action, so the node carries it (TalkBack, UIA Invoke).
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: label,
        onTap: onPressed,
        excludeSemantics: true,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(Sizes.rSm),
          hoverColor: t.hover,
          child: SizedBox.square(
            dimension: target,
            child: Icon(icon, size: size, color: color ?? t.text2),
          ),
        ),
      ),
    );
  }
}

/// A labelled text field in the web's `.field` layout: label above, input, then an error or hint line.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.helper,
    this.error,
    this.obscure = false,
    this.suffix,
    this.autofillHints,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.maxLength,
    this.inputFormatters,
    this.fieldKey,
    this.mono = false,
  });
  final String label;
  final TextEditingController controller;
  final String? hint, helper, error;
  final bool obscure;
  final Widget? suffix;
  final Iterable<String>? autofillHints;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final bool autofocus, enabled;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final Key? fieldKey;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(label, style: text.label),
        ),
        TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          enabled: enabled,
          obscureText: obscure,
          autocorrect: false,
          enableSuggestions: !obscure,
          autofillHints: autofillHints,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onSubmitted: onSubmitted,
          maxLength: maxLength,
          inputFormatters: inputFormatters,
          style: mono ? cindrlyStyle(family: Fonts.mono, size: 15, color: t.text) : text.body,
          decoration: InputDecoration(
            hintText: hint,
            suffixIcon: suffix,
            counterText: '',
            semanticCounterText: '',
            errorText: error,
            helperText: error == null ? helper : null,
            helperMaxLines: 3,
            errorMaxLines: 3,
          ),
        ),
      ],
    );
  }
}

/// A password field with show/hide. The controller is the caller's, cleared when its screen closes (spec §1.4).
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.error,
    this.helper,
    this.onSubmitted,
    this.textInputAction,
    this.newPassword = false,
    this.autofocus = false,
    this.fieldKey,
  });
  final TextEditingController controller;
  final String label;
  final String? error, helper;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final bool newPassword, autofocus;
  final Key? fieldKey;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => LabeledField(
    fieldKey: widget.fieldKey,
    label: widget.label,
    controller: widget.controller,
    obscure: !_shown,
    error: widget.error,
    helper: widget.helper,
    autofocus: widget.autofocus,
    onSubmitted: widget.onSubmitted,
    textInputAction: widget.textInputAction,
    autofillHints: [widget.newPassword ? AutofillHints.newPassword : AutofillHints.password],
    suffix: IconBtn(
      icon: _shown ? CindrlyIcons.eyeOff : CindrlyIcons.eye,
      label: _shown ? 'Hide password' : 'Show password',
      onPressed: () => setState(() => _shown = !_shown),
    ),
  );
}

/// A filled accent button with a busy state (spinner in place of the label, still the same size).
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, this.onPressed, this.busy = false, this.block = true});
  final String label;
  final VoidCallback? onPressed;
  final bool busy, block;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final child = busy
        ? SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.onAccent))
        : Text(label);
    final b = FilledButton(
      onPressed: busy ? null : onPressed,
      style: block ? const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size.fromHeight(Sizes.buttonBlockH))) : null,
      child: Semantics(label: busy ? '$label, working' : null, child: child),
    );
    return b;
  }
}

/// The web's empty texts, centred with an optional icon and action.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.text, this.title, this.icon, this.action});
  final String text;
  final String? title;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 40, color: t.muted),
              if (icon != null) const SizedBox(height: 12),
              if (title != null) Text(title!, style: s.title.copyWith(fontSize: 17), textAlign: TextAlign.center),
              if (title != null) const SizedBox(height: 6),
              Text(
                text,
                style: s.body.copyWith(color: t.text2),
                textAlign: TextAlign.center,
              ),
              if (action != null) const SizedBox(height: 16),
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}

/// An error in plain words with "Try again".
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: CindrlyIcons.error,
    text: message,
    action: onRetry == null ? null : OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
  );
}

/// Skeleton rows for lists and messages, shown only after 300 ms of loading (spec §5.6).
class SkeletonRows extends StatefulWidget {
  const SkeletonRows({super.key, this.count = 6, this.avatar = true, this.delay = const Duration(milliseconds: 300)});
  final int count;
  final bool avatar;
  final Duration delay;

  @override
  State<SkeletonRows> createState() => _SkeletonRowsState();
}

class _SkeletonRowsState extends State<SkeletonRows> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _shown = true;
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) setState(() => _shown = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.shrink();
    final t = context.tokens;
    Widget bar(double w) => Container(
      width: w,
      height: 10,
      decoration: BoxDecoration(color: t.s3, borderRadius: BorderRadius.circular(5)),
    );
    return Semantics(
      label: 'Loading',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < widget.count; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  if (widget.avatar)
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(color: t.s3, shape: BoxShape.circle),
                    ),
                  if (widget.avatar) const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [bar(80.0 + (i * 37) % 60), const SizedBox(height: 6), bar(140.0 + (i * 53) % 90)],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A small card with a title and body, in the elevated colour (welcome cards, notices).
class NoticeCard extends StatelessWidget {
  const NoticeCard({super.key, required this.child, this.tone});
  final Widget child;

  /// Border colour for a warning (danger) or info (accent) notice.
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.elev,
        borderRadius: BorderRadius.circular(Sizes.rLg),
        border: Border.all(color: tone ?? t.line),
      ),
      child: child,
    );
  }
}

/// SHA-256 hex as the certificate screens show it: 16 groups of 4 hex digits (A2/A3).
List<String> fingerprintGroups(String hex) => [
  for (var i = 0; i + 4 <= hex.length; i += 4) hex.substring(i, i + 4).toUpperCase(),
];
