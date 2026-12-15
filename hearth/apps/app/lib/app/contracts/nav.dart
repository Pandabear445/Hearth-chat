// Where the app is (M4 spec §3.5): one sealed NavLocation drives the desktop and tablet shells (as selections in the
// rail and sidebar) and the phone shell (as a page stack). Overlays are routes packages register (RouteRegistry).
import 'package:flutter/foundation.dart';

/// A conversation: a server channel, a DM or a group channel.
sealed class ConversationRef {
  const ConversationRef();
  String get id;

  Map<String, Object?> toJson();

  static ConversationRef? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    if (id is! String) return null;
    return switch (j['k']) {
      'c' when j['s'] is String => ChannelRef(j['s'] as String, id),
      'd' => DmRef(id),
      'g' when j['s'] is String => GroupRef(j['s'] as String, id),
      _ => null,
    };
  }
}

class ChannelRef extends ConversationRef {
  const ChannelRef(this.serverId, this.channelId);
  final String serverId, channelId;
  @override
  String get id => channelId;
  @override
  Map<String, Object?> toJson() => {'k': 'c', 's': serverId, 'id': channelId};
  @override
  bool operator ==(Object other) => other is ChannelRef && other.serverId == serverId && other.channelId == channelId;
  @override
  int get hashCode => Object.hash('c', serverId, channelId);
}

class DmRef extends ConversationRef {
  const DmRef(this.dmId);
  final String dmId;
  @override
  String get id => dmId;
  @override
  Map<String, Object?> toJson() => {'k': 'd', 'id': dmId};
  @override
  bool operator ==(Object other) => other is DmRef && other.dmId == dmId;
  @override
  int get hashCode => Object.hash('d', dmId);
}

class GroupRef extends ConversationRef {
  const GroupRef(this.serverId, this.channelId);
  final String serverId, channelId;
  @override
  String get id => channelId;
  @override
  Map<String, Object?> toJson() => {'k': 'g', 's': serverId, 'id': channelId};
  @override
  bool operator ==(Object other) => other is GroupRef && other.serverId == serverId && other.channelId == channelId;
  @override
  int get hashCode => Object.hash('g', serverId, channelId);
}

/// The settings sections of §2.6 (packages register their content in SettingsRegistry).
enum SettingsSection { myAccount, myProfile, appearance, notifications, privacy, accounts, desktop, about }

sealed class NavLocation {
  const NavLocation();

  /// Overlays sit on top of a base location (profile, safety number, settings, invite).
  bool get isOverlay => false;

  Map<String, Object?> toJson();

  /// The last place is restored on start (Meta 'nav.last'); overlays are never restored.
  static NavLocation? fromJson(Object? j) {
    if (j is! Map) return null;
    String? s(String k) => j[k] is String ? j[k] as String : null;
    return switch (j['t']) {
      'home' => const HomeLocation(),
      'friends' => const FriendsLocation(),
      'inbox' => const InboxLocation(),
      'server' when s('s') != null => ServerHomeLocation(s('s')!),
      'channel' when s('s') != null && s('c') != null => ChannelLocation(s('s')!, s('c')!),
      'dm' when s('d') != null => DmLocation(s('d')!),
      'group' when s('s') != null && s('c') != null => GroupLocation(s('s')!, s('c')!),
      // A jump is restored as its conversation (the message may be gone by the next start).
      'message' => switch (ConversationRef.fromJson(j['c'])) {
        ChannelRef(:final serverId, :final channelId) => ChannelLocation(serverId, channelId),
        DmRef(:final dmId) => DmLocation(dmId),
        GroupRef(:final serverId, :final channelId) => GroupLocation(serverId, channelId),
        null => null,
      },
      _ => null,
    };
  }
}

class HomeLocation extends NavLocation {
  const HomeLocation();
  @override
  Map<String, Object?> toJson() => {'t': 'home'};
  @override
  bool operator ==(Object other) => other is HomeLocation;
  @override
  int get hashCode => 1;
}

class FriendsLocation extends NavLocation {
  const FriendsLocation();
  @override
  Map<String, Object?> toJson() => {'t': 'friends'};
  @override
  bool operator ==(Object other) => other is FriendsLocation;
  @override
  int get hashCode => 2;
}

class InboxLocation extends NavLocation {
  const InboxLocation();
  @override
  Map<String, Object?> toJson() => {'t': 'inbox'};
  @override
  bool operator ==(Object other) => other is InboxLocation;
  @override
  int get hashCode => 3;
}

