// The list screens' queries (M4 spec §5.4): each is a Stream over the database that emits again whenever a table it
// reads changes (drift's watch), so the screens never keep a second copy of rows. Unread counts are the server's
// (GET /me/unread, read:update) raised by messages stored since the read marker (the web counts new messages the same
// way between refreshes).
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../store/database.dart' hide NotifyPref;
import '../sync/reducers/lists.dart' show ListsMeta;
import 'model.dart';

class ListsQueries {
  ListsQueries(this.db, {required this.me, required this.nowMs});
  final CindrlyDatabase db;

  /// This account's user id.
  final String Function() me;

  /// The server clock (timed mutes).
  final int Function() nowMs;

  /// Re-runs [compute] whenever one of [tables] changes (and once at the start).
  Stream<T> _watch<T>(Set<ResultSetImplementation<dynamic, dynamic>> tables, Future<T> Function() compute) =>
      db.customSelect('SELECT 1', readsFrom: tables).watch().asyncMap((_) => compute());

  // ------------------------------------------------------------------------------------------------- pieces

  Future<Map<String, NotifyPref>> _prefs() async => {
    for (final p in await db.select(db.notifyPrefs).get()) p.target: NotifyPref.decode(p.level),
  };

  /// Unread state by conversation id (channel or DM). [everyMessage]: ids where each message counts as a mention
  /// (DMs and group chats, as the server counts them).
  ///
  /// The server's counts (GET /me/unread at [ListsMeta.unreadSince], read:update) are raised by the messages stored
  /// here that arrived after them, as app.js does between refreshes: each one not by this account adds to the count,
  /// and a mention of this account or a reply to it adds to the mentions (app.js mentionKind's direct @name rule and
  /// reply.authorId; @everyone and role pings need permissions this query doesn't have and wait for the next
  /// refresh). Messages from blocked people never count as mentions. Before any refresh, the larger of the two counts.
  Future<Map<String, Unread>> _unread({Set<String> everyMessage = const {}}) async {
    final since = int.tryParse(await db.getMeta(ListsMeta.unreadSince) ?? '');
    final myId = me();
    final myName = (await (db.select(db.users)..where((t) => t.id.equals(myId))).getSingleOrNull())?.username ?? '';
    final named = myName.isEmpty ? null : RegExp('(^|\\s)@${RegExp.escape(myName)}(?![\\w.])', caseSensitive: false);
    final rows = await db
        .customSelect(
          'SELECT m.conversation_id AS c, m.created_at AS at, m.body AS body, m.payload AS payload, '
          '(SELECT r.author_id FROM messages r WHERE r.id = m.reply_to) AS reply_author, '
          'EXISTS (SELECT 1 FROM relationships b WHERE b.user_id = m.author_id AND b.type = \'blocked\') AS blocked '
          'FROM messages m '
          'LEFT JOIN read_states rs ON rs.conversation_id = m.conversation_id '
          'WHERE m.author_id != ? AND m.pending = 0 AND ('
          '(rs.last_read_id IS NOT NULL AND m.id > rs.last_read_id) OR '
          '(rs.last_read_id IS NULL AND ? IS NOT NULL AND m.created_at > ?))',
          variables: [Variable.withString(myId), Variable<int>(since), Variable<int>(since)],
          readsFrom: {db.messages, db.readStates, db.relationships, db.users},
        )
        .get();
    // All stored since the read marker / only those after the server's counts / of those, the mentions (and, for
    // every-message conversations, those not from blocked people).
    final all = <String, int>{}, fresh = <String, int>{}, pings = <String, int>{}, allPings = <String, int>{};
    for (final r in rows) {
      final c = r.read<String>('c');
      all[c] = (all[c] ?? 0) + 1;
      final isNew = since == null || r.read<int>('at') > since;
      if (isNew) fresh[c] = (fresh[c] ?? 0) + 1;
      if (r.read<bool>('blocked')) continue;
      final ping =
          everyMessage.contains(c) ||
          r.readNullable<String>('reply_author') == myId ||
          (named != null && named.hasMatch(_textOf(r.readNullable<String>('payload'), r.readNullable<String>('body'))));
      if (!ping) continue;
      allPings[c] = (allPings[c] ?? 0) + 1;
      if (isNew) pings[c] = (pings[c] ?? 0) + 1;
    }
    Unread combine(int serverCount, int serverMentions, String c) => since == null
        ? Unread(
            count: serverCount > (all[c] ?? 0) ? serverCount : (all[c] ?? 0),
            mentions: serverMentions > (allPings[c] ?? 0) ? serverMentions : (allPings[c] ?? 0),
          )
        : Unread(count: serverCount + (fresh[c] ?? 0), mentions: serverMentions + (pings[c] ?? 0));
    final out = <String, Unread>{};
    for (final rs in await db.select(db.readStates).get()) {
      out[rs.conversationId] = combine(rs.unread, rs.mentions, rs.conversationId);
    }
    for (final c in all.keys) {
      out.putIfAbsent(c, () => combine(0, 0, c));
    }
    return out;
  }

