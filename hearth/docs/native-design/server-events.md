# Server events: what the native app handles

Every event the server sends over Socket.IO, found by reading `hearth/server/*.js` (each `emit('…')`) and the names
the web client listens for (`socket.on('…')` in `hearth/public/js`). The app's list is
`apps/app/lib/core/sync/events.dart`; `apps/app/test/core/sync_test.dart` fails if this table and that list disagree,
or if an event marked handled is not applied by the reducers (`lib/core/sync/sync.dart`).

Status:

- **handled**: a reducer applies it to the local database (or hands it to the account: `keys:state` opens server keys).
- **connection**: not stored on purpose. The connection acts on it (`session:revoked`, `flood`), or it is ephemeral
  state kept in memory (presence, typing, configuration and maintenance flags).
- **deferred**: not handled yet; the milestone column says when (plan §6).

Totals (M3): 86 events. 21 handled, 7 connection, 58 deferred.

`channel:create`, `channel:update` and `channel:delete` are on the list because the web client listens for them. The
server sends channel changes inside `server:update` today. The reducers handle both.

To refresh the list when the server changes:

```sh
cd hearth
grep -ohE "emit\(\s*'[a-zA-Z:_-]+'" server/*.js | sort -u
grep -ohE "socket\.on\(\s*'[a-zA-Z:_-]+'" public/js/*.js | sort -u
```

| Event | Status | What | When |
|---|---|---|---|
| `message:new` | handled | channel message: stored, opened with the server key (c2) |  |
| `message:update` | handled | channel message edited: ciphertext replaced, reopened |  |
| `message:delete` | handled | channel message deleted |  |
| `message:delete-bulk` | handled | many channel messages deleted (purge, disappearing) |  |
| `dm:message` | handled | DM message (+ the DM and the other person): stored, opened (d3/d2) |  |
| `dm:update` | handled | DM message edited |  |
| `dm:delete` | handled | DM message deleted |  |
| `dm:cleared` | handled | DM history cleared up to a message |  |
| `keys:state` | handled | a server's key state: new epochs, wraps for this account |  |
| `server:add` | handled | joined a server (server, users, key state) |  |
| `server:update` | handled | a server's settings and channels changed |  |
| `server:remove` | handled | left or removed from a server, or it was deleted |  |
| `member:add` | handled | someone joined a server |  |
| `member:remove` | handled | someone left a server |  |
| `member:nick` | handled | server nickname set or cleared |  |
| `channel:create` | handled | channel added (the web listens; the server sends server:update today) |  |
| `channel:update` | handled | channel changed (as channel:create) |  |
| `channel:delete` | handled | channel removed (as channel:create) |  |
| `user:update` | handled | someone's profile or keys changed (keys go through TrustPolicy) |  |
| `relationship:update` | handled | friend request, friend, block, removed |  |
| `read:update` | handled | read state of a conversation (from another device) |  |
| `session:revoked` | connection | this session ended: sign out (token_rotated: reconnect with the new token) |  |
| `flood` | connection | too many events: the server drops the socket next (reconnect after 10 s) |  |
| `user:presence` | connection | presence changes [{id, presence}]: kept in memory (and on the user row) |  |
| `typing` | connection | someone is typing: in memory for a few seconds |  |
| `config:update` | connection | server configuration changed: refetch /config |  |
| `server:maintenance` | connection | maintenance mode on/off: show it, poll /config |  |
| `server:restarting` | connection | the server is restarting: expect a reconnect |  |
| `reaction:update` | deferred | reactions | M4 (chat UI) |
| `pin:update` | deferred | pinned messages | M4 |
| `thread:update` | deferred | thread counts | M4 |
| `poll:update` | deferred | polls | M4 |
| `message:tags` | deferred | message tags | M4 |
| `message:file-replies` | deferred | replies to a file | M4 |
| `dm:tags` | deferred | DM tags | M4 |
| `dm:file-replies` | deferred | DM replies to a file | M4 |
| `dm:look` | deferred | DM theme | M4 |
| `group:look` | deferred | group chat theme | M4 |
| `disappear:update` | deferred | disappearing-message timer | M4 |
| `saved:update` | deferred | saved messages | M4 |
| `scheduled:update` | deferred | scheduled messages | M4 |
| `scheduled:remove` | deferred | scheduled message sent or removed | M4 |
| `membership:update` | deferred | own roles / membership details | M4 |
| `timeout:update` | deferred | own timeout in a server | M4 |
| `rail:update` | deferred | server rail order and folders | M4 |
| `personalnicks:changed` | deferred | personal nicknames (another device) | M4 |
| `wordfilter:changed` | deferred | own word filter (another device) | M4 |
| `server:wordfilter` | deferred | a server's suggested word list | M4 |
| `notify:update` | deferred | notification preference for a conversation | M6 (notifications) |
| `notify:settings` | deferred | notification settings | M6 |
| `user:activity` | deferred | activity status | M4 |
| `profile:comment` | deferred | profile comments | M4 |
| `updates:new` | deferred | what-is-new posts | M4 |
| `update-notes` | deferred | release notes | M4 |
| `events:update` | deferred | server events (calendar) | M4 |
| `event:starting` | deferred | a server event is starting | M4 |
| `webhooks:update` | deferred | webhooks list (managers) | M4 |
| `bot:interaction` | deferred | bot command interaction | M4 |
| `audit:new` | deferred | audit log entry (managers) | M4 |
| `server:report` | deferred | report in a server (moderators) | M4 |
| `admin:report` | deferred | report (site staff) | M8 (admin) |
| `admin:alert` | deferred | staff alert | M8 |
| `admin:alert-channels` | deferred | staff alert channels | M8 |
| `support:thanks` | deferred | support thank-you | M8 |
| `soundboard:changed` | deferred | soundboard | M5 (voice) |
| `study:changed` | deferred | study rooms | M5 |
| `study:enabled` | deferred | study rooms on/off | M5 |
| `watch:state` | deferred | watch-together state | M5 |
| `reels:invite` | deferred | reels invite | M5 |
| `reels:state` | deferred | reels state | M5 |
| `myreels:changed` | deferred | own reels | M5 |
| `voice:state` | deferred | who is in which voice channel | M5 |
| `voice:peer-joined` | deferred | voice peer joined | M5 |
| `voice:peer-left` | deferred | voice peer left | M5 |
| `voice:signal` | deferred | WebRTC signalling | M5 |
| `voice:perms` | deferred | voice permissions | M5 |
| `voice:moved` | deferred | moved to another voice channel | M5 |
| `voice:kicked` | deferred | removed from voice | M5 |
| `voice:silenced` | deferred | server-muted | M5 |
| `voice:board` | deferred | soundboard play | M5 |
| `call:ring` | deferred | incoming DM call | M5 |
| `call:end` | deferred | call ended | M5 |
| `call:declined` | deferred | call declined | M5 |
| `call:region` | deferred | call media region | M5 |
| `ice:changed` | deferred | TURN/ICE servers changed | M5 |
| `relays:mine` | deferred | own relay servers | M5 |
