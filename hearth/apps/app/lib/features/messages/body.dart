// A message body from cindrly-render's tree (M4 spec §6): text spans for the inline parts, blocks for headings, small
// print, list items, quotes and code blocks, styled as app.css 857-886. Nothing here parses markdown or decides what
// is a link: the tree says, and a tap on a link goes through safe_link (links.dart).
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../src/rust/api/render.dart' as r;
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';

/// How names in the tree become words (channel and role names come from the database; deleted ones stay generic).
class BodyResolvers {
  const BodyResolvers({this.channel, this.onLink, this.onChannel});
  final String? Function(String id)? channel;
  final void Function(String url)? onLink;
  final void Function(String id)? onChannel;
}

class MessageBody extends StatefulWidget {
  const MessageBody({
    super.key,
    required this.nodes,
    this.jumbo = false,
    this.resolvers = const BodyResolvers(),
    this.style,
  });
  final List<r.Node> nodes;
  final bool jumbo;
  final BodyResolvers resolvers;
  final TextStyle? style;

  @override
  State<MessageBody> createState() => _MessageBodyState();
}

class _MessageBodyState extends State<MessageBody> {
  /// Spoilers revealed (by their place in the tree), as the web's `.revealed`.
  final _revealed = <int>{};
  final _taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    final t = context.tokens;
    final base = widget.style ?? CindrlyText(t).message;
    final style = widget.jumbo ? base.copyWith(fontSize: 44, height: 1.2) : base;
    var spoiler = 0;
    return _Blocks(nodes: widget.nodes, spans: (nodes, s) => _spans(context, nodes, s, () => spoiler++), style: style);
  }

  TextSpan _spans(BuildContext context, List<r.Node> nodes, TextStyle s, int Function() nextSpoiler) {
    final t = context.tokens;
    final out = <InlineSpan>[];
    // Inside an unrevealed spoiler nothing shows through (app.css hides its mentions and times too).
    final veiled = s.color != null && s.color!.a == 0;
    for (final n in nodes) {
      if (veiled && n.kind != r.NodeKind.spoiler && n.children.isEmpty) {
        out.add(TextSpan(text: n.kind == r.NodeKind.lineBreak ? '\n' : (n.text.isEmpty ? ' ' : n.text)));
        continue;
      }
      switch (n.kind) {
        case r.NodeKind.text:
          out.add(TextSpan(text: n.text));
        case r.NodeKind.lineBreak:
          out.add(const TextSpan(text: '\n'));
        case r.NodeKind.strong:
          out.add(_spans(context, n.children, s.copyWith(fontWeight: FontWeight.w700), nextSpoiler));
        case r.NodeKind.emphasis:
          out.add(_spans(context, n.children, s.copyWith(fontStyle: FontStyle.italic), nextSpoiler));
        case r.NodeKind.underline:
          out.add(_spans(context, n.children, s.copyWith(decoration: _deco(s, TextDecoration.underline)), nextSpoiler));
        case r.NodeKind.strike:
          out.add(
            _spans(context, n.children, s.copyWith(decoration: _deco(s, TextDecoration.lineThrough)), nextSpoiler),
          );
        case r.NodeKind.spoiler:
          final i = nextSpoiler();
          final open = _revealed.contains(i);
          final tap = TapGestureRecognizer()..onTap = () => setState(() => _revealed.add(i));
          _taps.add(tap);
          final veiled = s.copyWith(
            color: const Color(0x00000000),
            background: Paint()..color = t.text.withValues(alpha: .85),
          );
          final inner = _spans(
            context,
            n.children,
            open ? s.copyWith(background: Paint()..color = t.active) : veiled,
            nextSpoiler,
          );
          // Closed, it is one veiled run: nothing inside can be tapped or read out until it is shown.
          out.add(
            open
                ? inner
                : TextSpan(
                    text: inner.toPlainText(includeSemanticsLabels: false),
                    style: veiled,
                    recognizer: tap,
                    semanticsLabel: 'Spoiler, tap to show',
                  ),
          );
        case r.NodeKind.inlineCode:
          out.add(
            TextSpan(
              text: n.text,
              style: CindrlyText(t).code
                  .copyWith(fontSize: (s.fontSize ?? 15) * .87, background: Paint()..color = t.field),
            ),
          );
        case r.NodeKind.link:
          final url = n.url ?? n.text;
          final tap = TapGestureRecognizer()..onTap = () => widget.resolvers.onLink?.call(url);
          _taps.add(tap);
          out.add(
            TextSpan(
              text: n.text,
              style: s.copyWith(color: t.accentInk, decoration: TextDecoration.underline, decorationColor: t.accentInk),
              recognizer: tap,
            ),
          );
        case r.NodeKind.mention:
          out.add(_pill(t, s, n.text, me: n.me));
        case r.NodeKind.roleMention:
          out.add(_pill(t, s, '@role'));
        case r.NodeKind.channelMention:
          final name = widget.resolvers.channel?.call(n.id ?? '');
          if (name == null) {
            out.add(
              TextSpan(
                text: '#unknown-channel',
                style: s.copyWith(color: t.muted, fontStyle: FontStyle.italic),
              ),
            );
          } else {
            final tap = TapGestureRecognizer()..onTap = () => widget.resolvers.onChannel?.call(n.id ?? '');
            _taps.add(tap);
            out.add(
              TextSpan(
                text: '#$name',
                recognizer: tap,
                style: s.copyWith(
                  color: t.accentInk,
                  fontWeight: FontWeight.w600,
                  background: Paint()..color = t.accent.withValues(alpha: .16),
                ),
              ),
            );
          }
        case r.NodeKind.customEmoji:
          // Server emoji pictures come later (render-only in M4): the name stands in.
          out.add(
            TextSpan(
              text: n.text,
              style: s.copyWith(color: t.text2),
            ),
          );
        case r.NodeKind.timestamp:
          out.add(
            TextSpan(
              text: formatStamp(n.seconds?.toInt() ?? 0, n.style),
              style: s.copyWith(background: Paint()..color = t.text.withValues(alpha: .08)),
            ),
          );
        case r.NodeKind.codeBlock ||
            r.NodeKind.heading ||
            r.NodeKind.subtext ||
            r.NodeKind.listItem ||
            r.NodeKind.quote:
          // Blocks are split out by _Blocks; one inside an inline run is drawn as its text.
          out.add(_spans(context, n.children, s, nextSpoiler));
      }
    }
    return TextSpan(children: out, style: s);
  }

  static TextDecoration _deco(TextStyle s, TextDecoration add) =>
      TextDecoration.combine([if (s.decoration != null) s.decoration!, add]);

  InlineSpan _pill(CindrlyTokens t, TextStyle s, String text, {bool me = false}) => TextSpan(
    text: text,
    style: s.copyWith(
      color: me ? t.text : t.accentInk,
      fontWeight: FontWeight.w600,
      background: Paint()..color = t.accent.withValues(alpha: me ? .28 : .16),
    ),
  );
}

