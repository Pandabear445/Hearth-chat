// The composer (M4 spec M5, M6, M10): a multi-line field with attach, emoji and send; the reply and edit bars above
// it; "is typing…" over it; @name suggestions from the server's members. Desktop: Enter sends, Shift+Enter is a new
// line, Up edits the last own message, Escape cancels a reply or edit. Phones: Return is a new line. The draft is kept
// per conversation in the database. TRUST's composer gates can stop sending with a reason; the field still keeps text.
import 'dart:async';

import 'package:drift/drift.dart' show innerJoin;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../core/messages/files.dart';
import '../../core/messages/typing.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/toaster.dart';
import '../attachments/attachments.dart';
import '../messages/controller.dart';
import '../messages/message_row.dart' show pickEmoji;

class Composer extends StatefulWidget {
  const Composer({super.key, required this.controller, required this.placeholder});
  final ConversationController controller;
  final String placeholder;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _text = TextEditingController();
  List<PickedFile> _files = [];
  bool _busy = false;
  Timer? _saveDraft;
  StreamSubscription<String?>? _gateSub;
  String? _gate;
  List<String> _suggest = const [];
  List<(String, String)> _members = const [];
  String? _editingId;

  ConversationController get c => widget.controller;
  Session get s => c.s;

  @override
  void initState() {
    super.initState();
    c.addListener(_controllerChanged);
    _gateSub = s.registries.composerGates.reasonFor(c.ref).listen((r) => setState(() => _gate = r));
    unawaited(_loadDraft());
    unawaited(_loadMembers());
    _text.addListener(_changed);
  }

  Future<void> _loadDraft() async {
    final d = await c.svc.queries.getDraft(c.ref.id);
    if (!mounted || d == null) return;
    _text.text = d.draft;
    if (d.replyTo != null) {
      final m = await c.svc.queries.get(d.replyTo!);
      if (m != null && mounted) c.reply(m);
    }
  }

  Future<void> _loadMembers() async {
    final serverId = switch (c.ref) {
      ChannelRef(:final serverId) || GroupRef(:final serverId) => serverId,
      DmRef() => null,
    };
    if (serverId == null) return;
    final q = s.db.select(s.db.users).join([innerJoin(s.db.members, s.db.members.userId.equalsExp(s.db.users.id))])
      ..where(s.db.members.serverId.equals(serverId));
    final rows = await q.get();
    if (!mounted) return;
    _members = [
      for (final r in rows)
        if (r.readTable(s.db.users).id != s.userId) (r.readTable(s.db.users).id, r.readTable(s.db.users).username),
    ];
  }

  void _controllerChanged() {
    final e = c.editing;
    if (e != null && e.id != _editingId) {
      _editingId = e.id;
      _text.text = e.text;
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
    } else if (e == null && _editingId != null) {
      _editingId = null;
      _text.clear();
    }
    setState(() {});
    _queueDraft();
  }

  void _changed() {
    if (c.editing == null) {
      c.svc.typing.changed(c.ref, _text.text);
      _queueDraft();
    }
    // @name suggestions for the word being typed.
    final sel = _text.selection.baseOffset;
    final before = sel < 0 ? _text.text : _text.text.substring(0, sel.clamp(0, _text.text.length));
    final m = RegExp(r'(?:^|\s)@([\w.]{0,24})$').firstMatch(before);
    final want = m == null
        ? const <String>[]
        : [
            for (final (_, name) in _members)
              if (name.toLowerCase().startsWith(m.group(1)!.toLowerCase())) name,
          ].take(6).toList();
    if (want.join() != _suggest.join()) setState(() => _suggest = want);
    setState(() {});
  }

  void _queueDraft() {
    if (c.editing != null) return;
    _saveDraft?.cancel();
    _saveDraft = Timer(
      const Duration(milliseconds: 400),
      () => c.svc.closed
          ? null
          : unawaited(c.svc.queries.saveDraft(c.ref.id, _text.text, replyTo: c.replyTo?.id).catchError((Object _) {})),
    );
  }

