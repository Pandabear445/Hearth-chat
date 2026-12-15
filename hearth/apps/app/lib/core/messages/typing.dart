// "is typing…" (M4 spec M10, typing.js): who is typing where (6 s after their last event, or until their message
// arrives), and sending `typing` while the field changes at the web's throttle (3 s per conversation, 1 s overall),
// never while offline (it is not queued).
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../app/contracts/nav.dart';
import '../../app/contracts/session.dart';

/// typing.js TYPING_MS.
const typingMs = 6000;

/// typing.js typingLine.
String typingLine(List<String> names) {
  if (names.isEmpty) return '';
  if (names.length == 1) return '${names[0]} is typing…';
  if (names.length < 4) return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last} are typing…';
  return 'Several people are typing…';
}

class Typing {
  Typing(this.s, {this.now = _wall}) {
    _sub = s.typing.listen((e) {
      if (e.userId == s.userId) return;
      _start(e.conversationId, e.userId);
    });
  }

  static DateTime _wall() => DateTime.now();
  final Session s;
  final DateTime Function() now;
  late final StreamSubscription<TypingEvent> _sub;

  final _who = <String, Map<String, Timer>>{};
  final _changes = <String, ValueNotifier<List<String>>>{};

  final _sent = <String, DateTime>{};
  DateTime _sentAny = DateTime.fromMillisecondsSinceEpoch(0);

  /// The ids of who is typing in a conversation (the reader left out), in the order they started.
  ValueListenable<List<String>> who(String conversationId) => _list(conversationId);
  ValueNotifier<List<String>> _list(String c) => _changes[c] ??= ValueNotifier(const []);

  void _start(String conv, String userId) {
    final m = _who[conv] ??= {};
    m.remove(userId)?.cancel();
    m[userId] = Timer(const Duration(milliseconds: typingMs), () => stop(conv, userId));
    _list(conv).value = m.keys.toList();
  }

  /// Their message arrived: they are no longer typing.
  void stop(String conv, String userId) {
    final m = _who[conv];
    if (m == null) return;
    m.remove(userId)?.cancel();
    _list(conv).value = m.keys.toList();
  }

  /// The composer's text changed.
  void changed(ConversationRef c, String text) {
    if (text.isEmpty || s.connection.value != ConnectionStatus.online) return;
    final t = now();
    final last = _sent[c.id];
    if (last != null && t.difference(last).inMilliseconds <= 3000) return;
    if (t.difference(_sentAny).inMilliseconds <= 1000) return;
    _sent[c.id] = t;
    _sentAny = t;
    s.account.socket?.emit('typing', [
      c is DmRef ? {'dmId': c.dmId} : {'channelId': c.id},
    ]);
  }

  Future<void> dispose() async {
    await _sub.cancel();
    for (final m in _who.values) {
      for (final t in m.values) {
        t.cancel();
      }
    }
    for (final n in _changes.values) {
      n.dispose();
    }
  }
}
