// What the list screens show (M4 spec §2.2), as plain values built by queries.dart from the database, and the
// notification-level rules the web client applies to them (public/js/app.js 2382-2530: notifyLevel, serverUnread,
// applyReadState). Nothing here talks to the server.
import 'dart:convert';

/// Where a notification preference applies: a server (or group), a channel, or a DM.
abstract final class NotifyTarget {
  static String server(String id) => 's:$id';
  static String channel(String id) => 'c:$id';
  static String dm(String id) => 'd:$id';
}

/// What a conversation tells you about, after its own and its server's preference (the web's 'all' | 'mentions' |
/// 'muted').
enum NotifyLevel { all, mentions, muted }

/// One stored preference (the server's notify_prefs row): level 'default' | 'all' | 'mentions' | 'none', a timed mute,
/// and whether @everyone is switched off.
class NotifyPref {
  const NotifyPref(this.level, {this.muteUntil, this.suppressEveryone = false});
  final String level;
  final int? muteUntil;
  final bool suppressEveryone;

  static const none = NotifyPref('default');

  /// The NotifyPrefs.level column: the level, or a JSON object with a timed mute / the @everyone switch
  /// (reducers/lists.dart applyNotifyPref writes it).
  static NotifyPref decode(String? stored) {
    if (stored == null || stored.isEmpty) return none;
    if (!stored.startsWith('{')) return NotifyPref(stored);
    try {
      final m = jsonDecode(stored) as Map;
      return NotifyPref(
        m['level'] is String ? m['level'] as String : 'default',
        muteUntil: m['muteUntil'] is num ? (m['muteUntil'] as num).toInt() : null,
        suppressEveryone: m['e'] == 1,
      );
    } catch (_) {
      return none;
    }
  }

  bool mutedAt(int nowMs) => muteUntil != null && muteUntil! > nowMs;

  /// The level set here, or null for "use the default" (the server's, then All).
  String? get explicit => level == 'default' ? null : level;
}

/// The web's notifyLevel(): a timed mute on the conversation or its server mutes it; otherwise the conversation's own
/// level, else its server's, else All; 'none' is muted.
NotifyLevel effectiveLevel(NotifyPref? own, NotifyPref? server, int nowMs) {
  if ((own?.mutedAt(nowMs) ?? false) || (server?.mutedAt(nowMs) ?? false)) return NotifyLevel.muted;
  final l = own?.explicit ?? server?.explicit ?? 'all';
  return switch (l) {
    'none' || 'muted' => NotifyLevel.muted,
    'mentions' => NotifyLevel.mentions,
    _ => NotifyLevel.all,
  };
}

/// The menus' choice for a target ('default' | 'all' | 'mentions' | 'none').
String choiceOf(NotifyPref? p) => p == null ? 'default' : (p.level == 'muted' ? 'none' : p.level);

/// Unread state of one conversation as the lists show it.
class Unread {
  const Unread({this.count = 0, this.mentions = 0});
  final int count;
  final int mentions;
  static const zero = Unread();
  bool get any => count > 0;
}

/// What a conversation's row shows of its unread state at [level]: muted rows have no badge and no bold; "only
/// mentions" rows show the mention badge but not the unread dot (app.js applyReadState, serverUnread).
class RowBadges {
  const RowBadges({required this.unread, required this.mentions, required this.muted});
  final bool unread;
  final int mentions;
  final bool muted;

  factory RowBadges.of(Unread u, NotifyLevel level) => RowBadges(
    unread: u.any && level == NotifyLevel.all,
    mentions: level == NotifyLevel.muted ? 0 : u.mentions,
    muted: level == NotifyLevel.muted,
  );
}

/// A person as the lists show them.
class Person {
  const Person({
    required this.id,
    required this.username,
    this.displayName,
    this.presence,
    this.status,
    this.customStatus,
    this.avatar,
    this.bot = false,
    this.raw = const {},
  });
  final String id;
  final String username;
  final String? displayName;

  /// online / idle / dnd / offline as stored (the session's presence map is newer when it has the person).
  final String? presence;

  /// The account's own chosen status (online / idle / dnd / invisible): only known for this account.
  final String? status;
  final String? customStatus;
  final String? avatar;
  final bool bot;

  /// The user record as the server sent it (profile fields the lists don't model).
  final Map<String, dynamic> raw;

