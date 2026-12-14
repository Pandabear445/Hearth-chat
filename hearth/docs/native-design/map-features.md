# Cindrly web client: feature map, protocol and browser dependencies (for a native rewrite)

Source of truth: `hearth/public/js/*.js` (40,207 lines, 105 files, no build step), `public/index.html` (123),
`public/sw.js` (121), `public/css/*.css` (4,810), vendored `public/vendor/ml-kem.js` (ML-KEM-768, 1,123) and
`qrcode.js`; `/vendor/argon2.js` (hash-wasm) is served by the server from node_modules. Server:
`server/index.js` (8,226) + 60 modules; 408 `api.*` route registrations found in code (docs/ROUTES.md lists 396 HTTP
+ 26 socket events and is slightly stale). Docs worth reading before any native work: `docs/ARCHITECTURE.md` §2 (auth,
sockets), §4 (crypto), §5 (voice); `docs/ROUTES.md`; `docs/FEATURES.md`; `docs/VOICE.md`;
`docs/ENCRYPTION-RESEARCH.md`. NOTE: ARCHITECTURE.md §4 predates the post-quantum work; `e2ee.js` header (lines 1-33) is
current: DMs are `d3:` (ML-KEM-768 + P-256 hybrid) when both sides published PQ keys, group-key wraps are `w2:` for
members with a PQ key.

Legend: **MVP** = needed for a usable v1 native app; **LATER** = can ship after v1 (or stay web-only); **WEB-ONLY?** =
candidate to never port (admin / niche).

---

## 1. Size of the client by module (lines)

| Area | Files (lines) | Total |
|---|---|---|
| Shell / state / everything glue | app.js 13,215 (sections below) | 13,215 |
| Crypto core | e2ee.js 1,124, secure.js 1,456, binding.js 287, attachments.js 41, files.js 253, media.js 103, video-shrink.js 238 | 3,502 |
| Voice/video | voice.js 1,443, call-diagnostics.js 59, relays.js 149, soundboard.js 392, soundboard-core.js 116, sounds.js 309 | 2,468 |
| Settings / admin | settings.js 2,713, admin.js 1,482, desktop-settings.js 156, keybinds.js 181, appearance.js 409 | 4,941 |
| Messaging extras | features.js 481 (polls, voice msgs, events, reminders), scheduled.js 535, disappear.js 124, usability.js 317, markdown.js 222, linkpreview.js 133, spelling.js 443, wordfilter.js 438, wordfilter-app.js 350, search-query.js 182, emoji.js 49, emoji-upload.js 161, typing.js 58, outside.js 75 | 3,566 |
| Media / panels | media-panel.js 727, photo-notes.js 991, side-view.js 690, chat-look.js 618, viewer-touch.js 227, cropper.js 104 | 3,357 |
| Social / fun | reels.js 95, reels-ui.js 783, reels-import.js 178, my-reels.js 121, share.js 93, social.js 115, social-embed.js 67, watch.js 472, brainrot.js 519, brainrot-games.js 483, activity.js 167 | 3,093 |
| Profiles / community | profile-ui.js 325, page.js 428, personal-names.js 262, presence.js 125, folders.js 362, invite-share.js 93, selfroles.js 133, memberships.js 140, bots.js 315, webhooks.js 96, discord-import.js 417, serveraudit.js 419, updates.js 160 (feeds/trackers), ics.js 122 | 3,377 |
| UI kit / platform glue | ui.js 642, util.js 225, phone-nav.js 162, viewport.js 44, device.js 26, perms.js 78, conn.js 65, api.js 113, captcha.js 68, captcha-worker.js 56, boot-guard.js 68, auto-update.js 54, whatsnew.js 50, limit.js 21, selftest.js 132, android.js 147, android-push.js 94, ios.js 161, ios-push.js 106, download-page.js 62, terms-page.js 6, recall-host.js 286 (+ public/recall/ study app) | 2,666 |

### app.js sections (approx. lines)
composer 1,103 · servers/groups/channels/invites UI 1,006 · realtime (socket + incoming handlers) 974 + incoming events 229 ·
attachments + media viewer 575 · phone layout 532 + DM-profile fold 204 · global search 455 · tablet side panel 447 ·
sending/encrypted upload 375 · auth screen 361 · scroll position 355 · bulk delete 326 · first-run 308 · sidebar 291 +
server sidebar/categories 166 + channel reorder 159 · emoji+GIF pickers 266 · message binding checks 236 · reels/share 280 ·
watch dock 216 · keyboard in lists 215 · message list render 207 + one message 81 · calls UI 205 + ringing 76 · People
browse 202 · disappearing 299 · threads 161 + thread unread 184 + Threads panel 165 · touch message actions 161 · message
actions 139 · updates 145 · user/call panels 138 · jump-to-message 129 · prefs 122 · PWA/push 112 + Android push 46 + iOS
push 70 + web permission ask 61 · call regions 102 · right panel 96 · notification center 86 · boot 82 · previews 80 ·
reporting 75 · profiles/blocking/verify 70 · permissions 70 · server rail 66 · keyboard 63 · unread+levels 58 · Home 52.

**MVP slice of the web client** ≈ 12-14k lines (auth 0.4k, realtime 1.2k, conversation view+render 1.5k, composer+send
1.5k, attachments/viewer 0.6k, e2ee+secure+binding+files 3.1k, voice+calls 1.8k, sidebar/rail/servers basics 1.0k,
unread/notify/push 0.5k, settings basics 0.6k, markdown/emoji 0.5k) — about a third of the client.

---

## 2. Feature inventory by area

Routes are under `/api` unless noted. `:id` = path param. Socket events: `S→C` server-to-client, `C→S` client-to-server.

