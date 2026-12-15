// Every event the server emits over Socket.IO (server/*.js `emit('…')`, plus the names the web client listens for
// that the server builds elsewhere), and what the native app does with each today. docs/native-design/
// server-events.md is the same list for people; test/core/events_test.dart keeps the two and the reducers in step.

enum EventStatus {
  /// A reducer in sync/reducers.dart applies it to the local database (or the session).
  handled,

  /// Deliberately not stored: it is ephemeral (typing, presence lists) or only the connection acts on it.
  connection,

  /// Not handled yet; [ServerEventInfo.milestone] says when (plan §6).
  deferred,
}

class ServerEventInfo {
  const ServerEventInfo(this.name, this.status, this.what, [this.milestone = '']);
  final String name;
  final EventStatus status;
  final String what;
  final String milestone;
}

const _h = EventStatus.handled;
const _c = EventStatus.connection;
const _d = EventStatus.deferred;

const serverEvents = <ServerEventInfo>[
  // Messages and conversations (MVP).
  ServerEventInfo('message:new', _h, 'channel message: stored, opened with the server key (c2)'),
  ServerEventInfo('message:update', _h, 'channel message edited: ciphertext replaced, reopened'),
  ServerEventInfo('message:delete', _h, 'channel message deleted'),
  ServerEventInfo('message:delete-bulk', _h, 'many channel messages deleted (purge, disappearing)'),
  ServerEventInfo('reaction:update', _h, 'reactions on a message: stored with it (M4 MESSAGES)'),
  ServerEventInfo(
    'disappear:update',
    _h,
    'a conversation\'s disappearing timer: stored, drawn as a timer line (M4 MESSAGES)',
  ),
  ServerEventInfo('dm:message', _h, 'DM message (+ the DM and the other person): stored, opened (d3/d2)'),
  ServerEventInfo('dm:update', _h, 'DM message edited'),
  ServerEventInfo('dm:delete', _h, 'DM message deleted'),
  ServerEventInfo('dm:cleared', _h, 'DM history cleared up to a message'),
  ServerEventInfo('keys:state', _h, "a server's key state: new epochs, wraps for this account"),
  ServerEventInfo('server:add', _h, 'joined a server (server, users, key state)'),
  ServerEventInfo('server:update', _h, "a server's settings and channels changed"),
  ServerEventInfo('server:remove', _h, 'left or removed from a server, or it was deleted'),
  ServerEventInfo('member:add', _h, 'someone joined a server'),
  ServerEventInfo('member:remove', _h, 'someone left a server'),
  ServerEventInfo('member:nick', _h, 'server nickname set or cleared'),
  ServerEventInfo('channel:create', _h, 'channel added (the web listens; the server sends server:update today)'),
  ServerEventInfo('channel:update', _h, 'channel changed (as channel:create)'),
  ServerEventInfo('channel:delete', _h, 'channel removed (as channel:create)'),
  ServerEventInfo('user:update', _h, "someone's profile or keys changed (keys go through TrustPolicy)"),
  ServerEventInfo('relationship:update', _h, 'friend request, friend, block, removed'),
  ServerEventInfo('read:update', _h, 'read state of a conversation (from another device)'),
  // The connection.
  ServerEventInfo('session:revoked', _c, 'this session ended: sign out (token_rotated: reconnect with the new token)'),
  ServerEventInfo('flood', _c, 'too many events: the server drops the socket next (reconnect after 10 s)'),
  ServerEventInfo('user:presence', _c, 'presence changes [{id, presence}]: kept in memory (and on the user row)'),
  ServerEventInfo('typing', _c, 'someone is typing: in memory for a few seconds'),
  ServerEventInfo('config:update', _c, 'server configuration changed: refetch /config'),
  ServerEventInfo('server:maintenance', _c, 'maintenance mode on/off: show it, poll /config'),
  ServerEventInfo('server:restarting', _c, 'the server is restarting: expect a reconnect'),
  // Later milestones.
  ServerEventInfo('pin:update', _d, 'pinned messages', 'P1'),
  ServerEventInfo('thread:update', _d, 'thread counts', 'M4 MESSAGES'),
  ServerEventInfo('poll:update', _d, 'polls', 'M4 MESSAGES'),
  ServerEventInfo('message:tags', _d, 'message tags', 'P4'),
  ServerEventInfo('message:file-replies', _d, 'replies to a file', 'P4'),
  ServerEventInfo('dm:tags', _d, 'DM tags', 'P4'),
  ServerEventInfo('dm:file-replies', _d, 'DM replies to a file', 'P4'),
  ServerEventInfo('dm:look', _d, 'DM theme', 'P2'),
  ServerEventInfo('group:look', _d, 'group chat theme', 'P2'),
  ServerEventInfo('saved:update', _d, 'saved messages', 'P1'),
  ServerEventInfo('scheduled:update', _d, 'scheduled messages', 'M4 MESSAGES'),
  ServerEventInfo('scheduled:remove', _d, 'scheduled message sent or removed', 'M4 MESSAGES'),
  ServerEventInfo('membership:update', _h, 'own roles / membership details: kept on the server row', 'M4 LISTS'),
  ServerEventInfo('timeout:update', _h, 'own timeout in a server: kept on the server row', 'M4 LISTS'),
  ServerEventInfo(
    'rail:update',
    _h,
    'server rail order and folders: kept in Meta (the rail shows them flat)',
    'M4 LISTS',
  ),
  ServerEventInfo('personalnicks:changed', _d, 'personal nicknames (another device)', 'P2'),
  ServerEventInfo('wordfilter:changed', _h, 'own word filter (another device): the filter reloads'),
  ServerEventInfo('server:wordfilter', _h, "a server's suggested word list: kept in its record"),
  ServerEventInfo('notify:update', _h, 'notification preference for a conversation: NotifyPrefs', 'M4 LISTS'),
  ServerEventInfo('notify:settings', _h, 'notification settings (quiet hours, previews): kept in Meta', 'M4 LISTS'),
  ServerEventInfo('user:activity', _h, 'activity status: kept on the user row', 'M4 LISTS'),
  ServerEventInfo('profile:comment', _d, 'profile comments', 'P2'),
  ServerEventInfo('updates:new', _d, 'what-is-new posts', 'P2'),
  ServerEventInfo('update-notes', _d, 'release notes', 'P2'),
  ServerEventInfo('events:update', _d, 'server events (calendar)', 'P2'),
  ServerEventInfo('event:starting', _d, 'a server event is starting', 'P2'),
  ServerEventInfo('webhooks:update', _d, 'webhooks list (managers)', 'P4'),
  ServerEventInfo('bot:interaction', _d, 'bot command interaction', 'P4'),
  ServerEventInfo('audit:new', _d, 'audit log entry (managers)', 'P2'),
  ServerEventInfo('server:report', _d, 'report in a server (moderators)', 'P2'),
  ServerEventInfo('admin:report', _d, 'report (site staff)', 'M8 (admin)'),
  ServerEventInfo('admin:alert', _d, 'staff alert', 'M8'),
  ServerEventInfo('admin:alert-channels', _d, 'staff alert channels', 'M8'),
  ServerEventInfo('support:thanks', _d, 'support thank-you', 'M8'),
  ServerEventInfo('soundboard:changed', _d, 'soundboard', 'P4'),
  ServerEventInfo('study:changed', _d, 'study rooms', 'M6'),
  ServerEventInfo('study:enabled', _d, 'study rooms on/off', 'M6'),
  ServerEventInfo('watch:state', _d, 'watch-together state', 'P4'),
  ServerEventInfo('reels:invite', _d, 'reels invite', 'P4'),
  ServerEventInfo('reels:state', _d, 'reels state', 'P4'),
  ServerEventInfo('myreels:changed', _d, 'own reels', 'P4'),
  ServerEventInfo('voice:state', _d, 'who is in which voice channel', 'M6 (calls)'),
  ServerEventInfo('voice:peer-joined', _d, 'voice peer joined', 'M6'),
  ServerEventInfo('voice:peer-left', _d, 'voice peer left', 'M6'),
  ServerEventInfo('voice:signal', _d, 'WebRTC signalling', 'M6'),
  ServerEventInfo('voice:perms', _d, 'voice permissions', 'M6'),
  ServerEventInfo('voice:moved', _d, 'moved to another voice channel', 'M6'),
  ServerEventInfo('voice:kicked', _d, 'removed from voice', 'M6'),
  ServerEventInfo('voice:silenced', _d, 'server-muted', 'M6'),
  ServerEventInfo('voice:board', _d, 'soundboard play', 'M6'),
  ServerEventInfo('call:ring', _d, 'incoming DM call', 'M6'),
  ServerEventInfo('call:end', _d, 'call ended', 'M6'),
  ServerEventInfo('call:declined', _d, 'call declined', 'M6'),
  ServerEventInfo('call:region', _d, 'call media region', 'M6'),
  ServerEventInfo('ice:changed', _d, 'TURN/ICE servers changed', 'M6'),
  ServerEventInfo('relays:mine', _d, 'own relay servers', 'M6'),
];

ServerEventInfo? eventInfo(String name) {
  for (final e in serverEvents) {
    if (e.name == name) return e;
  }
  return null;
}