  String get shownName => (displayName != null && displayName!.isNotEmpty) ? displayName! : username;

  Map<String, dynamic> get profile => raw['profile'] is Map ? Map<String, dynamic>.from(raw['profile'] as Map) : {};

  static Person unknown(String id) => Person(id: id, username: 'Unknown user');
}

/// A server on the rail (L1).
class RailServer {
  const RailServer({required this.id, required this.name, this.icon, required this.badges, this.firstChannelId});
  final String id;
  final String name;
  final String? icon;
  final RowBadges badges;

  /// Its first text channel (where a tap on the tile goes when nothing else is remembered).
  final String? firstChannelId;
}

/// Permission bits the lists need (public/js/perms.js).
abstract final class Perm {
  static const viewChannel = 1 << 0;
  static const sendMessages = 1 << 1;
  static const createInvite = 1 << 8;
  static const administrator = 1 << 30;
}

/// A server's own facts for its header and menus (L3).
class ServerInfo {
  const ServerInfo({
    required this.id,
    required this.name,
    required this.kind,
    this.ownerId,
    this.icon,
    this.myPerms = 0,
    this.description = '',
    this.timeoutUntil,
    this.memberCount = 0,
  });
  final String id;
  final String name;
  final String kind;
  final String? ownerId;
  final String? icon;
  final int myPerms;
  final String description;
  final int? timeoutUntil;
  final int memberCount;

  bool get isGroup => kind == 'group';
  bool canInvite(String me) => !isGroup && (ownerId == me || myPerms & (Perm.createInvite | Perm.administrator) != 0);
}

/// One channel row (L3).
class ChannelItem {
  const ChannelItem({
    required this.id,
    required this.serverId,
    required this.name,
    required this.type,
    required this.position,
    required this.categoryId,
    this.topic,
    required this.badges,
    required this.pref,
  });
  final String id;
  final String serverId;
  final String name;
  final String type;
  final int position;
  final String categoryId;
  final String? topic;
  final RowBadges badges;

  /// The channel's own stored preference (its menu's tick).
  final NotifyPref? pref;

  bool get isVoice => type == 'voice';
}

/// A category with its channels, in order (L3).
class CategoryItem {
  const CategoryItem({required this.id, required this.name, required this.channels});
  final String id;
  final String name;
  final List<ChannelItem> channels;
}

/// One row in the DM list (L4): a 1:1 DM or a group chat.
class ConversationItem {
  const ConversationItem({
    required this.id,
    required this.isGroup,
    required this.title,
    required this.lastAt,
    required this.badges,
    this.userId,
    this.person,
    this.channelId,
    this.memberIds = const [],
    this.pref,
  });

  /// The DM's id, or the group's (server) id.
  final String id;
  final bool isGroup;
  final String title;
  final int lastAt;
  final RowBadges badges;

  /// 1:1 only: who it is with.
  final String? userId;
  final Person? person;

  /// Groups only: the group's chat channel, and who is in it besides this account.
  final String? channelId;
  final List<String> memberIds;
  final NotifyPref? pref;

  /// The notify target its menu sets.
  String get target => isGroup ? NotifyTarget.server(id) : NotifyTarget.dm(id);
}

/// One row in Friends (L7): mutual (a friend), incoming / outgoing (a request), blocked.
class FriendItem {
  const FriendItem({required this.person, required this.type});
  final Person person;
  final String type;
  bool get isFriend => type == 'mutual' || type == 'friend';
}

/// One row in the member list (L8).
class MemberItem {
  const MemberItem({required this.person, this.nick, this.owner = false});
  final Person person;
  final String? nick;
  final bool owner;
  String get shownName => (nick != null && nick!.isNotEmpty) ? nick! : person.shownName;
}

/// A conversation with unread mentions, for the inbox (Notifications: the phone's tab, the desktop's bell).
class InboxItem {
  const InboxItem({
    required this.title,
    required this.subtitle,
    required this.mentions,
    required this.lastAt,
    this.serverId,
    this.channelId,
    this.dmId,
    this.isGroup = false,
  });
  final String title;
  final String subtitle;
  final int mentions;
  final int lastAt;

  /// A channel (serverId + channelId), a group's chat (isGroup) or a DM (dmId).
  final String? serverId;
  final String? channelId;
  final String? dmId;
  final bool isGroup;
}