### 2.1 Account, sign-in, session — MVP
| Feature | Client | REST | Socket | Tag |
|---|---|---|---|---|
| Server picker / instance config | app.js boot; desktop/mobile connect pages | `GET /config` (version, registrationOpen/RequiresCode, termsVersion, maxUploadMb, pushEnabled, apnsEnabled, pushNtfy, features, disappearing choices, gif*, name) | `config:update` | MVP |
| Sign up | app.js auth screen 355-716, e2ee `newKdfSalt`, `deriveKeys`, `createIdentity`, captcha.js | `GET /captcha?purpose=register`, `POST /auth/register` {username, authKey(hex64), publicKey, encPrivateKey, kdfSalt, code?, acceptTos, captcha} → {token, user, encPrivateKey, device}; then `POST /me/sign-key/challenge` + `POST /me/sign-key`, `POST /me/pq-key` | — | MVP |
| Sign in | same | `GET /auth/params?username=` → {kdf:'argon2id', salt} or {kdf:'pbkdf2'}; `GET /captcha?purpose=login`; `POST /auth/login` {username, authKey, captcha, device?, code?/backupCode?} → {token, user, encPrivateKey, device, stepUpTicket?}; errors `captcha`, `captcha_harder`, `maintenance`, `suspended`, 2FA-required codes | — | MVP |
| 2FA at login (TOTP / backup codes) | app.js auth, settings.js codeField | login body carries code | — | MVP (prompt only) |
| PBKDF2 → Argon2id upgrade on login | app.js, e2ee `rewrapPrivateKey` | `POST /me/password` {keepSessions, stepUpTicket 'upgrade'} | — | MVP (old accounts exist) |
| Bootstrap | app.js `loadBootstrap` | `GET /bootstrap` → {iceServers, termsVersion, tosAccepted, mediaToken, me, encSignPrivateKey, e2eeSince, servers[], dms[], relationships[], users{}, voice{}, keyStates{}, blocked[], serverNow, ...} | — | MVP |
| Terms of Service accept | app.js 12419 | `GET /terms`, `POST /terms/accept` | — | MVP |
| Logout | app.js | `POST /auth/logout` | `session:revoked` | MVP |
| Forgot / reset password (email or owner link), recovery key | app.js auth, settings.js, e2ee `recoveryWrapKey`, `resetKeyProof` | `POST /auth/forgot`, `POST /auth/reset/info`, `POST /auth/reset`, `PUT/DELETE /me/recovery` | — | LATER (link to web) |
| Signed-in devices, revoke | settings.js sessionsTab | `GET /me/sessions`, `DELETE /me/sessions/:id`, `POST /me/sessions/revoke-others` (rotates token) | `session:revoked {reason}` | LATER |
| Password/username/email change, 2FA setup, delete account, export | settings.js accountTab/securitySections | `POST /me/password`, `/me/username`, `/me/email(+/verify)`, `/me/2fa/{setup,enable,disable,backup-codes}`, `DELETE /me`, `POST /me/export`, `POST /me/keys/wrapped` (step-up) | `user:update` | LATER (web) |

### 2.2 Navigation: servers, channels, groups, DMs — MVP
| Feature | Client | REST | Socket | Tag |
|---|---|---|---|---|
| Server rail, folders, favorites | app.js 2852, folders.js | `PUT /me/rail` | `rail:update`, `server:add`, `server:remove`, `server:update` | MVP (rail), LATER (folders edit) |
| Channel list w/ categories, permissions | app.js 2918-3375, perms.js | (from bootstrap) | `channel:create/update/delete`, `server:update`, `member:add/remove`, `member:nick` | MVP |
| DM list, open DM | app.js sidebar | `POST /dms` {userId}, `GET /dms/:id/messages` | `dm:update`, `dm:message`, `dm:delete`, `dm:cleared` | MVP |
| Group chats (servers kind='group') | app.js 11124+ | `POST /groups`, `POST /groups/:id/members`, `DELETE /groups/:id/members/:uid`, `POST /groups/:id/owner` | `server:add/update/remove`, `keys:state` | MVP |
| Join via invite / invite link | app.js, invite-share.js; native InviteLinks.java/.swift exist | `GET /invites/:code`, `GET /invites/:code/preview`, `POST /invites/:code/join`; create: `POST /servers/:id/invites`, list `GET /servers/:id/invites`, `DELETE /invites/:code` | `server:add` | MVP (join), LATER (manage) |
| Create server (+ templates) | app.js | `POST /servers`, `GET /server-templates` | `server:add` | MVP (blank), LATER (templates) |
| Discover servers, main server | app.js | `GET /discover/servers`, `POST /discover/servers/:id/join` | — | LATER |
| Leave server | app.js | `POST /servers/:id/leave` | `server:remove` | MVP |
| Friends, requests, blocking | app.js | `POST /friends`, `POST /friends/:id/accept`, `DELETE /friends/:id`, `POST/DELETE /blocks/:id` | `relationship:update` | MVP (basic) |
| Phone layout (tabs, lists, swipe back) | phone-nav.js, app.js 3985 | — | — | n/a (native nav replaces) |
| Restore last place | app.js 2298 | — | — | MVP (trivial natively) |