  void _complete(String name) {
    final sel = _text.selection.baseOffset.clamp(0, _text.text.length);
    final before = _text.text.substring(0, sel);
    final at = before.lastIndexOf('@');
    final next = '${before.substring(0, at)}@$name ${_text.text.substring(sel)}';
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at + name.length + 2),
    );
    setState(() => _suggest = const []);
  }

  Future<void> _send() async {
    if (_busy) return;
    final words = _text.text;
    final editing = c.editing;
    if (editing != null) {
      if (words.trim() == editing.text.trim()) {
        c.cancel();
        return;
      }
      setState(() => _busy = true);
      final ok = await c.run(context, () => c.svc.outbox.edit(c.ref, editing.id, words));
      if (mounted) setState(() => _busy = false);
      if (ok) c.cancel();
      return;
    }
    if (_gate != null) return;
    if (words.trim().isEmpty && _files.isEmpty) return;
    setState(() => _busy = true);
    final files = _files;
    final replyTo = c.replyTo?.id;
    try {
      await c.svc.outbox.send(c.ref, words, replyTo: replyTo, files: files);
      // Staging files can take a while; anything typed or attached meanwhile stays in the composer.
      final now = _text.text;
      final rest = composerRest(words, now);
      if (rest != now) {
        _text.value = TextEditingValue(
          text: rest,
          selection: TextSelection.collapsed(offset: rest.length),
        );
      }
      _files = [
        for (final f in _files)
          if (!files.contains(f)) f,
      ];
      if (c.replyTo?.id == replyTo) c.cancel();
      _saveDraft?.cancel();
      await c.svc.queries.saveDraft(c.ref.id, rest, replyTo: c.replyTo?.id);
    } catch (e) {
      if (mounted) Toaster.maybeOf(context)?.error(describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attach() async {
    try {
      final picked = await pickFiles();
      if (picked.isEmpty || !mounted) return;
      if (_files.length + picked.length > 10) {
        Toaster.maybeOf(context)?.error('You can send up to 10 files at once.');
        return;
      }
      setState(() => _files = [..._files, ...picked]);
    } catch (e) {
      if (mounted) Toaster.maybeOf(context)?.error(describe(e));
    }
  }

  Future<void> _emoji() async {
    final e = await pickEmoji(context);
    if (e == null) return;
    final sel = _text.selection.isValid ? _text.selection : TextSelection.collapsed(offset: _text.text.length);
    _text.value = _text.value.replaced(sel, e);
    c.focus.requestFocus();
  }

  KeyEventResult _key(FocusNode node, KeyEvent e, bool desktop) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (_suggest.isNotEmpty && (k == LogicalKeyboardKey.tab || (k == LogicalKeyboardKey.enter && desktop))) {
      _complete(_suggest.first);
      return KeyEventResult.handled;
    }
    if (desktop && k == LogicalKeyboardKey.enter && !shift) {
      unawaited(_send());
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape && (c.replyTo != null || c.editing != null)) {
      c.cancel();
      return KeyEventResult.handled;
    }
    if (desktop && k == LogicalKeyboardKey.arrowUp && _text.text.isEmpty && c.editing == null) {
      unawaited(
        c.svc.queries.lastOwn(c.ref.id, s.userId).then((m) {
          if (m != null) c.edit(m);
        }),
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    c.removeListener(_controllerChanged);
    _saveDraft?.cancel();
    // Signing out closes the database before the pane unmounts: a draft that can't be kept any more is dropped.
    if (c.editing == null && !c.svc.closed) {
      unawaited(c.svc.queries.saveDraft(c.ref.id, _text.text, replyTo: c.replyTo?.id).catchError((Object _) {}));
    }
    unawaited(_gateSub?.cancel());
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    final ff = FormFactor.of(context);
    final desktop = !ff.isPhone;
    final height = MediaQuery.sizeOf(context).height;
    final editing = c.editing;
    final blocked = _gate != null && editing == null;
    final canSend = !_busy && !blocked && (_text.text.trim().isNotEmpty || _files.isNotEmpty);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TypingLine(controller: c),
          if (_suggest.isNotEmpty)
            Padding(
              key: const Key('mention-suggest'),
              padding: const EdgeInsets.only(bottom: 4),
              // Its own Material, so the rows' hover and splash show on the popup's colour.
              child: Material(
                color: t.elev,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: t.line),
                  borderRadius: BorderRadius.circular(Sizes.rMd),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final n in _suggest)
                      ListTile(
                        dense: true,
                        title: Text('@$n', style: text.label.copyWith(color: t.text)),
                        onTap: () => _complete(n),
                      ),
                  ],
                ),
              ),
            ),
          if (c.replyTo != null || editing != null)
            _Bar(key: Key(editing != null ? 'edit-bar' : 'reply-bar'), controller: c),
          Container(
            decoration: BoxDecoration(
              color: t.field,
              border: Border.all(color: t.line),
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(c.replyTo != null || editing != null ? 0 : Sizes.rLg),
                bottom: const Radius.circular(Sizes.rLg),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_files.isNotEmpty) PickedChips(files: _files, onChanged: (f) => setState(() => _files = f)),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (editing == null)
                      IconBtn(
                        key: const Key('composer-attach'),
                        icon: Icons.add_circle_outline,
                        label: 'Attach files',
                        onPressed: blocked ? null : _attach,
                      ),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: desktop ? 260 : height * .3),
                        child: Focus(
                          onKeyEvent: (n, e) => _key(n, e, desktop),
                          child: TextField(
                            key: const Key('composer-field'),
                            controller: _text,
                            focusNode: c.focus,
                            minLines: 1,
                            maxLines: null,
                            keyboardType: TextInputType.multiline,
                            textInputAction: desktop ? TextInputAction.send : TextInputAction.newline,
                            style: text.message,
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              filled: false,
                              hintText: blocked ? _gate : (editing != null ? 'Edit message' : widget.placeholder),
                              hintStyle: text.message.copyWith(color: t.muted),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconBtn(icon: Icons.emoji_emotions_outlined, label: 'Emoji', onPressed: _emoji),
                    IconBtn(
                      key: const Key('composer-send'),
                      icon: editing != null ? CindrlyIcons.check : Icons.send,
                      label: editing != null ? 'Save' : 'Send',
                      color: canSend ? t.accentInk : null,
                      onPressed: canSend ? _send : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (blocked)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(_gate!, key: const Key('composer-gate'), style: text.meta),
            ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.controller});
  final ConversationController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.s;
    final t = context.tokens;
    final text = CindrlyText(t);
    final e = controller.editing;
    final r = controller.replyTo;
    return Container(
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: t.s1,
        border: Border(
          top: BorderSide(color: t.line),
          left: BorderSide(color: t.line),
          right: BorderSide(color: t.line),
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(Sizes.rLg)),
      ),
      child: Row(
        children: [
          Expanded(
            child: e != null
                ? Text('Editing message', style: text.label)
                : StreamBuilder<UserInfo?>(
                    stream: s.users.watch(r!.authorId, serverId: r.serverId),
                    builder: (context, snap) => Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Replying to '),
                          TextSpan(
                            text: snap.data?.shownName ?? 'Unknown user',
                            style: text.label.copyWith(color: t.text),
                          ),
                          if (r.text.isNotEmpty)
                            TextSpan(text: '  ${controller.svc.render.readable(r.text)}', style: text.meta),
                        ],
                      ),
                      style: text.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
          ),
          IconBtn(
            icon: CindrlyIcons.close,
            label: e != null ? 'Cancel edit' : 'Cancel reply',
            size: 16,
            onPressed: controller.cancel,
          ),
        ],
      ),
    );
  }
}

