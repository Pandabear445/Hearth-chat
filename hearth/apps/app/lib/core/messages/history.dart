// History paging both ways (M4 spec M2): `GET /channels|dms/:id/messages?before|after|around&limit=50` into the
// database through the same reducers events use. The list never reads these answers directly.
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../app/contracts/nav.dart';
import '../../app/contracts/session.dart';
import '../sync/registry.dart' show asList, asMap;
import 'queries.dart';

/// What is known about a conversation's stored history.
class HistoryState {
  const HistoryState({
    this.loading = false,
    this.loaded = false,
    this.hasOlder = true,
    this.hasNewer = false,
    this.hidden = false,
    this.error,
  });

  /// A page is on its way.
  final bool loading;

  /// The newest page came at least once this session.
  final bool loaded;

  /// More history before the oldest stored message / after the newest (a jump leaves a gap to the present).
  final bool hasOlder, hasNewer;

  /// The reader joined with "New members can't read messages from before they joined" (the start shows one line).
  final bool hidden;
  final String? error;

  HistoryState copy({bool? loading, bool? loaded, bool? hasOlder, bool? hasNewer, bool? hidden, String? error}) =>
      HistoryState(
        loading: loading ?? this.loading,
        loaded: loaded ?? this.loaded,
        hasOlder: hasOlder ?? this.hasOlder,
        hasNewer: hasNewer ?? this.hasNewer,
        hidden: hidden ?? this.hidden,
        error: error,
      );
}

class MessageHistory {
  MessageHistory(this.s, this.queries);
  final Session s;
  final MessageQueries queries;
  static const pageSize = 50;

  final _states = <String, ValueNotifier<HistoryState>>{};

  ValueListenable<HistoryState> state(ConversationRef c) => _state(c.id);
  ValueNotifier<HistoryState> _state(String id) => _states[id] ??= ValueNotifier(const HistoryState());

  static String _path(ConversationRef c) => switch (c) {
    DmRef(:final dmId) => '/dms/$dmId/messages',
    ChannelRef(:final channelId) || GroupRef(:final channelId) => '/channels/$channelId/messages',
  };

  /// The newest page. Stored rows older than it that it does not reach are dropped when it leaves a gap (missed while
  /// away): they come back, in order, when the reader scrolls up to them.
  Future<void> latest(ConversationRef c) async {
    final page = await _get(c, {'limit': '$pageSize'});
    if (page == null) return;
    final msgs = asList(page['messages']);
    final (_, newestBefore) = await queries.bounds(c.id);
    final oldest = msgs.isEmpty ? null : asMap(msgs.first)['id'] as String?;
    final gap = page['hasMore'] == true && oldest != null && newestBefore != null && newestBefore.compareTo(oldest) < 0;
    if (gap) {
      await (s.db.delete(s.db.messages)..where(
            (t) => t.conversationId.equals(c.id) & t.pending.equals(false) & t.id.isSmallerThanValue(oldest),
          ))
          .go();
    }
    await _apply(c, page);
    final st = _state(c.id);
    st.value = st.value.copy(
      loading: false,
      loaded: true,
      hasOlder: page['hasMore'] == true,
      hasNewer: false,
      hidden: page['hidden'] == true,
    );
  }

  /// The page before the oldest stored message (scrolling up).
  Future<void> older(ConversationRef c) async {
    final st = _state(c.id);
    if (st.value.loading || !st.value.hasOlder) return;
    final (oldest, _) = await queries.bounds(c.id);
    if (oldest == null) return latest(c);
    final page = await _get(c, {'before': oldest, 'limit': '$pageSize'});
    if (page == null) return;
    await _apply(c, page);
    st.value = st.value.copy(loading: false, hasOlder: page['hasMore'] == true, hidden: page['hidden'] == true);
  }

  /// The page after the newest stored message (after a jump, scrolling down towards the present).
  Future<void> newer(ConversationRef c) async {
    final st = _state(c.id);
    if (st.value.loading || !st.value.hasNewer) return;
    final (_, newest) = await queries.bounds(c.id);
    if (newest == null) return latest(c);
    final page = await _get(c, {'after': newest, 'limit': '$pageSize'});
    if (page == null) return;
    await _apply(c, page);
    st.value = st.value.copy(loading: false, hasNewer: page['hasNewer'] == true);
  }

  /// The page around one message (a jump: `/#m/<id>`, a reply's quote).
  Future<void> around(ConversationRef c, String messageId) async {
    final page = await _get(c, {'around': messageId});
    if (page == null) return;
    await _apply(c, page);
    final st = _state(c.id);
    st.value = st.value.copy(loading: false, hasOlder: page['hasMore'] == true, hasNewer: page['hasNewer'] == true);
  }

  Future<Map<String, dynamic>?> _get(ConversationRef c, Map<String, String> q) async {
    final st = _state(c.id);
    st.value = st.value.copy(loading: true);
    try {
      final query = q.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&');
      return await s.api.get('${_path(c)}?$query');
    } catch (e) {
      st.value = st.value.copy(loading: false, error: e.toString());
      return null;
    }
  }

  Future<void> _apply(ConversationRef c, Map<String, dynamic> page) async {
    final kind = c is DmRef ? 'dmMessage' : 'channelMessage';
    for (final m in asList(page['messages'])) {
      await s.sync.applyRow(kind, asMap(m));
    }
    for (final e in asList(page['timerEvents'])) {
      await s.sync.applyRow('timerEvent', {...asMap(e), 'conversationId': c.id});
    }
  }

  void dispose() {
    for (final n in _states.values) {
      n.dispose();
    }
    _states.clear();
  }
}