### 2.3 Messaging core — MVP
| Feature | Client | REST | Socket | Tag |
|---|---|---|---|---|
| History paging | app.js 5081-5680 | `GET /channels/:id/messages?before|after|around&limit`, `GET /dms/:id/messages?...` (same; page may carry `hidden`, `timerEvents`, `lookEvents`) | — | MVP |
| Decrypt + render (markdown, mentions, emoji, edited, replies, legacy/bot posts with `legacy:true`, news embeds) | app.js 5437-5968, secure.js, markdown.js 222, binding.js | — | — | MVP |
| Send channel/group message | app.js `sendTo` 9743+, e2ee `encryptGroup` (`c2:`) | `POST /channels/:id/messages` {ciphertext, epoch, files[urls], mentions[], everyone, replyTo, threadId, nonce, replyFile?} | S→C `message:new` | MVP |
| Send DM | e2ee `encryptDm3` (`d3:`) / `encryptDm` (`d2:`) | `POST /dms/:id/messages` | `dm:message` | MVP |
| Edit / delete | app.js 6799 | `PATCH /messages/:id`, `DELETE /messages/:id`, `PATCH/DELETE /dm-messages/:id` | `message:update`, `message:delete`, `message:delete-bulk`, `dm:update`, `dm:delete` | MVP |
| Replies, jump to message, message links `/#m/<id>` | app.js 6670 | `GET /messages/:id/locate` | — | MVP (reply), LATER (links) |
| Reactions | app.js | `POST /messages/:id/reactions` {emoji} (toggle; same route resolves channel or DM message ids) | `reaction:update` | MVP |
| Typing indicator | typing.js 58 | — | C→S `typing {channelId|dmId}`; S→C `typing` | MVP |
| Unread, mentions, read markers (synced) | app.js 2382-2624, usability.js | `GET /me/unread` → {states}, `POST /me/read`, `POST /servers/:id/read` | `read:update`, `notify:update` | MVP |
| Notification levels / mute / DND / quiet hours | settings.js notificationsTab, usability.js | `GET /me/notify`, `PUT /me/notify/:target`, `PUT /me/notify-settings` | `notify:settings`, `notify:update` | MVP (per-conv level + mute), LATER (quiet hours UI) |
| Drafts | usability.js | — (device-local) | — | MVP (local) |
| Attachments (encrypt, upload, thumbnail, download, viewer) | app.js 6938, 9743; files.js; media.js; video-shrink.js; attachments.js | `POST /upload/encrypted` (multipart, ≤8 MB) → {url:/uploads/ID.bin}; resumable: `POST /uploads`, `GET/PUT /uploads/:id?offset=`, `POST /uploads/:id/complete {sha256}`, `DELETE /uploads/:id`; download `GET /uploads/:file` (NO auth, Range) | — | MVP |
| Link previews (sender-built, inside ciphertext) | linkpreview.js, app.js | `POST /link-previews` | — | LATER (render received ones = MVP-lite) |
| Emoji picker, custom server emoji | app.js 10118, emoji.js, emoji-upload.js | `POST /servers/:id/emojis`, `PATCH/DELETE /emojis/:id`, `/servers/:id/emojis/from-giphy` | `server:update` | MVP (unicode + render custom), LATER (upload) |
| GIF picker | app.js | `GET /gifs`, `GET /gifs/categories`, `GET /gifs/library`, `POST /gifs/used`; images via `/media/gif/<hash>?u=&t=<mediaToken>` | — | LATER |
| Pins | app.js | `POST/DELETE /messages/:id/pin`, `GET /channels/:id/pins`, `GET /dms/:id/pins`, `GET /channels/:id/pins/log` | `pin:update` | LATER |
| Threads + Threads panel + thread unread | app.js 7771, 8475 | `GET /messages/:id/thread`, `GET /channels/:id/threads` | `thread:update` | LATER (render "thread" badge in v1) |
| Polls | features.js (payload `p`) | `GET /polls/:id`, `POST /polls/:id/vote`, `POST /polls/:id/close` | `poll:update` | LATER (show read-only in v1) |
| Voice messages | features.js | upload as attachment | — | LATER |
| Disappearing messages | app.js 1770-2069, disappear.js | `GET/PUT /dms/:id/disappearing`, channel equivalent (`server/disappear.js`), payload `x` | `disappear:update` | MVP must at least HONOR (hide at `expiresAt` using `serverNow`); LATER to set |
| Scheduled messages (Send later) | scheduled.js 535 | `POST /channels/:id/scheduled-messages`, `/dms/:id/scheduled-messages`, `GET/PATCH/DELETE /scheduled-messages/:id`, `POST /scheduled-messages/:id/send` | `scheduled:update`, `scheduled:remove` | LATER |
| Search (server metadata, decrypt+match on device) | app.js 10384, search-query.js | `GET /search/messages?scope&from&before&after&cursor&limit` | — | LATER |
| Saved messages (bookmarks, vault-sealed notes) | app.js, usability.js | `GET /me/saved`, `PUT/DELETE /me/saved/:id` | `saved:update` | LATER |
| Bulk delete | app.js 5968 | `POST /channels/:id/messages/bulk-delete` | `message:delete-bulk` | LATER |
| Forward | app.js 6830 | re-encrypt + send | — | LATER |
| Word filter | wordfilter.js, wordfilter-app.js | `GET/PUT /me/word-filter`, `PUT /servers/:id/word-filter` | `wordfilter:changed`, `server:wordfilter` | LATER (but servers may expect filtered display) |
| Spelling | spelling.js | — | — | n/a (OS spellcheck) |
| Photos & videos panel, photo comments, tags | media-panel.js, photo-notes.js | `GET /dms/:id/media`, `/channels/:id/media`, `GET …/comments`, `POST/DELETE …/tags`, `GET …/tags` | `message:tags`, `dm:tags`, `message:file-replies`, `dm:file-replies` | LATER |
| Chat backgrounds | chat-look.js | `PUT/DELETE /dms/:id/look`, `/groups/:id/look` | `dm:look`, `group:look` | LATER |
| Pin to side | side-view.js | — | — | LATER |
| Clear DM for both | app.js | `POST /dms/:id/clear` | `dm:cleared` | LATER |
| Report message/user | app.js 12436 | `POST /reports` | — | MVP-lite (store policy requires report/block for UGC apps on iOS/Android) |

