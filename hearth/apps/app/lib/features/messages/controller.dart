// One open conversation's UI state (M4 spec M5, M6): what the composer replies to or edits, and the actions rows and
// the composer share. Data stays in the database; this holds only what the screen is doing.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../core/messages/models.dart';
import '../../core/messages/service.dart';
import '../../ui/widgets/dialogs.dart';
import '../../ui/widgets/toaster.dart';

class ConversationController extends ChangeNotifier {
  ConversationController(this.s, this.ref) : svc = s.service<MessagesService>();
  final Session s;
  final ConversationRef ref;
  final MessagesService svc;

  /// Channel names for #channel mentions (the conversation's server; others stay #unknown-channel).
  Map<String, String> channelNames = const {};

  MessageView? _replyTo;
  MessageView? _editing;
  MessageView? get replyTo => _replyTo;
  MessageView? get editing => _editing;

  /// The composer asks for focus (reply, edit).
  final focus = FocusNode(debugLabel: 'composer');

  void reply(MessageView m) {
    _editing = null;
    _replyTo = m;
    notifyListeners();
    focus.requestFocus();
  }

  void edit(MessageView m) {
    _replyTo = null;
    _editing = m;
    notifyListeners();
    focus.requestFocus();
  }

  void cancel() {
    if (_replyTo == null && _editing == null) return;
    _replyTo = null;
    _editing = null;
    notifyListeners();
  }

  /// Runs an action and turns its error into a toast (the shared error mapper's words).
  Future<bool> run(BuildContext context, Future<void> Function() f) async {
    try {
      await f();
      return true;
    } catch (e) {
      if (context.mounted) Toaster.maybeOf(context)?.error(describe(e));
      return false;
    }
  }

  Future<void> delete(BuildContext context, MessageView m) async {
    final ok = await confirm(
      context,
      title: 'Delete message',
      message: 'Are you sure you want to delete this message? This can’t be undone.',
      confirmLabel: 'Delete',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    await run(context, () => svc.outbox.delete(ref, m.id));
  }

  Future<void> react(BuildContext context, MessageView m, String emoji) =>
      run(context, () => svc.outbox.react(m.id, emoji));

  void copyText(BuildContext context, MessageView m) {
    Clipboard.setData(ClipboardData(text: m.text));
    Toaster.maybeOf(context)?.show('Copied.', kind: ToastKind.success);
  }

  void copyLink(BuildContext context, MessageView m) {
    Clipboard.setData(ClipboardData(text: '${s.origin.toString().replaceAll(RegExp(r'/$'), '')}/#m/${m.id}'));
    Toaster.maybeOf(context)?.show('Link copied.', kind: ToastKind.success);
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }
}
