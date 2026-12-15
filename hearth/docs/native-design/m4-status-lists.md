# M4 status: LISTS

What the LISTS package of M4 (spec §2.2, L1-L14) has built in the native app (`hearth/apps/app`), how it is tested,
and what it needs from others.

## Built

| Screen | Where | Notes |
| --- | --- | --- |
| L1 server rail | `lib/features/servers/rail.dart` | Home tile (DM and group pings), inbox tile (not on phones), servers in the account's rail order with unread dot and mention badge, "Add a server". A tap opens the channel last read there, else the first text channel. Folders are shown flat. |
| L2 Home | `lib/features/home/home_page.dart` | Greeting, recent conversations, friends online, your servers, and "Get started" for a new account. Also the server page with no channel open, and the inbox. |
| L3 channel list | `lib/features/channels/channel_list.dart`, `server_menu.dart` | Categories in the server's order (collapsible, kept per device), unread and mention state by notification level, voice rows through `CallHook`. The server menu has Mark as read, Invite people, Notifications and Leave. |
| L4 DM and group list | `lib/features/dms/dm_list.dart`, `new_conversation.dart` | Friends row with the pending count, latest first, stacked avatars for groups, filter field, New message, New group, and Close conversation / Leave group. |
| L5 join by invite | `lib/features/invites/join_dialog.dart` | Link or bare code, a live preview (`GET /invites/:code`), and join through `Account.join`. `InviteLocation` overlay. |
| L6 create server | `lib/features/servers/add_server.dart` | Name only (`POST /servers`), then the new server opens. |
| — invite people | `lib/features/invites/invite_dialog.dart` | Expiry and use limits; the link can be copied. |
| L7 friends | `lib/features/friends/friends_page.dart` | Online, All, Pending (Accept, Ignore, Cancel request), Blocked (Unblock through `ModerationActions`), Add friend; the web's wording. |
| L8 members | `lib/features/members/member_list.dart` | Online and offline groups from live presence, nicknames, owner crown, the held-key badge from `TrustPort.watchHeld`, a filter, and the user menu. A DM's side panel shows the other person's card. |
| L9 profile card | `lib/features/profile/profile_card.dart`, `user_menu.dart` | Presence, custom status, About me, servers in common, Message, friend action, and More (the `UserActionRegistry` items). |
| L10 edit profile | `lib/features/profile/profile_settings.dart` | Settings → My profile: display name, custom status, status, live preview. |
| L11 notification levels | `lib/features/home/notify_settings.dart`, row menus | Kept on the server (`PUT /me/notify/:target`), read at start and after each reconnect (`GET /me/notify`); `notify:update` / `notify:settings` applied. |
| L12 unread and read markers | `lib/core/lists/queries.dart`, `lists_service.dart` | Server counts (`GET /me/unread`, `read:update`) raised by messages stored since the marker; `ListsActions.markRead` clears locally and sends one `POST /me/read` per pause. |
| L13 presence and status | `lib/features/home/user_panel.dart`, `idle_watcher.dart` | Status line over SHELL's user panel; `presence:idle` after ten minutes without input on desktop, or when the app goes to the background. |
| L14 leave and remove | server menu, DM menu, friend menu | Confirmations in the web's words; owners are not offered Leave. |

Registration is `registerLists` in `lib/features/home/register.dart`: rail, sidebar, member panel, main panes, the
Messages and Notifications phone tabs, the user panel, two Settings sections, the `ProfileLocation` and
`InviteLocation` overlays, and `ListsActions`.

## Tests

- `test/lists/logic_test.dart`: notification rules, invite parsing, times, the queries over a database filled by the
  real reducers, `ListsService` requests against a scripted server, and the idle timer.
- `test/lists/screens_test.dart`: each screen inside the real shells (desktop and phone).
- `test/lists/goldens_test.dart`: 77 goldens in `test/lists/goldens/` (desktop, tablet, phone; dark and light;
  1.5× text for the main screens).
- `integration_test/steps/lists.dart`: joins the flow's server by its invite link through the UI against the real
  server.

## Shared files changed

- `lib/core/sync/events.dart` and `server-events.md`: only the rows marked `M4 LISTS` (now handled).

## Requests

For SHELL:

1. Forward `/bootstrap`'s `blocked` list to the `blocked` row kind (`Sync` drops it today), so the Blocked tab and
   relationships are right after sign-in, not only after a block in this session.
2. Multipart (or raw bytes) in `ApiClient`, for avatar and server icon upload (`/me/media/avatar`, server icon), and
   an authenticated image loader for avatars and icons. Until then the lists show initials.
3. The Toaster sits in `MaterialApp.builder`, above the Navigator, so its close button's tooltip finds no Overlay
   and throws when a toast is shown inside `CindrlyApp` (seen from a LISTS widget test). LISTS's success messages
   are shown inline for now; error toasts from `runAction` and "Invite link copied." still go through the Toaster.
4. The phone shell keeps Friends in the Home tab (only conversations are pushed), so LISTS registers the Home tab
   to show Friends there. If SHELL prefers to push Friends as a page, LISTS's Home tab can go back to the default.
5. `intl` (or another date formatter) if localised times are wanted; the lists format times in English.

Open items in LISTS:

- Rail folders are flattened (the order is kept).
- The quick switcher (P1) is a filter field for now.
- Channel mention counts come only from the server (`/me/unread`, `read:update`); local counting covers unread only.
- Templates for new servers are LATER.
- In widget tests, a database write made on the fake clock reaches drift's watchers only with the next real write;
  `test/lists/support.dart` (`settleLists`) and one screen test account for it. The app is not affected.