### 2.4 Encryption / key management — MVP (all of it, it gates reading anything)
| Feature | Client | REST | Socket | Tag |
|---|---|---|---|---|
| Unlock identity/sign/PQ keys at login | e2ee `unwrapIdentity`, `unwrapSigningKey`, PQ seed in envelope | from login + bootstrap `encSignPrivateKey` | — | MVP |
| Prove own keys (anti server key swap) | secure.js `proveOwnKeys`, `cleanKeys`, `canonicalKey` | — | — | MVP |
| Group keys per server epoch (apply, unwrap w1/w2, verify wrapper signature + key_check) | secure.js `applyState` | `GET /servers/:id/keys`, `POST /servers/:id/keys/self` | `keys:state` | MVP |
| Rotate / share keys (client generates new epoch on leave/kick) | secure.js `rotate`, `share` | `POST /servers/:id/keys/rotate`, `/share`, `/bad` | `keys:state` | MVP (otherwise channels stall at 409 when no web client is online) |
| Key pinning (TOFU), safety numbers, verify | secure.js `checkPin/acceptPin`; app.js 10852 | `POST /users/:id/keys/verify`, `GET /users/:id`, `GET /me/verifiers`, `GET /users/:id/pq-key`, `POST /users/pq-keys` | `user:update` | MVP (pinning + warning), LATER (safety-number UI) |
| Held members after reset | secure.js `heldBack/isHeld` | — | `keys:state` | MVP |
| Message binding checks (`u,r,th,ts,v`) | binding.js, app.js 5444 | — | — | MVP (write fields), LATER (flag UI) |
| Vault (`x1:`) for saved notes, drafts, filter, soundboard, Recall | e2ee `vaultKey/sealVault` | various | — | LATER |

### 2.5 Voice / video / screen share — MVP (1:1 + voice channels), extras LATER
| Feature | Client | REST | Socket | Tag |
|---|---|---|---|---|
| Join voice channel / DM call (mesh WebRTC, 4 fixed transceivers mic/cam/screen/screen-audio + optional soundboard lane) | voice.js 1,443 | `GET /ice` (TURN creds, 60/h), `GET /config` STUN | C→S `voice:join` (ack: peers, canSpeak, serverMuted, silenced, region, regionVersion, grace, board), `voice:signal {to, data}` (≤64 KB; SDP signed with ECDSA over `hearth-voice|room|from|to|type|sdp`), `voice:update {muted, deafened, video, screen}`, `voice:leave`; S→C `voice:state`, `voice:peer-joined`, `voice:peer-left`, `voice:signal`, `voice:perms`, `voice:silenced`, `voice:moved`, `voice:kicked`, `ice:changed`, `call:region` | MVP |
| Ringing DM calls | app.js 12932 | push (tag `call:`) | S→C `call:ring`, `call:end`, `call:declined`; C→S `call:decline` | MVP |
| Camera video | voice.js | — | `voice:update` | MVP |
| Screen share | voice.js, desktop picker.html | — | — | MVP on desktop, LATER on mobile |
| Call state machine, ICE restarts, rejoin grace | voice.js `TRANSITIONS`, `PEER_RECOVERY`, `REJOIN` | — | — | MVP |
| Call regions, member relays | app.js 2196, relays.js | `POST /calls/region`, `GET/POST /me/relays…` | `call:region`, `relays:mine` | LATER (honor ICE list = MVP) |
| Voice moderation | app.js | `POST /servers/:id/voice/:uid/{disconnect,move,mute}`, `DELETE …/mute` | `voice:moved/kicked/perms` | LATER |
| Soundboard | soundboard.js, soundboard-core.js | `/me/soundboard…` | C→S `voice:board`, S→C `voice:board`, `soundboard:changed` | LATER |
| Watch together | watch.js, app.js 12716 | — | C→S `watch:start/control/next/remove/stop/ready/side`; S→C `watch:state` | LATER |
| Voice channel chat | app.js 2144 | channel messages | — | LATER |
| Push-to-talk, global hotkeys, noise settings, device pickers | settings.js voiceTab, keybinds.js, desktop/hotkeys.js | — | — | MVP (mute/deafen + device pick), LATER (PTT) |
| Call diagnostics | call-diagnostics.js | — | — | LATER |

### 2.6 Notifications — MVP
| Feature | Client | REST | Socket | Tag |
|---|---|---|---|---|
| In-app notifications while running (sound, badge, banner; claimOnce across tabs) | app.js, usability.js, sounds.js | — | `message:new`, `dm:message`, `call:ring`, `event:starting`, `admin:alert` | MVP |
| Push while closed | sw.js, app.js 12130-12419, android-push.js, ios-push.js | `GET /push/key` (VAPID), `POST /push/subscribe` {endpoint, keys{p256dh,auth}} or {type:'apns', token, environment, keys}, `POST /push/unsubscribe` | — | MVP on mobile (iOS: APNs w/ RFC 8291 `enc` payload decrypted in NotificationService extension; Android: UnifiedPush/ntfy endpoint = Web Push format, no FCM). Desktop: socket while running (tray), no push when quit. |
| Notification center (device-local inbox) | app.js 2624 | — | — | LATER |
| Event reminders | features.js | — | `event:starting` | LATER |

