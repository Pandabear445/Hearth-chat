// The Rust render calls the message list makes, memoised (M4 spec §5.4: once per row version, never per build).
// Everything that decides what text becomes (markdown, mentions, links, jumbo emoji, the link filter) is in
// cindrly-render; this file only caches its answers.
import '../../src/rust/api/render.dart' as r;

class RenderCache {
  RenderCache({this.capacity = 2000});
  final int capacity;
  final _nodes = <String, List<r.Node>>{};
  final _jumbo = <String, bool>{};

  /// The message's body as cindrly-render's tree (markdown.js render).
  List<r.Node> nodes(String text, {required String me, bool inline = false, bool everyone = false}) {
    final k = '${inline ? 1 : 0}${everyone ? 1 : 0}$me\u0000$text';
    final have = _nodes.remove(k);
    if (have != null) return _nodes[k] = have;
    final out = r.renderMarkdown(
      text: text,
      opts: r.RenderOpts(mentionName: me, inline: inline, everyone: everyone),
    );
    _nodes[k] = out;
    if (_nodes.length > capacity) _nodes.remove(_nodes.keys.first);
    return out;
  }

  /// Drops what was rendered for these texts (disappearing messages that went).
  void forget(Iterable<String> texts) {
    final set = texts.where((t) => t.isNotEmpty).toSet();
    if (set.isEmpty) return;
    _nodes.removeWhere((k, _) => set.contains(k.substring(k.indexOf('\u0000') + 1)));
    _jumbo.removeWhere((k, _) => set.contains(k));
  }

  /// Tests: how many rendered bodies are kept.
  int get size => _nodes.length;

  bool jumbo(String text) {
    final have = _jumbo[text];
    if (have != null) return have;
    final j = r.isJumbo(text: text);
    _jumbo[text] = j;
    if (_jumbo.length > capacity) _jumbo.remove(_jumbo.keys.first);
    return j;
  }

  /// One line of plain text (reply previews), as readableText(). [channel] names a channel id (null: unknown).
  String readable(String text, {String? Function(String id)? channel}) => r.readableTokens(text: text).map((t) {
    return switch (t.kind) {
      r.TokenKind.text || r.TokenKind.emoji => t.text,
      r.TokenKind.channel => '#${channel?.call(t.id ?? '') ?? 'unknown-channel'}',
      r.TokenKind.role => '@role',
      r.TokenKind.timestamp => _stamp(int.tryParse(t.id ?? '') ?? 0),
    };
  }).join();

  static String _stamp(int seconds) {
    final d = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}