/// The tree's top level as blocks: runs of inline nodes become one paragraph; headings, small print, list items,
/// quotes and code blocks are their own (the web's `display: block` spans).
class _Blocks extends StatelessWidget {
  const _Blocks({required this.nodes, required this.spans, required this.style});
  final List<r.Node> nodes;
  final TextSpan Function(List<r.Node> nodes, TextStyle style) spans;
  final TextStyle style;

  static bool _isBlock(r.Node n) => switch (n.kind) {
    r.NodeKind.codeBlock || r.NodeKind.heading || r.NodeKind.subtext || r.NodeKind.listItem || r.NodeKind.quote => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final children = <Widget>[];
    var run = <r.Node>[];
    void flush() {
      // A line break right after a block is that block's own end.
      while (run.isNotEmpty && run.last.kind == r.NodeKind.lineBreak) {
        run.removeLast();
      }
      if (run.isNotEmpty) children.add(Text.rich(spans(run, style)));
      run = [];
    }

    for (final n in nodes) {
      if (!_isBlock(n)) {
        if (run.isEmpty && n.kind == r.NodeKind.lineBreak && children.isNotEmpty) continue;
        run.add(n);
        continue;
      }
      flush();
      children.add(switch (n.kind) {
        r.NodeKind.codeBlock => Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: t.field,
            border: Border.all(color: t.line),
            borderRadius: BorderRadius.circular(Sizes.rMd),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(n.text, style: CindrlyText(t).code, softWrap: false),
          ),
        ),
        r.NodeKind.heading => Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: Text.rich(
            spans(
              n.children,
              style.copyWith(
                fontWeight: FontWeight.w800,
                height: 1.3,
                color: t.text,
                fontSize: (style.fontSize ?? 15) * (n.level <= 1 ? 1.5 : (n.level == 2 ? 1.3 : 1.12)),
              ),
            ),
          ),
        ),
        r.NodeKind.subtext => Text.rich(
          spans(n.children, style.copyWith(fontSize: (style.fontSize ?? 15) * .8, color: t.muted)),
        ),
        r.NodeKind.listItem => Padding(
          padding: EdgeInsets.only(left: 1.4 * 15 * n.level),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: n.ordered ? 30 : 21,
                child: Text(
                  n.ordered ? '${n.n}.' : '•',
                  textAlign: n.ordered ? TextAlign.right : TextAlign.center,
                  style: style.copyWith(color: t.text2),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(child: Text.rich(spans(n.children, style))),
            ],
          ),
        ),
        _ => Container(
          // quote
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: t.line2, width: 3)),
          ),
          child: _Blocks(
            nodes: n.children,
            spans: spans,
            style: style.copyWith(color: t.text2),
          ),
        ),
      });
    }
    flush();
    if (children.length == 1) return children.first;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children);
  }
}

/// Discord-style timestamp styles (markdown.js formatStamp; the web uses Intl, this uses fixed English forms).
String formatStamp(int seconds, String? style) {
  final d = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  String two(int n) => n.toString().padLeft(2, '0');
  final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final ampm = d.hour < 12 ? 'AM' : 'PM';
  final time = '$h12:${two(d.minute)} $ampm';
  final date = '${months[d.month - 1]} ${d.day}, ${d.year}';
  return switch (style) {
    't' => time,
    'T' => '$h12:${two(d.minute)}:${two(d.second)} $ampm',
    'd' => '${d.month}/${d.day}/${d.year}',
    'D' => date,
    'F' => '${days[d.weekday - 1]}, $date at $time',
    'R' => relativeTime(d, DateTime.now()),
    _ => '$date at $time',
  };
}

String relativeTime(DateTime d, DateTime now) {
  final s = d.difference(now).inSeconds;
  final a = s.abs();
  String unit(int n, String u) => '$n $u${n == 1 ? '' : 's'}';
  final words = a < 60
      ? unit(a, 'second')
      : a < 3600
      ? unit(a ~/ 60, 'minute')
      : a < 86400
      ? unit(a ~/ 3600, 'hour')
      : a < 86400 * 30
      ? unit(a ~/ 86400, 'day')
      : a < 86400 * 365
      ? unit(a ~/ (86400 * 30), 'month')
      : unit(a ~/ (86400 * 365), 'year');
  return s >= 0 ? 'in $words' : '$words ago';
}