### 2.7 Profiles, presence, social — mostly LATER
| Feature | Client | REST | Socket | Tag |
|---|---|---|---|---|
| Presence + status + custom status | presence.js, settings | `PATCH /me/status`, `PUT /me/custom-status`; C→S `presence:idle {idle}` | `user:presence` (batched list), `user:update` | MVP (show + set status), auto-away via OS idle = LATER |
| Profile card / edit avatar/name | profile-ui.js, settings profileTab | `GET /users/:id`, `PATCH /me/profile`, media upload routes (`/me/media/:kind`) | `user:update` | MVP (view, set name/avatar), LATER (rest) |
| Profile pages (MySpace-like), comments, song | page.js | `GET /users/:id/page`, `PUT /me/page`, `POST /users/:id/comments`, `DELETE /profile-comments/:id` | `profile:comment` | LATER |
| People browse | app.js 10922 | `GET /people` | — | LATER |
| Personal nicknames / server nicknames | personal-names.js, app.js | `GET /me/personal-nicknames`…, `PUT/DELETE /servers/:id/members/:uid/nickname` | `personalnicks:changed`, `member:nick` | MVP (display server nicks), LATER (edit) |
| Activity (games/music) | activity.js, desktop/detect.js | `PUT /me/activity`, `GET /games/search`, `GET/PATCH /me/activity-settings` | `user:activity` | LATER |
| Supporter / Ko-fi / Stripe | — | `/me/support`, `/pay/*` | `support:thanks` | WEB-ONLY? (store payment rules) |
| Memberships (paid roles, Stripe Connect) | memberships.js | `/servers/:id/memberships…` | `membership:update` | WEB-ONLY (Apple/Google IAP rules) |

### 2.8 Server management & moderation — LATER (web is acceptable for v1)
Roles & overrides (`POST /servers/:id/roles`, `PATCH/DELETE /roles/:id`, `/roles/order`, `PUT /channels/:id/overrides`,
`PUT /servers/:id/members/:uid/roles`), channel CRUD + reorder (`POST /servers/:id/channels`, `PATCH/DELETE /channels/:id`,
`/channel-order`, `/categories/rename`), kick/ban/timeout (`DELETE /servers/:id/members/:uid`, `POST/DELETE
/servers/:id/bans…`, `POST/DELETE …/timeout`), self-roles (selfroles.js), server settings/theme/banner, server audit log
& moderator report inbox (serveraudit.js; `audit:watch` C→S, `audit:new`, `server:report`), events
(`/servers/:id/events`, `/events/:id/rsvp`; `events:update`), feeds/news bot (`/servers/:id/feeds`), trackers
(updates.js `/me/trackers…`), bots & slash commands (bots.js; `bot:interaction`), incoming webhooks (webhooks.js;
`webhooks:update`), Discord import (discord-import.js), join-history setting, hide history, transfer ownership.
Exception: **anything that causes a key rotation must still be handled by the native client's key manager (MVP).**

### 2.9 Instance admin — WEB-ONLY candidate
admin.js 1,482 lines, ~90 `/admin/*` routes (users, reports, regions/relays, backups, mail, money, storage, alerts,
maintenance, announcement, terms, staff, registration/captcha toggles, IP bans, log verify, update notes). Socket:
`admin:alert`, `admin:alert-channels`, `admin:report`, `server:maintenance`, `server:restarting`, `updates:new`,
`update-notes`. Keep in the web UI (open in the system browser from the app).

### 2.10 Fun / media extras — LATER
Reels tab & scroll-together (reels*.js, socket `reels:join/leave/start/go/control/ready/follow/mode/brainrot/stop`,
S→C `reels:state`, `reels:invite`), My Reels (`/me/reels`, `myreels:changed`), Brainrot mode, TikTok/Instagram embeds
(`POST /social/resolve`), share target (share.js; native share extensions exist in ios-native/ShareExtension and
ShareLinks.java), Recall study app (public/recall/ in a sandboxed iframe; `/me/study…`, `study:changed`,
`study:enabled`), appearance themes/backgrounds (appearance.js; IndexedDB `hearth-ui`), ICS export, "What's new".

---

## 3. REST auth model (what a native client must implement)

1. **Instance URL** chosen by the user (self-hosted; may use a **self-signed cert** — `loadTls` makes one when `SSL_CERT`
   unset). Existing shells do TOFU fingerprint prompts (`MainActivity.java`, `HearthKit/CertPin.swift`): reuse that
   logic. Plain `http` only allowed from private/loopback addresses (`directGuard`, 403 otherwise).
2. `GET /api/config` (public).
3. **KDF**: `GET /auth/params?username=` → Argon2id (m=64 MiB, t=3, p=1, 32-byte output; salt base64 16 bytes) over
   password (see `e2ee.js deriveKeys` lines 125-160 for exact input encoding) → HKDF-SHA256(zero salt 32 bytes,
   info `hearth-auth-v2`) = `authKey` (sent as 64 hex), `hearth-wrap-v2` = `wrapKey` (AES-GCM, never sent). Legacy:
   PBKDF2-SHA256 310k iterations, salts `hearth-auth:<user>` / `hearth-wrap:<user>`; upgrade on login. Unknown usernames
   get a deterministic fake salt (no enumeration).
4. **Captcha = proof of work** (`GET /captcha?purpose=login|register` → {required, salt(32 hex), difficulty(18..24
   bits), expires, purpose, sig}). Find integer nonce so that SHA-256(`"<salt>:<nonce>"`, nonce as decimal ASCII) has ≥
   `difficulty` leading zero bits; send {salt, difficulty, expires, sig, nonce} as `captcha` in the login/register body.
   One-use, expiry checked, `captcha_harder` (400) means fetch a new harder one. 2^18-2^24 SHA-256s: trivial natively
   (ms to ~1 s on a phone with native SHA-256). Admin can turn it off (`required:false`). Per-network fail tracking raises
   difficulty.
   Password is NFKC-normalized before Argon2id (hashLength 32); master → HKDF key → authKey bits / wrapKey.
5. **Session token**: 32 random bytes as 64 hex, returned once by login/register/reset; sent as
   `Authorization: Bearer <token>`; no cookies. Expiry 365 days, idle 60 days. Store in Keychain / Android Keystore-backed
   storage / Windows DPAPI (Credential Manager) / macOS Keychain — NOT a plaintext file.
6. **Device note** (`device` field, `<n>.<sig>`): returned at login, send back on next login so the account's own device
   gets its own rate-limit bucket. Persist it.