  /// The unread state now, by conversation id (tests and diagnostics; the screens use the streams).
  Future<Map<String, Unread>> unreadNow({Set<String> everyMessage = const {}}) => _unread(everyMessage: everyMessage);

  /// A stored message's text: the opened payload's `t`, else the body.
  static String _textOf(String? payload, String? body) {
    if (payload != null) {
      final t = _map(payload)['t'];
      if (t is String) return t;
    }
    return body ?? '';
  }

  Person _person(User u) => Person(
    id: u.id,
    username: u.username,
    displayName: u.displayName,
    presence: u.presence,
    status: u.status,
    customStatus: u.customStatus,
    avatar: u.avatar,
    bot: u.bot,
    raw: _map(u.json),
  );

  static Map<String, dynamic> _map(String? s) {
    if (s == null || s.isEmpty) return {};
    try {
      final v = jsonDecode(s);
      return v is Map ? Map<String, dynamic>.from(v) : {};
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, Person>> _people(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return {};
    final rows = await (db.select(db.users)..where((t) => t.id.isIn(list))).get();
    return {for (final u in rows) u.id: _person(u)};
  }

  /// The rail's order: the web's folders flattened (M4 shows them flat), then the rest by when they were joined.
  Future<List<String>> _railOrder() async {
    final raw = await db.getMeta(ListsMeta.rail);
    final rail = _map(raw);
    final folders = <String, List<String>>{};
    for (final f in (rail['folders'] is List ? rail['folders'] as List : const [])) {
      if (f is Map && f['id'] is String) {
        folders[f['id'] as String] = [
          for (final s in (f['servers'] is List ? f['servers'] as List : const [])) ?(s is String ? s : null),
        ];
      }
    }
    final out = <String>[];
    for (final o in (rail['order'] is List ? rail['order'] as List : const [])) {
      if (o is! String) continue;
      if (o.startsWith('s:')) out.add(o.substring(2));
      if (o.startsWith('f:')) out.addAll(folders[o.substring(2)] ?? const []);
    }
    for (final f in folders.values) {
      for (final s in f) {
        if (!out.contains(s)) out.add(s);
      }
    }
    return out;
  }

  // ----------------------------------------------------------------------------------------------- streams

  /// L1: the servers (not groups) in rail order, with their unread dot and mention badge.
  Stream<List<RailServer>> rail() => _watch(
    {db.servers, db.channels, db.readStates, db.notifyPrefs, db.messages, db.meta},
    () async {
      final servers =
          await (db.select(db.servers)
                ..where((t) => t.kind.equals('group').not())
                ..orderBy([(t) => OrderingTerm(expression: t.position)]))
              .get();
      final order = await _railOrder();
      servers.sort((a, b) {
        final ia = order.indexOf(a.id), ib = order.indexOf(b.id);
        if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
        if (ia >= 0) return -1;
        if (ib >= 0) return 1;
        return a.position.compareTo(b.position);
      });
      final channels = await (db.select(db.channels)..orderBy([(t) => OrderingTerm(expression: t.position)])).get();
      final prefs = await _prefs();
      final unread = await _unread();
      final now = nowMs();
      return [
        for (final s in servers) _railServer(s, channels.where((c) => c.serverId == s.id).toList(), prefs, unread, now),
      ];
    },
  );

  RailServer _railServer(
    Server s,
    List<Channel> chans,
    Map<String, NotifyPref> prefs,
    Map<String, Unread> unread,
    int now,
  ) {
    final sp = prefs[NotifyTarget.server(s.id)];
    var any = false;
    var mentions = 0;
    for (final c in chans) {
      final u = unread[c.id] ?? Unread.zero;
      final level = effectiveLevel(prefs[NotifyTarget.channel(c.id)], sp, now);
      // Voice channels' chats count only when followed (the server says so through their read state).
      if (level != NotifyLevel.muted) mentions += u.mentions;
      if (u.any && level == NotifyLevel.all) any = true;
    }
    final serverMuted = effectiveLevel(sp, null, now) == NotifyLevel.muted;
    final firstText = chans.where((c) => c.type == 'text').firstOrNull;
    return RailServer(
      id: s.id,
      name: s.name,
      icon: s.icon,
      firstChannelId: firstText?.id,
      badges: RowBadges(unread: any && !serverMuted, mentions: mentions, muted: serverMuted),
    );
  }

  /// A server's (or group's) facts for its header and menus.
  Stream<ServerInfo?> server(String id) => _watch({db.servers, db.members}, () async {
    final s = await (db.select(db.servers)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (s == null) return null;
    final j = _map(s.json);
    final count =
        await (db.selectOnly(db.members)
              ..addColumns([db.members.userId.count()])
              ..where(db.members.serverId.equals(id)))
            .map((r) => r.read(db.members.userId.count()) ?? 0)
            .getSingle();
    final timeout = j['timeout'] is Map ? (j['timeout'] as Map)['until'] : null;
    return ServerInfo(
      id: s.id,
      name: s.name,
      kind: s.kind,
      ownerId: s.ownerId,
      icon: s.icon,
      myPerms: j['myPerms'] is num ? (j['myPerms'] as num).toInt() : 0,
      description: j['description'] is String ? j['description'] as String : '',
      timeoutUntil: timeout is num && timeout > nowMs() ? timeout.toInt() : null,
      memberCount: count,
    );
  });

  /// L3: a server's categories with their channels, in order, with unread state and levels.
  Stream<List<CategoryItem>> channelsOf(String serverId) =>
      _watch({db.channels, db.categories, db.readStates, db.notifyPrefs, db.messages, db.meta}, () async {
        final cats =
            await (db.select(db.categories)
                  ..where((t) => t.serverId.equals(serverId))
                  ..orderBy([(t) => OrderingTerm(expression: t.position)]))
                .get();
        final chans =
            await (db.select(db.channels)
                  ..where((t) => t.serverId.equals(serverId))
                  ..orderBy([(t) => OrderingTerm(expression: t.position)]))
                .get();
        final prefs = await _prefs();
        final unread = await _unread();
        final now = nowMs();
        final sp = prefs[NotifyTarget.server(serverId)];
        ChannelItem item(Channel c) => ChannelItem(
          id: c.id,
          serverId: c.serverId,
          name: c.name,
          type: c.type,
          position: c.position,
          categoryId: c.categoryId ?? '',
          topic: c.topic,
          pref: prefs[NotifyTarget.channel(c.id)],
          badges: RowBadges.of(unread[c.id] ?? Unread.zero, effectiveLevel(prefs[NotifyTarget.channel(c.id)], sp, now)),
        );
        final out = <CategoryItem>[
          for (final cat in cats)
            CategoryItem(
              id: cat.id,
              name: cat.name,
              channels: [for (final c in chans.where((c) => c.categoryId == cat.id)) item(c)],
            ),
        ];
        // Channels whose category row is missing (an older record): one unnamed group at the end.
        final known = cats.map((c) => c.id).toSet();
        final loose = [for (final c in chans.where((c) => !known.contains(c.categoryId))) item(c)];
        if (loose.isNotEmpty) out.add(CategoryItem(id: '$serverId/', name: '', channels: loose));
        return out.where((c) => c.channels.isNotEmpty).toList();
      });

  /// L4: DMs (not closed) and group chats, the latest first.
  Stream<List<ConversationItem>> conversations() => _watch(
    {db.dms, db.servers, db.channels, db.members, db.users, db.readStates, db.notifyPrefs, db.messages, db.meta},
    () async {
      final me = this.me();
      final now = nowMs();
      final prefs = await _prefs();
      final dms = await (db.select(db.dms)..where((t) => t.hidden.equals(false))).get();
      final groups = await (db.select(db.servers)..where((t) => t.kind.equals('group'))).get();
      final groupChannels = groups.isEmpty
          ? <Channel>[]
          : await (db.select(db.channels)
                  ..where((t) => t.serverId.isIn(groups.map((g) => g.id)) & t.type.equals('text'))
                  ..orderBy([(t) => OrderingTerm(expression: t.position)]))
                .get();
      final members = groups.isEmpty
          ? <Member>[]
          : await (db.select(db.members)..where((t) => t.serverId.isIn(groups.map((g) => g.id)))).get();
      final people = await _people([...dms.map((d) => d.userId), ...members.map((m) => m.userId)]);
      final unread = await _unread(everyMessage: {...dms.map((d) => d.id), ...groupChannels.map((c) => c.id)});
      final lastStored = <String, int>{
        for (final r
            in await db
                .customSelect(
                  'SELECT conversation_id AS c, MAX(created_at) AS t FROM messages GROUP BY conversation_id',
                  readsFrom: {db.messages},
                )
                .get())
          r.read<String>('c'): r.read<int?>('t') ?? 0,
      };
      final out = <ConversationItem>[];
      for (final d in dms) {
        final p = people[d.userId];
        final pref = prefs[NotifyTarget.dm(d.id)];
        final last = [d.lastAt ?? 0, lastStored[d.id] ?? 0].reduce((a, b) => a > b ? a : b);
        out.add(
          ConversationItem(
            id: d.id,
            isGroup: false,
            title: p?.shownName ?? 'Unknown user',
            userId: d.userId,
            person: p,
            lastAt: last,
            pref: pref,
            badges: RowBadges.of(unread[d.id] ?? Unread.zero, effectiveLevel(pref, null, now)),
          ),
        );
      }
      for (final g in groups) {
        final chat = groupChannels.where((c) => c.serverId == g.id).firstOrNull;
        final others = [
          for (final m in members)
            if (m.serverId == g.id && m.userId != me) m.userId,
        ];
        final j = _map(g.json);
        final pref = prefs[NotifyTarget.server(g.id)];
        final last = [
          j['lastMessageAt'] is num ? (j['lastMessageAt'] as num).toInt() : 0,
          if (chat != null) lastStored[chat.id] ?? 0,
        ].reduce((a, b) => a > b ? a : b);
        out.add(
          ConversationItem(
            id: g.id,
            isGroup: true,
            title: groupTitle(g.name, [for (final o in others) people[o]?.shownName ?? 'Unknown user']),
            channelId: chat?.id,
            memberIds: others,
            lastAt: last,
            pref: pref,
            badges: RowBadges.of(
              chat == null ? Unread.zero : (unread[chat.id] ?? Unread.zero),
              effectiveLevel(chat == null ? null : prefs[NotifyTarget.channel(chat.id)], pref, now),
            ),
          ),
        );
      }
      out.sort((a, b) => b.lastAt.compareTo(a.lastAt));
      return out;
    },
  );

  /// A group chat's name: its own, else who is in it ("Ana, Ben and 2 others").
  static String groupTitle(String name, List<String> others) {
    if (name.trim().isNotEmpty) return name.trim();
    if (others.isEmpty) return 'Just you';
    if (others.length <= 3) {
      return others.length == 1
          ? others.first
          : '${others.sublist(0, others.length - 1).join(', ')} and ${others.last}';
    }
    return '${others.take(2).join(', ')} and ${others.length - 2} others';
  }

  /// L7: friends, requests both ways and blocked people.
  Stream<List<FriendItem>> friends() => _watch({db.relationships, db.users}, () async {
    final rels = await db.select(db.relationships).get();
    final people = await _people(rels.map((r) => r.userId));
    final out = [for (final r in rels) FriendItem(person: people[r.userId] ?? Person.unknown(r.userId), type: r.type)];
    out.sort((a, b) => a.person.shownName.toLowerCase().compareTo(b.person.shownName.toLowerCase()));
    return out;
  });

  /// Friend requests waiting for an answer (the Friends badge).
  Stream<int> pendingRequests() => _watch({db.relationships}, () async {
    final n = db.relationships.userId.count();
    return (db.selectOnly(db.relationships)
          ..addColumns([n])
          ..where(db.relationships.type.equals('incoming')))
        .map((r) => r.read(n) ?? 0)
        .getSingle();
  });

  /// One relationship type with someone, or null.
  Stream<String?> relationship(String userId) => _watch({db.relationships}, () async {
    final r = await (db.select(db.relationships)..where((t) => t.userId.equals(userId))).getSingleOrNull();
    return r?.type;
  });

  /// L8: a server's members (the presence split is the widget's, from the session's presence).
  Stream<List<MemberItem>> members(String serverId) => _watch({db.members, db.users, db.servers}, () async {
    final s = await (db.select(db.servers)..where((t) => t.id.equals(serverId))).getSingleOrNull();
    final ms = await (db.select(db.members)..where((t) => t.serverId.equals(serverId))).get();
    final people = await _people(ms.map((m) => m.userId));
    final out = [
      for (final m in ms)
        MemberItem(person: people[m.userId] ?? Person.unknown(m.userId), nick: m.nick, owner: m.userId == s?.ownerId),
    ];
    out.sort((a, b) => a.shownName.toLowerCase().compareTo(b.shownName.toLowerCase()));
    return out;
  });

  /// One person, or null when not known here.
  Stream<Person?> person(String userId) => _watch({db.users}, () async {
    final u = await (db.select(db.users)..where((t) => t.id.equals(userId))).getSingleOrNull();
    return u == null ? null : _person(u);
  });

  /// The servers (not groups) [userId] shares with this account.
  Stream<List<String>> sharedServers(String userId) => _watch({db.members, db.servers}, () async {
    final rows = await db
        .customSelect(
          "SELECT s.name AS n FROM servers s JOIN members m ON m.server_id = s.id WHERE m.user_id = ? AND s.kind != 'group' "
          'ORDER BY s.position',
          variables: [Variable.withString(userId)],
          readsFrom: {db.servers, db.members},
        )
        .get();
    return [for (final r in rows) r.read<String>('n')];
  });

  /// Every stored preference by target (Settings → Notifications).
  Stream<Map<String, NotifyPref>> notifyPrefs() => _watch({db.notifyPrefs}, _prefs);

  /// The people this account can start a conversation with: friends, then whoever shares a server or a DM.
  Stream<List<Person>> reachable() => _watch({db.relationships, db.members, db.dms, db.users}, () async {
    final me = this.me();
    final friends = (await (db.select(
      db.relationships,
    )..where((t) => t.type.isIn(['mutual', 'friend']))).get()).map((r) => r.userId).toList();
    final others = (await db.select(db.members).get()).map((m) => m.userId);
    final dmPeers = (await db.select(db.dms).get()).map((d) => d.userId);
    final blocked = (await (db.select(
      db.relationships,
    )..where((t) => t.type.equals('blocked'))).get()).map((r) => r.userId).toSet();
    final ids = <String>[
      ...friends,
      ...others,
      ...dmPeers,
    ].where((i) => i != me && i.isNotEmpty && !blocked.contains(i));
    final people = await _people(ids);
    final order = ids.toSet().toList();
    return [
      for (final i in order)
        if (people[i] != null && people[i]!.bot == false) people[i]!,
    ];
  });

  /// Conversations with unread mentions (the inbox), the latest first.
  Stream<List<InboxItem>> inbox() => _watch(
    {db.dms, db.servers, db.channels, db.users, db.readStates, db.notifyPrefs, db.messages, db.meta, db.members},
    () async {
      final out = <InboxItem>[];
      for (final c in await conversations().first) {
        if (c.badges.mentions == 0) continue;
        out.add(
          InboxItem(
            title: c.title,
            subtitle: c.isGroup ? 'Group chat' : 'Direct message',
            mentions: c.badges.mentions,
            lastAt: c.lastAt,
            dmId: c.isGroup ? null : c.id,
            serverId: c.isGroup ? c.id : null,
            channelId: c.channelId,
            isGroup: c.isGroup,
          ),
        );
      }
      final servers = {for (final s in await db.select(db.servers).get()) s.id: s};
      for (final r in await rail().first) {
        if (r.badges.mentions == 0) continue;
        for (final cat in await channelsOf(r.id).first) {
          for (final ch in cat.channels) {
            if (ch.badges.mentions == 0) continue;
            out.add(
              InboxItem(
                title: '#${ch.name}',
                subtitle: servers[r.id]?.name ?? '',
                mentions: ch.badges.mentions,
                lastAt: 0,
                serverId: r.id,
                channelId: ch.id,
              ),
            );
          }
        }
      }
      out.sort((a, b) => b.lastAt.compareTo(a.lastAt));
      return out;
    },
  );
}