class _TypingLine extends StatelessWidget {
  const _TypingLine({required this.controller});
  final ConversationController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.s;
    final t = context.tokens;
    final serverId = switch (controller.ref) {
      ChannelRef(:final serverId) || GroupRef(:final serverId) => serverId,
      DmRef() => null,
    };
    return SizedBox(
      height: 20,
      child: ValueListenableBuilder<List<String>>(
        valueListenable: controller.svc.typing.who(controller.ref.id),
        builder: (context, ids, _) => ids.isEmpty
            ? const SizedBox.shrink()
            : FutureBuilder<List<String>>(
                future: Future.wait([
                  for (final id in ids) s.users.get(id, serverId: serverId).then((u) => u?.shownName ?? 'Someone'),
                ]),
                builder: (context, snap) => Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      typingLine(snap.data ?? const []),
                      key: const Key('typing-line'),
                      style: CindrlyText(t).meta.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// What stays in the composer once [sent] has gone, when the field now holds [now]: nothing if it is unchanged, what
/// was typed after it if the user kept going, and everything if they rewrote it while the send was being prepared.
@visibleForTesting
String composerRest(String sent, String now) {
  if (now == sent) return '';
  if (now.startsWith(sent)) return now.substring(sent.length).trimLeft();
  return now;
}