7. **Token rotation**: `POST /me/password`, `/me/2fa/enable`, `/me/sessions/revoke-others` return a new `{token}`;
   sockets on the old one get `session:revoked {reason:'token_rotated'}`. Native: single process, so just swap and
   reconnect.
8. **Step-up** (`stepUp`): sensitive routes need `authKey` (re-derived from password) + fresh TOTP code, or a one-use
   `stepUpTicket`. Errors carry `code`, `codeUsed`.
9. **Media token** (from `/bootstrap`): signed over the session; required as `?t=` for proxied GIFs/images
   (`/media/gif`, news/avatar proxy links are pre-signed by the server). `/uploads/<id>.bin` needs no auth (content is
   ciphertext).
10. Rate limits are server-side, fixed-window, in memory: login 20/10 min/network, messages 30/10 s/user, `GET /ice`
    60/h, socket 40-event bucket. Errors: JSON `{error, code}`, 429 with `Retry-After`. Gzip on JSON ≥4 KB.
11. Maintenance → 503 `maintenance`; suspended → 403; ip-banned → 403 `ip_banned`.

## 4. Realtime protocol (Socket.IO 4.8, server `socket.io@^4.8.4`)

- Endpoint: same origin, path `/socket.io/`, transports `['websocket','polling']` (native: websocket only is fine).
  Engine.IO v4. Server opts: `pingInterval` 10 s, `pingTimeout` 8 s, `maxHttpBufferSize` 256 KB.
- **Auth**: handshake `auth: { token }` (Socket.IO v4 auth payload, NOT a query string). Middleware runs `sessionFor`;
  failures surface as `connect_error` with message `unauthorized`, `maintenance`, `too_many_connections`,
  `rate_limited`. Limits: 30 sockets/user, 60 handshakes/min/user.
- **Rooms** joined automatically: `user:<uid>`, `server:<sid>` for each membership, `admins` for staff. No client
  subscribe calls; private channels are filtered server-side.
- **Client→server events** (27, all ack `{ok:true}` or `{error}` via `guard`): `typing`, `presence:idle`,
  `audit:watch`, `voice:join`, `voice:signal`, `voice:update`, `voice:leave`, `voice:board`, `call:decline`,
  `watch:start|control|next|remove|stop|ready|side`, `reels:join|leave|start|go|control|ready|follow|mode|brainrot|stop`.
  Everything else (sending, editing, reacting, reading) is REST; the server echoes results as events.
- **Server→client events used by the web app** (~75): `message:new|update|delete|delete-bulk|tags|file-replies`,
  `dm:message|update|delete|cleared|look|tags|file-replies`, `reaction:update`, `poll:update`, `pin:update`,
  `thread:update`, `typing`, `read:update`, `saved:update`, `notify:update|settings`, `timeout:update`,
  `disappear:update`, `scheduled:update|remove`, `keys:state`, `server:add|update|remove|wordfilter|report|maintenance|restarting`,
  `channel:create|update|delete`, `member:add|remove|nick`, `membership:update`, `group:look`, `user:update|presence|activity`,
  `relationship:update`, `rail:update`, `profile:comment`, `personalnicks:changed`, `wordfilter:changed`,
  `soundboard:changed`, `study:changed|enabled`, `myreels:changed`, `events:update`, `event:starting`,
  `voice:state|peer-joined|peer-left|signal|perms|silenced|moved|kicked|board`, `call:ring|end|declined|region`,
  `ice:changed`, `relays:mine`, `watch:state`, `reels:state|invite`, `webhooks:update`, `bot:interaction`,
  `config:update`, `updates:new`, `update-notes`, `support:thanks`, `audit:new`, `admin:alert|alert-channels|report`,
  `session:revoked`, `flood`.
  MVP subset (~35): messages/dm/reaction/typing/read/notify/keys/server/channel/member/user/relationship/voice/call/ice/
  disappear/session:revoked/flood/config:update.
- **Flood control**: per-socket 40 events (+10/s), per-user 120 (+30/s), `voice:signal` 200 (+50/s); >50 strikes →
  `flood` then disconnect.
- **Reconnect rules** (`conn.js`): only `session:revoked` (non-rotation) or `connect_error 'unauthorized'` = signed out.
  `io server disconnect` → client must reconnect manually (2 s, 10 s after `flood`). Other disconnects auto-reconnect.
  After every (re)connect the app **re-fetches `/bootstrap`** (no event replay / no sequence numbers): missed events are
  recovered by re-reading state + history. `keys:state` only goes to online members; offline ones read it from bootstrap.
- Presence: new socket counts as "in use"; send `presence:idle {idle:true/false}` from OS idle detection.
- Voice grace: a dropped socket in a call keeps its place for a grace window; rejoin with `voice:join` (REJOIN backoff
  500 ms→10 s, 8 tries, 60 s deadline).
- Native libs: socket.io-client-swift 16.x (supports v4 + auth payload), socket.io-client-java 2.x (Android/JVM),
  socket.io-client for Dart/C#/Rust exist; or implement Engine.IO v4 framing over a plain WebSocket (~300 lines).

## 5. E2EE wire formats (interop checklist; full detail in e2ee.js/secure.js)

