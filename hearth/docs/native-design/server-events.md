# Server events: what the native app handles

Every event the server sends over Socket.IO, found by reading `hearth/server/*.js` (each `emit('…')`) and the names
the web client listens for (`socket.on('…')` in `hearth/public/js`). The app's list is
`apps/app/lib/core/sync/events.dart`; `apps/app/test/core/sync_test.dart` fails if this table and that list disagree,
or if an event marked handled is not applied by the reducers (`lib/core/sync/sync.dart` and the per-package
`lib/core/sync/reducers/*.dart`, registered in `registry.dart`).

Status:

- **handled**: a reducer applies it to the local database (or hands it to the account: `keys:state` opens server keys).
- **connection**: not stored on purpose. The connection acts on it (`session:revoked`, `flood`), or it is ephemeral
  state kept in memory (presence, typing, configuration and maintenance flags).
- **deferred**: not handled yet; the milestone column says when (plan §6) and, for M4, which package handles it
  (`M4 LISTS`, `M4 MESSAGES`, `M4 TRUST`; m4-ui-spec.md §8.5). A package changes only the rows labelled with its
  name. Voice and calls are M6, notifications' system part M5, the rest the parity waves P1-P4 or M8 (admin).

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
| `reaction:update` | handled | reactions on a message: stored with it (M4 MESSAGES) |  |
| `disappear:update` | handled | a conversation's disappearing timer: stored, drawn as a timer line (M4 MESSAGES) |  |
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
| `pin:update` | deferred | pinned messages | P1 |
| `thread:update` | deferred | thread counts | M4 MESSAGES |
| `poll:update` | deferred | polls | M4 MESSAGES |
| `message:tags` | deferred | message tags | P4 |
| `message:file-replies` | deferred | replies to a file | P4 |
| `dm:tags` | deferred | DM tags | P4 |
| `dm:file-replies` | deferred | DM replies to a file | P4 |
| `dm:look` | deferred | DM theme | P2 |
| `group:look` | deferred | group chat theme | P2 |
| `saved:update` | deferred | saved messages | P1 |
| `scheduled:update` | deferred | scheduled messages | M4 MESSAGES |
| `scheduled:remove` | deferred | scheduled message sent or removed | M4 MESSAGES |
| `membership:update` | handled | own roles / membership details | M4 LISTS |
| `timeout:update` | handled | own timeout in a server | M4 LISTS |
| `rail:update` | handled | server rail order and folders | M4 LISTS |
| `personalnicks:changed` | deferred | personal nicknames (another device) | P2 |
| `wordfilter:changed` | handled | own word filter (another device): the filter reloads |  |
| `server:wordfilter` | handled | a server's suggested word list: kept in its record |  |
| `notify:update` | handled | notification preference for a conversation | M4 LISTS |
| `notify:settings` | handled | notification settings | M4 LISTS |
| `user:activity` | handled | activity status | M4 LISTS |
| `profile:comment` | deferred | profile comments | P2 |
| `updates:new` | deferred | what-is-new posts | P2 |
| `update-notes` | deferred | release notes | P2 |
| `events:update` | deferred | server events (calendar) | P2 |
| `event:starting` | deferred | a server event is starting | P2 |
| `webhooks:update` | deferred | webhooks list (managers) | P4 |
| `bot:interaction` | deferred | bot command interaction | P4 |
| `audit:new` | deferred | audit log entry (managers) | P2 |
| `server:report` | deferred | report in a server (moderators) | P2 |
| `admin:report` | deferred | report (site staff) | M8 (admin) |
| `admin:alert` | deferred | staff alert | M8 |
| `admin:alert-channels` | deferred | staff alert channels | M8 |
| `support:thanks` | deferred | support thank-you | M8 |
| `soundboard:changed` | deferred | soundboard | P4 |
| `study:changed` | deferred | study rooms | M6 |
| `study:enabled` | deferred | study rooms on/off | M6 |
| `watch:state` | deferred | watch-together state | P4 |
| `reels:invite` | deferred | reels invite | P4 |
| `reels:state` | deferred | reels state | P4 |
| `myreels:changed` | deferred | own reels | P4 |
| `voice:state` | deferred | who is in which voice channel | M6 (calls) |
| `voice:peer-joined` | deferred | voice peer joined | M6 |
| `voice:peer-left` | deferred | voice peer left | M6 |
| `voice:signal` | deferred | WebRTC signalling | M6 |
| `voice:perms` | deferred | voice permissions | M6 |
| `voice:moved` | deferred | moved to another voice channel | M6 |
| `voice:kicked` | deferred | removed from voice | M6 |
| `voice:silenced` | deferred | server-muted | M6 |
| `voice:board` | deferred | soundboard play | M6 |
| `call:ring` | deferred | incoming DM call | M6 |
| `call:end` | deferred | call ended | M6 |
| `call:declined` | deferred | call declined | M6 |
| `call:region` | deferred | call media region | M6 |
| `ice:changed` | deferred | TURN/ICE servers changed | M6 |
| `relays:mine` | deferred | own relay servers | M6 |