class ServerHomeLocation extends NavLocation {
  const ServerHomeLocation(this.serverId);
  final String serverId;
  @override
  Map<String, Object?> toJson() => {'t': 'server', 's': serverId};
  @override
  bool operator ==(Object other) => other is ServerHomeLocation && other.serverId == serverId;
  @override
  int get hashCode => Object.hash(4, serverId);
}

class ChannelLocation extends NavLocation {
  const ChannelLocation(this.serverId, this.channelId);
  final String serverId, channelId;
  ConversationRef get ref => ChannelRef(serverId, channelId);
  @override
  Map<String, Object?> toJson() => {'t': 'channel', 's': serverId, 'c': channelId};
  @override
  bool operator ==(Object other) =>
      other is ChannelLocation && other.serverId == serverId && other.channelId == channelId;
  @override
  int get hashCode => Object.hash(5, serverId, channelId);
}

class DmLocation extends NavLocation {
  const DmLocation(this.dmId);
  final String dmId;
  ConversationRef get ref => DmRef(dmId);
  @override
  Map<String, Object?> toJson() => {'t': 'dm', 'd': dmId};
  @override
  bool operator ==(Object other) => other is DmLocation && other.dmId == dmId;
  @override
  int get hashCode => Object.hash(6, dmId);
}

class GroupLocation extends NavLocation {
  const GroupLocation(this.serverId, this.channelId);
  final String serverId, channelId;
  ConversationRef get ref => GroupRef(serverId, channelId);
  @override
  Map<String, Object?> toJson() => {'t': 'group', 's': serverId, 'c': channelId};
  @override
  bool operator ==(Object other) =>
      other is GroupLocation && other.serverId == serverId && other.channelId == channelId;
  @override
  int get hashCode => Object.hash(7, serverId, channelId);
}

/// Jump to a message (and its conversation).
class MessageLocation extends NavLocation {
  const MessageLocation(this.conversation, this.messageId);
  final ConversationRef conversation;
  final String messageId;
  @override
  Map<String, Object?> toJson() => {'t': 'message', 'c': conversation.toJson(), 'm': messageId};
  @override
  bool operator ==(Object other) =>
      other is MessageLocation && other.conversation == conversation && other.messageId == messageId;
  @override
  int get hashCode => Object.hash(8, conversation, messageId);
}

abstract class OverlayLocation extends NavLocation {
  const OverlayLocation();
  @override
  bool get isOverlay => true;
  @override
  Map<String, Object?> toJson() => {'t': 'overlay'};
}

class ProfileLocation extends OverlayLocation {
  const ProfileLocation(this.userId);
  final String userId;
  @override
  bool operator ==(Object other) => other is ProfileLocation && other.userId == userId;
  @override
  int get hashCode => Object.hash(9, userId);
}

class SafetyLocation extends OverlayLocation {
  const SafetyLocation(this.userId);
  final String userId;
  @override
  bool operator ==(Object other) => other is SafetyLocation && other.userId == userId;
  @override
  int get hashCode => Object.hash(10, userId);
}

class SettingsLocation extends OverlayLocation {
  const SettingsLocation([this.section]);
  final SettingsSection? section;
  @override
  bool operator ==(Object other) => other is SettingsLocation && other.section == section;
  @override
  int get hashCode => Object.hash(11, section);
}

class InviteLocation extends OverlayLocation {
  const InviteLocation(this.code);
  final String code;
  @override
  bool operator ==(Object other) => other is InviteLocation && other.code == code;
  @override
  int get hashCode => Object.hash(12, code);
}

/// Where the app is and how to move. One per session (each account remembers its own place).
abstract class Nav {
  /// The base location (never an overlay).
  ValueListenable<NavLocation> get location;

  /// The overlays open on top, bottom first.
  ValueListenable<List<OverlayLocation>> get overlays;

  void go(NavLocation l);

  /// Moves to [l] in place of where the app is, adding no step to Back (leaving a jump for the present). When the
  /// step before was [l] itself, that step is used up, so Back goes where it would have gone from there.
  void replace(NavLocation l);

  /// Closes the top overlay, else goes up one level (phone: pops the stack).
  void back();
  void openOverlay(OverlayLocation l);

  /// Closes [l] if it is open (a dialog closed by its own button).
  void closeOverlay(OverlayLocation l);

  /// A back step a page takes itself (a settings section going back to the section list). [back] asks the latest
  /// handler first; one that returns true took the step. Returns the function that removes [handler]. There is one
  /// system Back handler on phones (the shell's), so a page never adds a PopScope of its own.
  VoidCallback addBackHandler(bool Function() handler);
}