| Item | Format | Primitives |
|---|---|---|
| Password | Argon2id 64 MiB/3/1 → HKDF → authKey/wrapKey | Argon2id, HKDF-SHA256 |
| Identity key | ECDH P-256, 91-byte SPKI base64 (`canonicalKey`), private PKCS#8 AES-GCM under wrapKey (envelope also holds 64-byte ML-KEM seed) | P-256, AES-256-GCM |
| Signing key | ECDSA P-256 (raw r‖s via WebCrypto — IEEE P1363, NOT DER), private sealed with HKDF(ECDH(id,id)) "self key" | ECDSA SHA-256 |
| PQ key | ML-KEM-768 (FIPS 203) from 64-byte seed; public half signed by signing key (`signPqKey`) | ML-KEM-768 |
| Channel msg | `c2:<epoch>:<salt>:<iv>:<ct>:<sig>`; key HKDF(groupKey, salt, `hearth-msg-v2|channelId`); AAD `hearth-c2|channelId|epoch|authorId`; padded | AES-GCM, ECDSA |
| DM msg | `d3:` hybrid (per-message key wrapped for both parties with ML-KEM + ECDH eph + ECDH static, `hybridKey`), else `d2:<salt>:<iv>:<ct>` HKDF(ECDH(me,peer)…`hearth-dm-v2|dmId`); legacy v1 | |
| Group key wrap | `w1:` ECIES P-256, `w2:` hybrid ML-KEM; context `hearth-gk|server|epoch|recipient|wrapper`, signed by wrapper; `key_check` | |
| File | random AES-256-GCM key per file/thumbnail, blob = iv‖ct, key in payload `f[].k` | |
| Payload JSON | `{t, f:[{url,k,n,type,size,w?,h?,th:{url,k}}], p?, l?, x?, u, r, th, ts, v, sch?}` (binding fields from binding.js) | |
| Tags / looks / vault | `tc1:`/`td1:`, `lkc1:`/`lkd1:` (528 bytes fixed), `x1:` | LATER |
| Voice | SDP signed ECDSA over `hearth-voice|room|from|to|type|sdp`; media DTLS-SRTP only (no SFrame / insertable streams) | |

Base64 here is standard padded base64 (`b64`), not base64url, except where noted (binding `u`). Test vectors can be
generated by running e2ee.js under Node (test/crypto.test.js, test/pq-crypto.test.js already do; `@noble/post-quantum`
0.7.1 is a devDependency). ios-native/HearthKit already has a Node-vector harness (`scripts/node-vector.js`).

## 6. Browser-specific dependencies a native client must replace

| Web dependency | Where | Native replacement |
|---|---|---|
| WebCrypto (P-256 ECDH/ECDSA, AES-GCM, HKDF, SHA, PBKDF2) | e2ee.js | CryptoKit (Apple), Java/BouncyCastle/Tink (Android), CNG or BouncyCastle (Windows); or one Rust crate (`p256`, `aes-gcm`, `hkdf`) via UniFFI — beware ECDSA sig encoding (P1363 r‖s) and SPKI/PKCS#8 formats |
| Argon2id via WASM (hash-wasm served at `/vendor/argon2.js`) | e2ee.js 106-133 | libargon2 / `argon2` Rust crate (64 MiB is fine on phones) |
| ML-KEM-768 (`public/vendor/ml-kem.js`, noble) | e2ee.js | Rust `ml-kem` crate, liboqs, BouncyCastle 1.79+, CryptoKit (iOS 26+/macOS 26 only) — must match noble's seed→keypair derivation (64-byte d‖z seed) |
| IndexedDB `hearth/keys` (non-extractable unwrapped identity key) | e2ee.js 1087 | Keychain / Android Keystore-wrapped file / DPAPI |
| IndexedDB `hearth-ui` (backgrounds, own sounds) | appearance.js, sounds.js | app files dir |
| localStorage (176 refs; token, key pins `checkPin`, `hearth.accounts` proven keys, `hearth.dmpeers.*`, `hearth.msgv.*`, prefs, drafts, notify, audio, side-view) | everywhere | SQLite/DataStore/UserDefaults; **key pins & proven-key records are security state: store integrity-protected** |
| Web Locks + `storage` event (`claimOnce`, multi-tab token sync) | usability.js, api.js | not needed (single process) |
| Service worker (offline shell, cache, push, notificationclick) | sw.js | not needed for shell (code is bundled); push → APNs + Notification Service Extension (iOS, exists in ios-native), UnifiedPush/ntfy distributor service (Android, exists in mobile/native as Java), desktop: background tray process holding the socket |
| Web Push / VAPID subscription (RFC 8291 aes128gcm) | app.js 12130+ | iOS: `{type:'apns', token, environment, keys}`; Android: UnifiedPush endpoint + P-256/auth keys, decrypt RFC 8291 in-app (HearthPushService.java / WebPushDecrypt.swift already do) |
| Notification API | app.js, usability.js | UNUserNotificationCenter, NotificationManager channels (`messages`, `calls`, `activity`, `ongoing_call` already defined), Windows toast (AppUserModelID), macOS UN |
| Call ringing UI | app.js ringing | CallKit + PushKit (iOS VoIP push needs a server change: APNs voip topic not implemented), Android ConnectionService / full-screen intent + `CallService` foreground service |
| WebRTC (RTCPeerConnection, getUserMedia, getDisplayMedia, replaceTrack, transceivers, stats) | voice.js | libwebrtc (Google WebRTC iOS/Android SDKs, `flutter_webrtc`, `react-native-webrtc`, or LiveKit's webrtc builds); screen capture: ReplayKit broadcast extension (iOS), MediaProjection (Android), ScreenCaptureKit (macOS), Windows Graphics Capture. Must keep the exact 4(+1)-transceiver order and SDP signing |
| AudioContext (speaking detection, soundboard mixing, sounds) | voice.js, soundboard.js, sounds.js | AVAudioEngine / Oboe / WASAPI, or WebRTC audio level stats |
| Web Worker (captcha PoW) | captcha.js, captcha-worker.js | background thread + native SHA-256 |
| `<canvas>` image resize/thumbnail/WebP, MediaRecorder video shrink | media.js, video-shrink.js | ImageIO/Bitmap/WIC; AVAssetExportSession/MediaCodec; also strip EXIF/GPS (web does by re-encoding) |
| File/XHR upload progress, Range downloads, blob URLs, decrypted-file cache | files.js, api.js | URLSession/OkHttp with streaming encrypt; disk cache of ciphertext or decrypted files (encrypt at rest!) |
| Clipboard, navigator.share, file pickers, drag/drop | various | platform APIs |
| CSP-sandboxed iframe (Recall), TikTok/Instagram/YouTube iframes (watch, reels, social-embed) | recall-host.js, watch.js, social-embed.js | these genuinely need a WebView (isolated) — LATER |
| PWA install, auto-update reload (auto-update.js, updates logic) | app.js 13008 | store updates; desktop: existing signed-update flow (desktop/update-verify.js, Ed25519 `latest*.yml.sig`) can be reused |
| Desktop bridge `window.hearthDesktop` (idle seconds, hotkeys/PTT, game detect, screen picker, badge, tray) | desktop/*.js, desktop-settings.js | native equivalents |
| Android/iOS bridges `HearthAndroid`, iOS bridge (android.js, ios.js, android-push.js, ios-push.js) | | disappear; their native halves (Java/Swift) are partly reusable |
| CSS layout (4,810 lines), themes, appearance | public/css | native UI toolkit |
| Spellcheck (spelling.js) | | OS spellcheck |

## 7. Risks and gotchas

1. **Protocol coverage is the hard part, not the UI.** The crypto/key manager (e2ee.js + secure.js + binding.js ≈ 2.9k
   dense lines) encodes many security invariants (wrapper signature checks, key_check, never-lower epoch, held members,
   own-key proofs, DM peer pinning, canonical key spelling, PQ seed only from envelope). A native port that skips them
   is a security regression relative to web. Needs byte-exact cross-tests against the JS (run e2ee.js under Node).
2. **Key rotation duty**: the server cannot rotate group keys; a client must (`needs_rotation` after leave/kick). If
   native clients don't implement `rotate`/`share`, channels become unsendable (409) until a web client appears.
3. **PQ is mandatory for reading**: once both DM sides have PQ keys, DMs are `d3:`; group wraps to PQ members are `w2:`.
   Native needs ML-KEM-768 compatible with noble's seed-based keygen from day one; signatures/ECDSA must use r‖s.
4. **Two codebases drift**: every new web feature (the server ships features weekly: schema v23, payload fields added in
   1.29) must be mirrored or degrade gracefully. Unknown payload fields must be preserved on edit/forward.
5. **No event replay**: correctness after reconnect relies on re-bootstrap + history refetch; mobile apps reconnect
   constantly (background/foreground) → bootstrap cost (`/bootstrap` returns everything incl. all servers' members and
   users; heavy on big instances).
6. **Background limits**: iOS kills sockets in background; notifications must come via APNs (server support exists, but
   needs the operator's APNs key + the publisher's bundle ID `app.hearth.mobile`, i.e. only official builds get push on
   self-hosted servers). VoIP/CallKit ringing needs PushKit → server work (not present).
7. **Self-hosted TLS**: self-signed certs and arbitrary hosts → TOFU pinning UI on every platform; ATS on iOS requires
   exceptions or pinning via URLSession delegate.
8. **WebRTC mesh**: native libwebrtc SDP must interoperate with browsers (same transceiver order, unified plan, Opus,
   VP8/H264); screen share on iOS needs a broadcast upload extension (separate process, 50 MB memory cap).
9. **Store policy**: UGC moderation (report/block) required on iOS/Android; paid memberships/supporter via Stripe
   conflict with IAP rules → hide those in store builds.
10. **No Mac for dev**: iOS/macOS builds only via GitHub Actions macOS runners; signing/notarization secrets in CI;
    debugging native iOS without a device/simulator is slow. Strongly favors a shared core (Rust via UniFFI, or Kotlin
    Multiplatform, or Flutter/Dart) testable on Linux.
11. **Message rendering parity**: markdown.js (Discord-like: line formatting, #channel links, mentions, custom emoji,
    spoilers), word-filter folding rules, link-preview validation (`cleanLinks`), attachment URL filter
    (`attachments.js`: only `/uploads/<name>` on this server) — security-relevant checks must be ported, not just
    rendering.
12. Disappearing messages must be honored by the native client (hide at `expiresAt` per `serverNow` clock offset);
    failing that leaks content users expect gone.

## 8. Size estimates (native rewrite)

- Web MVP slice to port: ~12-14k lines of JS logic + the relevant share of 4.8k CSS.
- Shared core (protocol + crypto + key manager + REST/socket clients + local store + sync), written once
  (Rust/Kotlin/Dart): **~10-15k lines** plus ~3-5k lines of cross-tests against JS vectors.
- UI per platform for MVP: **~12-20k lines** each if fully native (SwiftUI for iOS+macOS shared ~70%, Jetpack Compose
  for Android, WinUI/C# or Compose Desktop for Windows). With one cross-platform UI toolkit (Flutter or Compose
  Multiplatform) ~15-25k lines total for all four.
- Calls (WebRTC wrapper, CallKit/ConnectionService, screen share extensions) ~4-6k per platform family.
- Full feature parity (everything in §2 incl. LATER, excluding admin): roughly 2.5-3x the MVP effort; admin
  (~1.5k web lines + 90 routes) is better left to the web UI.
- Reusable today: iOS `HearthKit` Swift package (WebPushDecrypt RFC 8291, PushPayload/Policy, CertPin, InviteLinks,
  ShareLinks, DeviceKeys) + NotificationService + ShareExtension; Android Java `HearthPushService`, `HearthPush`
  (UnifiedPush), `HearthNotifications`, `PushPolicy/PushPayload`, `CallService`, `InviteLinks`, `ShareLinks`; desktop
  signed-update verification (`update-verify.js`, Ed25519).
