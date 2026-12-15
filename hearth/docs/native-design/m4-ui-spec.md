# M4: the chat UI (specification)

Status: specification for milestone M4, 2026-12-15. SHELL is built (NATIVE-APPS-PLAN.md §6); LISTS, MESSAGES and TRUST are not.
Inputs: `docs/NATIVE-APPS-PLAN.md` (§2 layout, §3 MVP, §6 M2/M3 status and open items, §11 decisions),
`docs/native-design/*.md`, `apps/README.md`, the app's `lib/core` as M3 left it, and the web client as it runs today
(`public/index.html`, `public/css/*.css`, `public/js/app.js` and its modules). Screenshots of the web client were
taken from a local server (`test/e2e/harness.mjs`) at 1400×900, 1000×760 and a 390×844 phone to check the layout
rules below; they are not committed.

M4's exit criteria (plan §6): every MVP screen has golden tests on Linux, plus safety numbers and the TOFU warning;
the owner uses the Linux or Windows build daily against the real server; an internal Android build is on the owner's
phone. Budget 22–30 agent-days.

Contents:

1. [Rules that hold for every package](#1-rules-that-hold-for-every-package)
2. [Screen inventory](#2-screen-inventory)
3. [Layout per form factor](#3-layout-per-form-factor)
4. [Theme, typography, spacing](#4-theme-typography-spacing)
5. [State architecture](#5-state-architecture)
6. [Markdown and link safety: cindrly-render](#6-markdown-and-link-safety-cindrly-render)
7. [Tests: goldens, widgets, the flow against a real server](#7-tests)
8. [Packages and file ownership](#8-packages-and-file-ownership)
9. [Hooks for M5 (push) and M6 (calls)](#9-hooks-for-m5-and-m6)
10. [Order of work and exit checklist](#10-order-of-work-and-exit-checklist)

---

## 1. Rules that hold for every package

1. **No WebView** anywhere in the app UI. Links open in the system browser (url_launcher, `LaunchMode.externalApplication`)
   after the rules in §6.4.
2. **Every crypto and trust decision is made by the Rust core.** The UI shows what `cindrly-keys` (through
   `KeyStore`) and `cindrly-crypto` decide; it never compares keys, picks a format, decides that a key change is fine
   or works out safety numbers itself. Every filter that protects the reader (markdown, links, attachment URLs, link
   previews, disappearing deadlines, the word filter) is Rust too (§6).
3. **The app never guesses at a format it does not know.** An unknown ciphertext prefix shows the "needs a newer app"
   placeholder (§2.4); a message that fails to open shows the "could not be decrypted" row. Neither falls back to
   anything.
4. **Secrets are never logged**, shown in error text, put in a crash report or kept in widget state longer than the
   call that needs them. Passwords live in a `TextEditingController` that is cleared when the dialog closes; derived
   keys stay inside `Account` calls (M3 rule: "password keys are derived for each step-up or 2FA change").
5. **The web client and the server are not changed.** Behaviour and wording follow the web client unless this spec
   says otherwise; where the app differs, it says why.
6. **Exact versions.** Every new package is pinned exactly in `pubspec.yaml` and `pubspec.lock`; every new crate in
   `Cargo.lock`. Only package SHELL adds dependencies (§8.2).
7. **Platform code stays thin** (plan §1 design rule): what can live in Dart or Rust does, so it is tested on Linux.
8. **Accessibility from the start:** every control has a `Semantics` label (the web client's `aria-label` text is the
   default), targets are at least 40 logical px on touch and 44 on phones (as `ux-layout.css`), text scales with the
   system setting up to 200% without clipping in the golden at 1.5×, and focus order follows the visual order.
   Keyboard: everything reachable with Tab, Enter and Escape on desktop. The full pass is M7.
9. **Wording**: plain sentences, the web client's own strings where one exists (copy them, do not paraphrase), sentence
   case, no exclamation marks in errors.

---

## 2. Screen inventory

IDs are used by the golden tests (`test/<package>/goldens/<id>_<formfactor>_<theme>.png`) and in §8. "Web" names the
web client's code to copy behaviour and wording from. Every screen has, besides its normal state, the states in §5.6
that apply (loading, empty, error, offline, read-only). Owner: the package in §8 that builds it.

### 2.1 Accounts and session (SHELL, except where noted)

| ID | Screen | What it does | Web / server | Notes |
|---|---|---|---|---|
| A1 | Server picker | First run and "Add account": a server address field, recent servers, and a default server (`--dart-define=CINDRLY_DEFAULT_SERVER`). Fetches `GET /api/config`, shows the server's name and tagline, registration open/needs code, and refuses non-loopback `http://` (M3 rule). | desktop `connect.html`, `GET /config` | Shows the instance name as the auth card does (`data-instance-name`). |
| A2 | Certificate check (TOFU) | When the server's certificate is not trusted by the system: shows the host and the SHA-256 of its SubjectPublicKeyInfo as 16 groups of 4 hex digits, with "Trust this server" and "Cancel". Trusting pins the SPKI hash for that origin (REST and Socket.IO). | plan §12 risk 11; iOS `CertPin` | A cert the system trusts is not pinned. |
| A3 | Certificate changed | A pinned origin presents a different SPKI: a blocking screen naming both fingerprints. No "continue" button. The only way on is Settings → Accounts → this server → "Forget the certificate", behind a confirm that explains the risk. | — | Never shown as a dismissible toast. |
| A4 | Sign in | Username, password (show/hide), "Log in". Robot check runs automatically with a progress line ("Checking you're not a robot…"); `captcha_harder` retries once more silently with the higher difficulty (ApiClient does it), then shows the server's message. Errors from `ApiError` codes map to the web client's sentences. "Forgot your password?" and "Create an account" links. | `index.html #login-form`, app.js auth 355-716 | Forgot password opens the server's web page in the browser (map-features 2.1: LATER). |
| A5 | Two-factor code | After `need_2fa`: a 6-digit field (`autofillHints: oneTimeCode`), "Use a backup code instead" switches to a backup-code field. Wrong code (`bad_2fa`) keeps the password in memory only for this one retry. | `#totp-field` | The password is re-sent from the controller, never stored. |
| A6 | Create account | Username (pattern `[A-Za-z0-9_.]{2,24}`, hint text from the web), password + confirm (min 8), registration code when `/config` says so, Terms of Service checkbox (opens the terms in A11 read-only), privacy policy link when configured. Robot check as A4. | `#register-form` | `acceptTos` carries `termsVersion` (Account.register does). |
| A7 | Account set-up progress | After A4/A5/A6: a quiet progress screen while keys are opened, the PBKDF2 → Argon2id upgrade and the post-quantum upgrade run (M3 `Account.login`), and `/bootstrap` fills the database. Lines: "Opening your keys…", "Upgrading your account's security…", "Loading your conversations…". | app.js boot ("Lighting the fire…") | Errors offer "Try again" and "Sign out". |
| A8 | Step-up dialog | Reusable: password (+ 2FA code when on) for a sensitive action; calls `Account.stepUp`. Used by account deletion (TRUST), signing out other devices (later) and the PBKDF2 upgrade path. | `settings.js withCode`, `confirmPassword` | Owned by SHELL, exported as a contract (§8.3). |
| A9 | Device note | Not a screen: `ApiClient.deviceNotes` is backed by the per-account secure store, so a known device skips the "new sign-in" e-mail. A line under the sign-in button says "This device will be remembered" the second time. | api_client.dart | |
| A10 | Account switcher | List of signed-in accounts (avatar, name, server host, unread dot), "Add account" (→ A1), "Sign out" per account. Desktop: from the user panel at the bottom of the sidebar. Phone: the "You" tab. At most 5 accounts. | — (web has one per browser profile) | §5.3 for how sessions run. |
| A11 | Terms gate | When `/bootstrap` says `tosAccepted` is false for the current `termsVersion`: a modal over the app with the terms (rendered with cindrly-render's document mode, §6), "Log out" and "I agree" (`POST /terms/accept`). Cannot be dismissed. | app.js 12419-12434 | Built by TRUST (§8), shown by SHELL's gate slot. |
| A12 | Signed out | After `Account.onSignedOut(reason)`: a full screen with the web client's sentence for the reason (`expired`, `password_changed`, `password_reset`, `2fa_enabled`, `account_deleted`, `suspended`, `staff`, `token_rotated`, `revoked` → "This device was signed out from another device"), and "Sign in again". The local data is already wiped (M3). `logged_out` from this device shows nothing. | app.js 891-900 | |
| A13 | Delete account | Settings → Privacy & safety → Delete account: what is deleted, type the username to confirm, then A8 (password + code), then `DELETE /me {authKey, confirm, code?, stepUpTicket?}`; on success the local data is wiped and A12 shows `account_deleted`. | settings.js 734-760 | Built by TRUST. The store listings link the server's `delete-account.html` too (M7). |
| A14 | Maintenance / restarting | A banner (not a screen) when `server:maintenance` or `server:restarting` arrives, or `/config` says maintenance: "This server is down for maintenance" / "The server is restarting…". | `#conn-banner` | |
| A15 | Welcome to the app | One-time card after the first sign-in on this install: the trust pins start empty (TOFU), what safety numbers are for, link to S1 for own number. | plan §5 | Built by TRUST, shown by SHELL. |

### 2.2 Lists (LISTS)

| ID | Screen | What it does | Web / server |
|---|---|---|---|
| L1 | Server rail | Home tile (flame), DMs and notifications shortcuts (desktop only, as the web), the servers in rail order (`/bootstrap` + `rail:update`, read only in M4: folders are shown flat), unread dot and mention badge per tile, "Add a server" (create or join), group chats are not on the rail (they are in the DM list, as the web). | app.js 2852, `#rail` css |
| L2 | Home | Greeting, "Recent conversations", "Online friends", "Your servers" cards, and on a new account "Get started": Join with an invite link, Create a server, Add a friend by username. | home view (screenshots) |
| L3 | Channel list | Server header (name, menu: Invite people (copy link, if allowed), Notification level, Mark as read, Leave server), categories collapsible (state kept per device), text channels with unread (bold + dot) and mention badges, muted rows dimmed (`opacity .55`), voice channels listed but disabled with "Calls come in a later update" (M6 hook). | app.js 2918-3375 |
| L4 | DM and group list | "Direct messages" with avatars, presence dot, last activity time, unread state, muted rows dimmed; group chats (servers of kind `group`) with stacked avatars; "New message" (pick a friend or type a username → `POST /dms`), "New group" (pick friends → `POST /groups`). | `.dm-row` css, app.js 11124 |
| L5 | Join by invite | Dialog: paste a link or code; `GET /invites/:code/preview` shows server name, icon and member count; "Join" → `Account.join`. Invalid/expired/banned errors in the web's words. Links pasted anywhere in the app that match this server's invite URL open this dialog. | app.js invites, invite-share.js |
| L6 | Create server | Name (+ optional icon through `prepare_image`, §6.6), "Create" → `POST /servers` (blank; templates LATER). | app.js |
| L7 | Friends | Tabs: Online, All, Pending (incoming with Accept/Decline, outgoing with Cancel), Blocked (Unblock). "Add friend" by username. Each row: Message, and the user menu (§8.3 `UserActionRegistry`). | app.js friends |
| L8 | Member list | Right panel on desktop / sheet on phone: members grouped Online/Offline (roles grouping LATER), presence dots, server nicknames, owner crown; held members carry TRUST's badge (§2.5) through the `TrustPort`. Search field filters by name. | `#members` |
| L9 | Profile card | Popover on desktop, sheet on phone: avatar, display name, username, status and custom status, "Message", "Add friend"/"Remove friend", then the registry's actions (TRUST adds Verify encryption, Report, Block). | profile-ui.js |
| L10 | Edit profile | Settings → My profile: display name, avatar (pick, crop square, `prepare_image`, upload `/me/media/avatar`), custom status text and emoji, status (Online, Idle, Do not disturb, Invisible: `PATCH /me/status`). | settings profileTab, presence.js |
| L11 | Notification levels | Per server, channel, DM and group: All messages / Only mentions / Nothing (muted), synced with `PUT /me/notify/:target`; `GET /me/notify` at start; `notify:update` keeps it in step. Shown in L3/L4 menus and in the conversation header menu. Unread counting follows the level as the web does (muted: no badge; mentions: badge only for mentions). | app.js 2382-2624 |
| L12 | Unread and read markers | Marking read when a conversation is on screen and the window is focused (`POST /me/read`), "Mark as read" for a server (`POST /servers/:id/read`), `read:update` from other devices. The "new messages" divider position comes from `ReadStates.lastReadId` (MESSAGES draws it). | usability.js |
| L13 | Presence | Dots on avatars (online `--ok`, idle `--idle`, dnd `--dnd`, offline `--offline`), `user:presence` batches, `presence:idle {idle}` sent from OS idle where the platform tells us (desktop: 10 min without input; phones: app in background). | presence.js |
| L14 | Leave / remove | Leave server (confirm), leave group, remove a friend, close a DM (hides locally as the web does). Any of these that changes a server's members makes TRUST's key manager act (§2.5): LISTS only calls the REST route and lets the events flow. | — |

### 2.3 Messages (MESSAGES)

| ID | Screen / part | What it does | Web |
|---|---|---|---|
| M1 | Conversation header | `#` + channel name (or avatar + name for DM, stacked avatars for groups), topic (desktop), encryption badge slot (TRUST fills it: "End-to-end encrypted" / "Key changed" / "Not verified"), member list toggle, notification level, the call button slot (M6 hook, hidden in M4), "More" menu. Phone: Back arrow, title over subtitle (server name). | app.js 4640-4660, screenshots |
| M2 | Message list | Virtualised, newest at the bottom, short conversations sit at the bottom (`ux-layout.css`). Paging both ways (`GET /channels|dms/:id/messages?before|after|around&limit=50`) into the database; the list reads the database (§5.4). Day dividers ("Today", "Yesterday", date), grouping of consecutive messages by the same author within the web's window, "New messages" divider, "Jump to present" pill when scrolled up, unread bar "N new messages since …" with Mark as read. Start of conversation: the welcome block ("Welcome to #general", "This is the start of the channel.", the E2EE note). | app.js 5081-5968, 5099 scroll keeping |
| M3 | One message | Avatar (gutter 56 px desktop / 40 px phone), name (server nick > display name > username, colour later), time (hover shows full date), "(edited)", body through cindrly-render (§6), jumbo emoji when `is_jumbo`, attachments (M8), link preview card when cindrly-render kept one (no fetching), reactions row, reply preview line above (inline render of the replied message, or "Attachment or encrypted message"), small flags: binding mismatch (TRUST decides, MESSAGES draws), "scheduled" clock with its due time when `sch`, disappearing countdown "Disappears in 3 h" when a deadline exists, bot/legacy "not end-to-end encrypted" tag. | app.js 6186-6240 |
| M4 | Placeholders | (a) **Needs a newer app**: unknown ciphertext prefix or a payload that declares a version newer than this app reads: "This message needs a newer version of Cindrly." with "Learn more" (a short sheet; no store link until M7). (b) **Could not be decrypted**: lock icon, "This message could not be decrypted on this device." (c) **Hidden by the content filter**: one row "Hidden by your word filter · Show" (TRUST's `ContentFilterPort` decides; MESSAGES draws). (d) **Known but not in this app yet**: polls (`p`) show the poll's question and "Vote in a newer app" (polls are P1); thread replies show an "in a thread" tag; photo comments (`ph`) show as a normal reply to the file. (e) **Deleted while open**: removed with no tombstone, as the web. | app.js 6209, 5913-5960 |
| M5 | Composer | Multi-line field (max 30% of height on phones, 260 px desktop), placeholder "Message #general" / "Message @name", attach button, emoji button (unicode picker; custom server emoji render-only), send button. Desktop: Enter sends, Shift+Enter new line, Up edits the last own message, Escape cancels reply/edit. Phone: Return is a new line. Draft per conversation kept in the database. Mentions: `@name` autocomplete from members (no roles in M4). Sending gates: TRUST's `ComposerGate` can disable it with a reason (key changed in a DM, held in this server, no key yet: "Waiting for the server key…"). | app.js composer 1,103 lines, usability.js drafts |
| M6 | Reply / edit bars | Above the composer: "Replying to name" with the inline preview and ×; "Editing message" with ×. Edit re-encrypts with the same `u r th ts` and `v + 1` (binding.js `bindEdit`). | binding.js 45-60 |
| M7 | Message actions | Desktop: hover toolbar (react, reply, more) and right-click menu; phone: long-press sheet and swipe right to reply. Items: Add reaction, Reply, Copy text, Edit (own), Delete (own, or with permission; confirm), Copy link (`/#m/<id>`), then registry items (TRUST: Report message). | app.js 6670-6830, ux-menus.css |
| M8 | Attachments | Files picked (file_selector on desktop, image_picker/file_selector on phones) or pasted/dropped (desktop) appear as pending chips with alt text and spoiler toggle; images go through `prepare_image` (resize, metadata strip, thumbnail; §6.6); each file encrypted with its own key (cindrly-crypto media), uploaded simple (≤ 8 MiB) or resumable (`POST /uploads`, `PUT ?offset=`, `complete {sha256}`), with progress, pause on offline, resume after restart (Uploads table), cancel. Received: image grid with thumbnails, blurred when `sp`, tap opens a viewer (zoom, swipe between images, save); other files as file cards (name, size, type, Download with progress, Open). Only URLs cindrly-render's attachment filter keeps are ever fetched. Decrypted copies cached with a byte budget (256 MiB, as `files.js makeUrlCache`). | files.js, media.js, attachments.js, app.js 6938, 9743 |
| M9 | Reactions | Chips under the message (emoji + count, own highlighted), tap toggles (`POST /messages/:id/reactions`), long-press/hover lists who reacted, picker for new ones. `reaction:update` keeps them in step. | app.js reactions |
| M10 | Typing | "name is typing…", "a and b are typing…", "Several people are typing…" above the composer; sends `typing` at the web's throttle while the field changes, never while offline (M3 rule). | typing.js |
| M11 | Disappearing deadlines | Messages vanish at the earlier of the server's `expiresAt` and the payload's `x` (only offered values count), measured on the server clock (`serverNow` offset); a timer row shows when a conversation's timer changes (`disappear:update`). Setting the timer is LATER. | disappear.js |
| M12 | Messages from web-only features | Scheduled messages sent by web users show normally with the "scheduled" flag (`sch`); forwarded messages show as new messages; voice messages are audio file cards; GIF links (GIF media hosts) show as images through the server's GIF proxy only if the payload's URL passes §6.4, else as links. | scheduled.js, binding.js |
| M13 | Image viewer | Full screen, pinch/scroll zoom, swipe/arrow keys between images of the message, "Save", alt text shown, Escape/close. | viewer-touch.js |

### 2.4 Placeholder rule in one place

`Account.openChannel/openDm` (SHELL, §8.3) return one of:

- `Opened.ok(payload)`: the format is known and it opened and verified as cindrly-crypto says;
- `Opened.failed`: known format, did not open (wrong key, tampered, wrong place);
- `Opened.unknownFormat(prefix)`: the ciphertext's prefix (`c3:`, `d4:`, …) is not one the core reads, or the payload
  carries a version field above what cindrly-render reads.

The classification is made in Rust (`cindrly-crypto` already knows its prefixes; §6.2 `classify_ciphertext`). MESSAGES
maps the three to M3/M4(b)/M4(a). There is no other path to the screen.

### 2.5 Trust and safety (TRUST)

| ID | Screen | What it does | Web |
|---|---|---|---|
| S1 | Safety number | Title "Verify encryption" (or "Security key changed"), the 60 digits as 12 groups of 5 in a 3-column grid on phones, 4 on wider screens, mono font, the web's sentence about comparing in person, "Numbers match" (or "Numbers match — trust new key", or "Numbers match — verify and share keys" for a held person you can vouch for). The numbers come from `KeyStore` (own keys as this device proved them, never a server record); if own keys are not proven yet, the web's error. Accept → `KeyStore.accept_keys`; vouch → `POST /users/:id/keys/verify` and the web's three result sentences. | app.js 10999-11050 |
| S2 | Key-changed warnings | Header badge "Key changed" in a DM; a warning line in the conversation ("name's security key changed. Verify →"); the composer is disabled in that DM until accepted (ComposerGate); a member row badge in servers. Raised from `keyWarning` actions only. | app.js 4268, 4652 |
| S3 | Held members | Member row "Waiting for verification" badge (`heldBack`), a banner when this account is held in the current server ("You reset your password without your recovery key…") with "Get verified" → S4. | app.js 8175, 9684 |
| S4 | Get verified | `GET /me/verifiers`: people who can vouch, with the servers and groups they share; each opens S1 with them. | app.js openGetVerified |
| S5 | Not verified (reset) | Header badge "Not verified · compare safety numbers" for a person whose keys came from a reset (`awaitingVerify`). | app.js 4654 |
| S6 | Report | From a message or a user: category radio cards (the web's `CATEGORY_LABEL`), details (≤ 2000), "Also show it to the moderators of <server>" (off and disabled for child safety, hidden for groups), the evidence preview that shows exactly what is sent (the reported message and, if ticked, nearby context decrypted on this device), "Send report" → `POST /reports`, then offer "Block <name>". | app.js 12436-12520 |
| S7 | Block / unblock | Confirm sheet ("They won't be able to message you…"), `POST/DELETE /blocks/:id`; blocked people's messages collapse to "Blocked message · Show" as the web. Exposed through `ModerationActions` (§8.3) so LISTS' friends page and profile card can call it. | app.js blocking |
| S8 | Content filter | Settings → Privacy & safety → Word filter: own list (add/remove entries with the web's limits), each server's suggested list on/off, action per list (hide / blur), "Show" on a hidden message. Matching is the Rust port of `wordfilter.js` (§6.7). Lists sync: `GET/PUT /me/word-filter` (sealed with the vault key as the web does: TRUST checks the web's format), `wordfilter:changed`, `server:wordfilter`. | wordfilter.js, wordfilter-app.js |
| S9 | Terms | A11's content, and Settings → About → Terms of Service (read only, the accepted version and date). | terms-page.js |
| S10 | Own safety | Settings → Privacy & safety → "Your keys": own safety-number fingerprint, whether this device proved its keys, the count of pinned people and key warnings, "Reset trust for a person" is LATER. | secure.js |

### 2.6 Settings skeleton (SHELL; sections registered by packages)

Settings is a list page and a section page on phones and a two-pane dialog on desktop, as `ux-settings.css`. Sections
in M4:

| Section | Owner | Contents |
|---|---|---|
| My account | SHELL | username, server, signed-in since; "Change password", "Two-factor", "Recovery key", "Devices", "Export" open the server's web settings in the browser (LATER natively) |
| My profile | LISTS | L10 |
| Appearance | SHELL | Theme: System (default) / Dark / Light; text size (90–130%); reduce motion (follows the system by default) |
| Notifications | LISTS | default levels; per-conversation list; (M5 adds system notifications here) |
| Privacy & safety | TRUST | S8, S10, blocked people (link to L7 Blocked), A13 |
| Accounts | SHELL | A10, per account: forget the server's certificate pin (A3) |
| Desktop | SHELL | Windows/Linux: "Use the system title bar" (Linux only, as the Electron app), start at login (hook only, M5) |
| About | SHELL + TRUST | version, Rust core version, licences (`showLicensePage` with the font licences), Terms (S9) |

---

## 3. Layout per form factor

### 3.1 Breakpoints

The same queries as the web client (`app.css` and `js/device.js`), on the window's logical size:

| Form factor | Rule | Layout |
|---|---|---|
| Phone | width ≤ 760, **or** a touch platform (Android, iOS) with height ≤ 500 (a phone held sideways) | §3.4 |
| Tablet / small laptop | 761 ≤ width ≤ 1240 | §3.3 |
| Desktop | width > 1240 | §3.2 |

`lib/ui/layout/form_factor.dart` (SHELL) is the only place these numbers live; everything else asks
`FormFactor.of(context)`. Goldens are taken at 1400×900 (desktop), 1000×760 (tablet), 820×1180 (tablet portrait),
390×844 (phone) and 844×390 (phone sideways).

### 3.2 Desktop (Discord-like)

```
┌───────────────────────────── title bar (Windows/Linux: ours, 32 px; macOS: traffic lights) ─────────────────────┐
│┌────┐┌────────────────┐┌──────────────────────────────────────────────┐┌──────────────────┐                     │
││rail││ sidebar 256 px ││ main (header 52 px, list, composer)          ││ members 272 px   │  gap 6 px, islands  │
││72px││ head / body /  ││                                              ││ (toggle; thread  │  radius 16 px       │
││    ││ user panel     ││                                              ││ width 400 later) │                     │
│└────┘└────────────────┘└──────────────────────────────────────────────┘└──────────────────┘                     │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

- The four columns are "islands" on the `--bg` background with 6 px gaps and padding, 16 px corner radius, a 1 px
  `--line` border and the island shadow (`#app` grid in `app.css` 341-366). Sidebar and members use `--s1`, main uses
  `--s2`.
- Rail: 44 px rounded-square tiles (radius 14), 6 px apart; active tile has the accent "socket" ring (2 px accent +
  5 px accent at 15%), home tile turns accent-filled when active; unread dot top-right, mention badge bottom-right;
  separator 28×2.
- Sidebar: head (52 px) is the server header or "Search or jump to…" (search is P1: the field opens the quick
  switcher over conversations already in the database), body scrolls, the user panel at the bottom (avatar, name,
  status, settings gear, account switcher on click).
- Main: header, then list, then composer with 8 px side padding. Messages stop at 90 characters wide above 1400 px.
- Members panel: toggled from the header; remembered per device.
- Window: minimum 900×580 (as the Electron app). Native menu bar on macOS (`PlatformMenuBar`: Cindrly, Edit, View,
  Window, Help); on Windows/Linux the title bar's Cindrly button opens the same menu.
- Keyboard: the web's list (`keybinds.js SHORTCUTS`): Ctrl/Cmd+K quick switcher (over conversations in the
  database; message search is P1), Alt+Up/Down previous/next channel or conversation, Shift+Esc mark the server read,
  Ctrl/Cmd+/ the shortcuts sheet, Esc closes the top layer; in messages Enter, Shift+Enter, Up (edit last), Esc,
  `@`/`#`/`:` suggestions, Up/Down between focused messages; viewer Left/Right, +/−, Esc. Ctrl/Cmd+, opens settings
  (native convention, new).

**Title bar (Windows and Linux).** Consistent with the Electron app (`desktop/main.js` 200-300, `titlebar.html`):

- 32 px tall strip across the top, the app's own, above everything (never over the content).
- Left: a "Cindrly" button (16 px icon + name, 12 px semibold, radius 4, hover tint 6%, pressed 10%) that opens the
  app menu (Alt also opens it). The rest of the strip drags the window; double-click maximises.
- Colours: background is the current theme's `--bg`-derived bar colour: dark `#100e16` with text `#b6afc6`
  (`#847c97` when the window is not focused); light theme gets a light strip with `#4e5058` / `#5c5e66`.
  High-contrast Windows uses the system's window colours.
- Right: minimise, maximise/restore, close, 46 px wide each (Windows 11 metrics), drawn by us with Segoe Fluent Icons
  on Windows and the theme's icons on Linux; close turns red on hover. Windows Snap Layouts appear on hovering the
  maximise button because the runner answers `WM_NCHITTEST` with `HTMAXBUTTON` there.
- Linux: Settings → Desktop → "Use the system title bar" (restart to apply), as the Electron tray option, for tiling
  window managers.
- Implementation (SHELL): no plugin. `windows/runner` removes the caption with `WM_NCCALCSIZE` and answers hit tests;
  `linux/runner/my_application.cc` calls `gtk_window_set_decorated(FALSE)` unless the system-bar setting is on. A
  small method channel `cindrly/window` (minimize, toggleMaximize, close, startDrag, state events: focused,
  maximized, fullscreen) is the whole interface. macOS keeps the native title bar with a transparent, full-size
  content view and the traffic lights at (12, 10), and the strip is not drawn.

### 3.3 Tablet and small laptop (761–1240)

- Rail + sidebar + main as on desktop. The members panel (and later threads) **floats over** the conversation between
  its header and composer, with the pop shadow and a see-through scrim that closes it on tap (`ux-layout.css` 18-40).
- 761–900: the panel takes the conversation's whole place with a Back arrow in its header.
- Touch tablets (iPad, Android tablets) use this layout with touch targets of 40 px and long-press menus; the title bar
  is not drawn on iOS/Android.

### 3.4 Phone (navigation stack with swipe)

The web client's phone shell (`app.css` "Phone shell (stack + tabs)", app.js `phoneShell`), redone natively:

- **Tab bar** (60 px + safe area) on list pages: Home, Messages, Notifications, You.
  - Home: the server bar (rail, 48 px tiles, "Add a server" under the home tile) beside the current server's channel
    list, or beside Home (L2) when the home tile is selected.
  - Messages: L4.
  - Notifications: unread mentions list (an "inbox" built from ReadStates and messages in the database; the full
    notification centre is LATER). M5 extends it.
  - You: avatar, status, A10 accounts, Settings rows.
- **Conversation pushed over the list**: full screen with a Back button; the tab bar hides. Swipe from the left edge
  goes back (iOS: `CupertinoPageRoute` gesture; Android: predictive back, `PopScope`). Swiping left on a
  conversation opens the members sheet (as `phone-nav.js` panel swipe); swiping right on a message replies.
- Sheets from the bottom replace popovers and dialogs (max height: visible height minus 12 px; drag handle); menus
  are action sheets with 44 px rows.
- Keyboard: the composer sits on the keyboard (`resizeToAvoidBottomInset`), the conversation keeps its bottom
  anchored; the composer grows to 30% of the height at most.
- Safe areas on every edge (notches, home bar); landscape phones (height ≤ 500) keep the phone layout with the
  header compacted.

### 3.5 Navigation model (all form factors)

One `NavLocation` (sealed class, SHELL) is the truth: `Home`, `Friends`, `Inbox`, `ServerHome(serverId)`,
`Channel(serverId, channelId)`, `Dm(dmId)`, `Group(serverId, channelId)`, `Message(conversation, messageId)` (jump),
`Profile(userId)` (overlay), `Safety(userId)` (overlay), `Settings(section)` (overlay), `Invite(code)` (overlay). The
desktop and tablet shells render it as selections in the rail and sidebar; the phone shell renders it as a page stack
(`Navigator` pages API: list page, then conversation, then overlays). Overlays are routes that packages register
(§8.3 `RouteRegistry`). The last location per account is restored on start (web "restore last place").

---

## 4. Theme, typography, spacing

### 4.1 Base

Material 3 (`material_ui`, as `main.dart` already uses) with `useMaterial3: true` and a **custom `ColorScheme`
built from the tokens below**, never `ColorScheme.fromSeed` (which shifts the hues). Component themes
(`FilledButtonTheme`, `InputDecorationTheme`, `DialogTheme`, `BottomSheetTheme`, `PopupMenuTheme`, `TooltipTheme`,
`ScrollbarTheme`, `NavigationBarTheme`, `SnackBarTheme`) are set so the defaults already look like the web client;
Cindrly-specific values live in a `ThemeExtension<CindrlyTokens>` read with `context.tokens`. Platform adaptation:
Cupertino page transitions and scroll physics on iOS/macOS, Material on the rest; the look (colours, shapes) stays
Cindrly's everywhere.

### 4.2 Colour tokens (copied from `public/css/app.css` 8-175)

The web's default theme is **System** (`appearance.js`: light or dark like the device); the dark palette is the base
`:root` one. The app does the same: `ThemeMode.system`, dark when the platform reports nothing. Other web themes
(Midnight, Dim, Ember) are P2; the extension is shaped so they are only new values.

Shared (both themes unless overridden):

| Token | Value | Use |
|---|---|---|
| accent | `#F2A541` (rgb 242 165 65) | primary, focus, active rail ring, mention tint |
| onAccent | `#1A1407` | text on accent |
| ok | `#3FCF83` (light: `#2E965F`) | online, success, encrypted lock |
| okInk | `#0B1F14` | text on ok |
| idle | `#F0C24B` (light: `#9F8132`) | idle presence |
| dnd | `#EF5466` (light: `#E04B5D`) | do not disturb |
| offline | `#7A7290` (light: `#888297`) | offline presence |
| danger | `#EF5466` | destructive text, errors |
| dangerFill | `#D03449` | filled red behind white text (4.5:1) |
| board | `#B07CFF` | (soundboard, P4; kept for completeness) |

Per theme:

| Token | Dark | Light | M3 role |
|---|---|---|---|
| bg | `#0D0C13` | `#E8E6F0` | `surfaceContainerLowest`, scaffold behind the islands |
| s1 | `#16141E` | `#F6F5FB` | `surfaceContainerLow`: sidebar, members |
| s2 | `#1B1925` | `#FFFFFF` | `surface` / `surfaceContainer`: main pane |
| s3 | `#272434` | `#EDEBF4` | `surfaceContainerHigh`: composer, chips |
| field | `#111019` | `#F4F3F9` | input fill, code background |
| elev | `#1E1C29` | `#FFFFFF` | `surfaceContainerHighest`: popovers, dialogs, banners |
| text | `#EEEBF6` | `#1E1A28` | `onSurface` |
| text2 | `#B9B2C9` | `#4F4860` | `onSurfaceVariant` |
| muted | `#918AA3` | `#6E697E` | timestamps, hints, group labels |
| msgText | `#DEDAE9` | `#2C2738` | message body |
| line | white at 7% (`0x12FFFFFF`) | rgb(40 20 80) at 9% (`0x17281450`) | `outlineVariant`, island borders |
| line2 | `#FFFFFF` at 12% (`0x1FFFFFFF`) | rgb(40 20 80) at 16% (`0x29281450`) | `outline`, input borders |
| hover | white 5% (`0x0DFFFFFF`) | rgb(40 20 80) 4.5% (`0x0B281450`) | hover overlay |
| active | white 9% (`0x17FFFFFF`) | rgb(40 20 80) 8.5% (`0x16281450`) | selected row |
| accentInk | = accent | `#906123` (accent mixed 68% with black in OKLab) | links, mention text, focus on light |
| focus | = accent | = accentInk | focus ring |
| scrim | rgb(6 4 10) 55% (`0x8C06040A`) | rgb(30 20 50) 30% (`0x4D1E1432`) | modal barrier |
| nameDarken | 0% | 28% | darkening of role colours (later) |
| islandShadow | 0 1 2 black 25%, 0 14 34 −14 black 55% + 1 px top highlight white 4.5% | 0 1 2 rgb(40 20 80) 5%, 0 12 32 −14 rgb(40 20 80) 16% | `BoxShadow` lists in the extension |
| popShadow | as `--pop-shadow` dark | as `--pop-shadow` light | menus, dialogs, floating panel |

The values in brackets are Flutter ARGB (`Color(0x…)`); rgb(40 20 80) is `#281450`.
`accentInk` for light is computed; SHELL checks it once against Chromium's computed style of `a` on the light theme
(Playwright `getComputedStyle`) and records the exact value in the theme file's comment.

Status colours keep 3:1 against their panels (the web's own note); the `dangerFill` + white and `accent` + `onAccent`
pairs keep 4.5:1. A widget test checks these contrast ratios from the token values.

### 4.3 Typography

Fonts are **bundled** (also what makes goldens deterministic, §7.1):

- **Figtree** (text; weights 400, 500, 600, 700, italic 400) and **Bricolage Grotesque** (display; 500, 700, 800),
  the same files the web serves (`public/fonts`, OFL, from `@fontsource-variable/*` 5.3.0). Flutter does not read
  woff2, so `apps/tool/fonts.sh` (SHELL) converts the committed woff2 files to TTF with fontTools (`woff2` decompress
  is lossless), checking each input's sha256, and writes `app/assets/fonts/` plus the licence texts. Latin and
  latin-ext are separate files on the web (unicode-range); in the app they are two families, `Figtree` and
  `FigtreeExt`, the second listed in `fontFamilyFallback` (likewise for Bricolage).
- These are variable fonts: every text style sets **both** `fontWeight` and `fontVariations: [FontVariation('wght', w)]`
  (a helper in `lib/ui/theme/text.dart`), because Flutter does not map `fontWeight` to the `wght` axis on every
  platform.
- **Mono**: the web uses the platform's monospace; the app bundles JetBrains Mono 400 (OFL, `@fontsource/jetbrains-mono`)
  as `CindrlyMono` so code and safety numbers look the same everywhere.
- **Emoji**: the platform's colour emoji font at run time (Apple Color Emoji, Segoe UI Emoji, Noto Color Emoji). Goldens
  load a test-only monochrome Noto Emoji (§7.1).

Scale (logical px; the web's rem values at 16 px):

| Style | Font | Size / line height | Weight | Letter spacing | Web |
|---|---|---|---|---|---|
| body | Figtree | 15 / 1.45 | 400 | 0 | `body` |
| message | Figtree | 15 / 1.5 | 400, colour msgText | 0 | `.msg-text` |
| messageName | Figtree | 15 / 1.35 | 600 | 0 | `.msg-name` |
| meta | Figtree | 12 | 400, muted | 0 | `.msg-time`, `.day-div` 600 |
| rowLabel | Figtree | 14–15 | 600 | 0 | `.nav-row`, `.dm-row-name` 14 |
| groupLabel | Figtree | 12 | 700, muted | 0.02em | `.group-label` |
| button | Figtree | 14 | 600 | 0 | `.btn` |
| badge | Figtree | 11 / 18 | 700 | 0 | `.badge` |
| title | Bricolage | 15 | 700 | −0.015em | `.server-head` |
| dialogTitle | Bricolage | 19 | 800 | −0.02em | `.modal-head h2` |
| display | Bricolage | 30 (phone 32) | 800 | −0.015em | "Welcome to #general", "Home" |
| code | CindrlyMono | 0.87em inline, 13 / 1.5 block | 400 | 0 | `.md-code`, `.md-pre` |
| safety | CindrlyMono | 17 (phone 15) | 400 | 0.04em | `.safety` |

Text scale: the system setting times the Appearance text size; no style is fixed-height except badges, which grow.

### 4.4 Spacing, shape, motion

| Token | Value | From |
|---|---|---|
| railW / sideW / membersW / threadW | 72 / 256 / 272 / 400 | `--rail-w`… |
| headH | 52 | `--head-h` |
| gap | 6 (phone 0) | `--gap` |
| islandR | 16 (phone 0) | `--island-r` |
| radii xs/sm/md/lg/xl | 6 / 8 / 10 / 14 / 18 | `--r-*` |
| button | height 38 (sm 32, block 42), padding 16, radius 10 | `.btn` |
| input | height 42, padding 13, radius 10, fill `field`, border `line2`, focus border accent 85% + 3 px ring accent 22% | `.input` |
| row | channel/nav rows 38 high, radius 9, padding 10 | `.nav-row` |
| message | gutter 56 (phone 40), top margin 16 between groups, 0 within, horizontal inset 8, hover radius 10 | `.msg` |
| reaction | height 26, pill, padding 9 | `.reaction` |
| composer | radius 16, padding 5, fill s3 at 65%, border line2, focus border accent 55% + 3 px ring 12% | `.composer` |
| motion | dur1 120 ms, dur2 180 ms, ease `Cubic(.2,.8,.2,1)`, easeOut `Cubic(.16,1,.3,1)`; phone stack 260 ms `Cubic(.25,.8,.25,1)` | `--dur-*`, `--ease*`, `--m-ease` |
| reduce motion | all durations 0 when the platform asks (MediaQuery.disableAnimations) or Appearance says so | |

Icons: the web's icon set is inline SVG in `util.js icons` (Lucide-style strokes). SHELL converts the ones the MVP
uses into an icon font with a script, or uses `material_symbols` only if the shapes match; the decision is SHELL's,
recorded in `lib/ui/icons/README`. The flame mark is the `boot-mark` SVG path.

---

## 5. State architecture

### 5.1 Decision: plain Flutter, no state-management package

**ChangeNotifier / ValueListenable controllers plus drift's reactive queries (`.watch()` streams), provided by one
InheritedWidget scope per account.** No Riverpod, Bloc or Provider.

Why:

1. `lib/core` already speaks streams (`ApiClient.signedOut`, `RealtimeSocket` events, drift `watch()`); widgets can
   use `StreamBuilder`/`ValueListenableBuilder` on them directly. A framework would wrap what is already reactive.
2. Supply chain (plan §4.9): every package is a pinned dependency to review and keep current across four platforms.
   This one adds nothing.
3. Testing and goldens: every controller takes its dependencies in its constructor, so a golden builds a screen with
   a fake `Session` (an in-memory drift database filled from a fixture) and no framework overrides.
4. Parallel work: four agents need one convention that is impossible to get subtly wrong. "Read the database with a
   query's `watch()`, act through a controller method, never keep a second copy of database rows in memory" is that
   convention, and it is checked in review.

Costs accepted: a little boilerplate for scopes (`Scope.of<T>(context)`) and disposing controllers. Rebuild
granularity is managed with small `ValueListenableBuilder`/`StreamBuilder` widgets close to where values are used.

### 5.2 Layers

```
widgets (features/*)            read: Stream<T> from queries, ValueListenable from controllers
   │  act: controller.method()   never: ApiClient, RealtimeSocket or Rust directly
   ▼
controllers (features/*/state)  ChangeNotifier per screen or per conversation: selection, paging window,
   │                             composer text, upload progress; dispose with the route
   ▼
core services (lib/core/*)      Account, Sync (+ reducers), domain services per package
   │                             (core/lists, core/messages, core/keys, core/filter), outbox, uploader
   ▼
drift database (per account)    the single source of truth for everything shown
   ▲
Sync reducers ← RealtimeSocket events, /bootstrap, REST responses
```

Rules:

- **Everything shown comes from the database** except ephemeral state that the server also treats as ephemeral
  (presence, typing, connection status), which comes from `ValueListenable`s on the session.
- **Writes go to the server first, then come back through events** (the web's model), except where the web shows
  something at once: an outgoing message is inserted as pending (Outbox row + Messages row with `pending = 1`,
  id `pending-<nonce>`), replaced by the server row when `message:new`/`dm:message` echoes the same nonce or the POST
  returns.
- **Reducers are the only writers of server-owned tables.** A REST response that returns a row is fed to the same
  reducer (`sync.applyRow(kind, row)`), so there is one code path per table.
- Every database transaction is short; long work (opening a page of 50 messages) opens outside the transaction and
  writes in one.

### 5.3 Sessions and multiple accounts

- `AccountRegistry` (SHELL, `lib/app/accounts/`) keeps the list of accounts in a small JSON file in the app support
  directory: `{accountKey, origin, userId, username, displayName, avatarHash}`. No secrets in it.
  `accountKey = base32(sha256(origin + "\n" + userId))[0..16]`.
- Each account has its **own** SQLCipher database file (`<support>/accounts/<accountKey>/cindrly.db`), its own
  secure-store namespace (`PrefixedSecureStore("acct/<accountKey>/")`, whose `clear()` removes only its prefix, so
  signing one account out never touches another), its own `ApiClient`, socket, `Sync`, `TrustPolicy`/`KeyStore`.
  Together these are a `Session` (§8.3).
- Before sign-in completes the account has a temporary key; it is renamed when the user id is known.
- Active account: one `Session` is in front. Desktop keeps every signed-in session connected (unread dots in the
  switcher), up to 5. Phones keep only the active one connected; others connect on switch (M5 push covers the rest).
- `SecureStore` on devices (M3 open item): `flutter_secure_storage` pinned exactly, behind the `SecureStore`
  interface, configured to meet plan §4.10: iOS/macOS Keychain `first_unlock_this_device` with the shared access group
  (from M5, with signing), Android Keystore-backed storage excluded from backups, Windows DPAPI, Linux libsecret. SHELL
  writes down how each option meets §4.10 in the adapter's header; if one does not, SHELL writes a thin own adapter for
  that platform instead.
- TLS (M3 open item, `lib/core/net/`): one `HttpClient` per origin with `badCertificateCallback` that accepts a
  certificate only if its SPKI sha256 equals the pin (A2/A3); the same client is handed to the REST transport and to
  `WebSocket.connect(customClient:)`. Extracting the SPKI from the DER certificate is done in Rust
  (`cert_spki_sha256(der)`, §8.3 FFI stubs) so the parser is fuzzed.

### 5.4 How screens read the database

Each package writes its queries next to its feature (`lib/core/<package>/queries.dart`) as functions returning
`Stream<T>` built from drift `select(...).watch()` or `customSelect(..., readsFrom: {...}).watch()`:

- A list screen: `Stream<List<ChannelRow>> channelsOf(serverId)` joined with ReadStates and NotifyPrefs.
- The message list: a **window** query, `Stream<List<MessageView>> window(conversationId, {anchor, before: 60, after: 60})`;
  the controller moves the anchor as the user scrolls and asks `MessageHistory.ensure(conversationId, around/before/
  after)` to fetch pages into the database when the window reaches an edge that is not loaded. The list widget keys
  rows by message id so incoming rows do not jump the scroll position (the scroll anchor rules of app.js 5099-5160:
  stick to the bottom when near it, otherwise hold the first visible message).
- Derived per-row data (rendered markdown AST, filter verdict) is computed in the query mapper or memoised by
  `(messageId, editedAt, filterVersion)`; the Rust render call happens once per row version, never per build.
- Users' display names, avatars and server nicknames come from `UserDirectory` (SHELL contract), which is itself a
  query over Users and Members.

### 5.5 How actions call Account and the key manager

- Account flows (sign-in, sign-up, step-up, logout) are called by SHELL's auth controllers only.
- Message encryption is reached through two `Account` methods SHELL adds (§8.3):
  `sealChannel(channelId, payloadJson) → {ciphertext, epoch}` and `sealDm(dmId, payloadJson) → {ciphertext, format}`.
  MESSAGES builds the payload (`t f x l u r th ts v sch ph`) with a cindrly-render helper (`build_payload`), never by
  hand, so field rules (binding, limits) stay in Rust.
- The key manager: `KeyRunner` (TRUST, `lib/core/keys/`) owns the session's `KeyStore`, feeds it events (key states,
  user updates, servers, DMs, timers), executes the actions it returns (fetch `/servers/:id/keys`, rotate, share,
  `bad`, keys/self, refetch user, wait), and persists `exportState()` (§8.6). `Account` reaches it through the
  `GroupKeys` contract (§8.3) for epochs and keys. UI reads trust through `TrustPort` streams and acts through
  `TrustActions` (accept keys, vouch). Nobody else calls `KeyStore`.
- Every action method returns `Future<void>` and throws `UserFacingError` (message already in plain words) or lets
  `ApiError`/`AccountError` through to the shared error mapper (`lib/app/errors.dart`, SHELL) which turns codes into
  the web's sentences.

### 5.6 Error, offline and empty states

| State | Where it shows | Source |
|---|---|---|
| Offline / reconnecting | A pill at the top centre, "Reconnecting…" with a spinner (`#conn-banner`), after 1.5 s down; composer still accepts text, sends queue in the Outbox and go when back (typing is not queued). | `Session.connection` |
| Server unreachable at start | The app opens from the database (read only); the pill says "Can't reach <host>"; actions that need the server say so. | |
| Maintenance / restarting | A14 banner. | socket events, `/config` |
| Rate limited | Toast with the server's message; the Outbox retries with the server's `retryAfter`. | `ApiError` |
| Signed out | A12. | `Account.onSignedOut` |
| Send failed | The message row shows "Couldn't send. Retry · Delete" in danger colour. | Outbox |
| Upload failed / paused | The file chip shows the state with Retry; resumable uploads continue after reconnect or restart. | Uploads |
| Loading | Skeleton rows for lists and messages after 300 ms (no spinner flashes for fast loads). | controllers |
| Empty | The web's empty texts ("No conversations yet. Start one with a friend or someone from a server.", etc.). | |
| Read-only conversation | No permission to send: the composer becomes "You can't send messages here." | channel perms in `Channels.json` |
| Errors inside one row | Never break the list: a row that fails to render shows "Couldn't show this message" and logs the message id only. | |

Toasts: one `Toaster` (SHELL) with info/success/error kinds, top on phones (under the header), bottom-right on
desktop, `Semantics(liveRegion: true)`.

---

## 6. Markdown and link safety: cindrly-render

### 6.1 Purpose

A new crate `apps/core/crates/cindrly-render` (plan §2: "markdown -> safe AST (no HTML), link scheme/host filter,
attachment URL filter, link-preview validation"). It turns text a sender chose into a tree of typed nodes that the
Flutter side draws with `TextSpan`s and widgets. Nothing ever becomes HTML in the app, so there is no escaping to get
wrong; the security property is instead that **only nodes this crate emits can exist**, and every URL inside a node
has already passed the filters below.

It also holds the reader-side payload cleaning (`cleanFiles`, `cleanLinks`, `cleanX`, `cleanPoll`, `isJumbo`, text
for previews), because those are the same kind of decision: what of a sender's payload a reader keeps.

### 6.2 API (through `cindrly-ffi/src/api/render.rs`)

```rust
pub struct RenderOpts { pub mention_name: String, pub inline: bool, pub everyone: bool }

/// Markdown -> nodes, as public/js/markdown.js render() (§6.3).
pub fn render_markdown(text: String, opts: RenderOpts) -> Vec<Node>;
/// Longer documents (Terms of Service), as renderDoc().
pub fn render_doc(text: String) -> Vec<Block>;
/// Plain text for previews and notifications, as readableText() (resolvers are applied in Dart from the ids).
pub fn readable_tokens(text: String) -> Vec<Token>;
pub fn is_jumbo(text: String) -> bool;
pub fn mentions_user(text: String, username: String) -> bool;
pub fn linked_urls(text: String, skip_spoilers: bool) -> Vec<String>;

/// What a reader keeps of a decrypted payload (secure.js 974 / 1225): t, f (cleanFiles), p (cleanPoll),
/// x (cleanX against the server's offered timers), l (cleanLinks), binding fields, ph.
pub fn clean_payload(payload_json: String, ctx: PayloadCtx) -> CleanPayload;
/// The payload for a new message or an edit (binding.js bindNew/bindEdit + the app's fields).
pub fn build_payload(input: PayloadInput) -> String;

pub fn classify_ciphertext(text: String) -> CiphertextKind; // Known(format) | Unknown(prefix) | NotCiphertext
pub fn safe_link(url: String, ctx: LinkCtx) -> LinkVerdict;  // §6.4
pub fn safe_attachment_url(url: String) -> bool;             // §6.5
```

Nodes are plain structs/enums (flutter_rust_bridge maps enums with fields to Dart sealed classes):
`Text`, `Strong`, `Underline`, `Emphasis`, `Strike`, `Spoiler`, `InlineCode`, `CodeBlock{lang?, text}`,
`Link{url, text}` (url already safe), `Mention{name, me}`, `RoleMention{id}`, `ChannelMention{id}`,
`CustomEmoji{name, id, animated}`, `Timestamp{seconds, style}`, `LineBreak`, and line blocks `Heading{level}`,
`Subtext`, `ListItem{ordered, level, n}`, `Quote`. Role, channel and emoji ids are resolved in Dart (they need the
database: an unknown channel shows `#unknown-channel`, never its name; an unknown role `@deleted-role`; an unknown
emoji `:name:`), exactly as markdown.js's resolvers. Custom emoji images are only loaded from this server's emoji URLs
(the resolver's), never from the message.

### 6.3 Rules to match (public/js/markdown.js, all 222 lines)

The port is line for line; the tests (§6.8) make any difference visible. In order:

1. Code blocks ```` ```lang\n…``` ```` (lang `[a-zA-Z0-9_+-]{1,20}`), then inline code `` `…` `` (no newline): their
   content is never formatted.
2. Custom emoji `<a?:name:id>` (name `[A-Za-z0-9_]{2,32}`, id `[a-z0-9]{6,40}`), role mentions `<@&id>`, channel
   mentions `<#id>`, timestamps `<t:seconds(:style)?>` with styles `tTdDfFR` (formatting in Dart with `intl`, R
   relative).
3. Links: `URL_RE = /\bhttps?:\/\/[^\s<]+[^\s<.,:;"')\]!?]/g` exactly (no other schemes become links, ever; there is
   no `[text](url)` syntax).
4. Per line, before inline formatting: heading `^(#{1,3}) +(?=\S)`, subtext `^-# +`, bullet `^( {0,8})[-*] +`,
   numbered `^( {0,8})(\d{1,3})\. +` with nesting level `min(2, floor((indent+1)/2))` and the renumbering rule
   (`1. 1. 1.` counts 1 2 3), quote `^> ` one line and `^>>>( |$)` the rest of the message.
5. Inline, within one line: `**bold**`, `__underline__`, `*em*` (not after `*`), `_em_` (word-boundary rule),
   `~~strike~~`, `||spoiler||`, `@name` mentions (`[a-zA-Z0-9_.]{2,24}` after start or whitespace; `everyone`,
   `channel`, `here` only when `everyone` is allowed; `me` when it is the reader or a special mention).
6. Inline mode (replies, previews): line markers dropped, bullets as "• ", numbers as "n. ", lines joined by spaces.
7. Line breaks between rows: the web's `gap` rule (no break next to a block unless a blank line was typed).
8. Jumbo: only emoji (Extended_Pictographic, Emoji_Component, ZWJ, VS16, whitespace), no digits/#/*, at most 27,
   custom emoji counting as one.

Differences from the web that are on purpose: none in M4. If one is ever needed it is listed in the crate's
`RULES.md` with the reason, like `cindrly-keys/POLICY.md`.

### 6.4 Link filter (`safe_link`)

What a tap on a link may do. The web relies on the browser for some of this (`target=_blank rel=noopener`); the app
has to decide itself:

- Only `http` and `https` URLs that `URL_RE` produced exist as links (§6.3); `safe_link` re-checks anyway and returns
  `Open(url)`, `Confirm(url, host_label)` or `Refuse`.
- Refuse: credentials in the URL (`user:pass@`), control or bidi/box characters (`linkpreview.js SNEAKY`), length
  > 2048, a host that fails to parse.
- Confirm (a sheet "Open link? <host> — <full url>" with "Open" and "Copy link"): every link whose shown text is not
  exactly its URL is impossible by construction, so confirmation is for **hosts that can pass for others**: mixed
  ASCII/non-ASCII in the written host (the linkpreview.js rule), punycode `xn--` labels (show the Unicode and the
  punycode), raw IP addresses, `http://` (not https). Plain https links to ordinary hosts open directly, as on the
  web.
- Links to this server's own origin that are invite or message links (`/invite/…`, `/#m/<id>`, `#c/<id>`) open inside
  the app (L5, jump to message, channel) instead of the browser.
- `host_label` is computed from the URL (`hostLabel()`), never from the message.

### 6.5 Attachment URL filter

`safe_attachment_url` is `attachments.js isUploadUrl`: `^/uploads/[a-z0-9]+(\.[a-z0-9]{1,8})?$` (case-insensitive),
resolved against the session's origin only. `clean_payload` applies `cleanFiles` (≤ 100 entries, name ≤ 255, type ≤ 100,
size ≥ 0, thumbnail dropped if its URL fails, alt text without control characters ≤ 1000, `sp` only 1). The downloader
(MESSAGES) refuses any URL that did not come out of `clean_payload`. Link-preview images are base64 inside the payload
(`cleanImg`: WebP/JPEG magic bytes, ≤ 16 KiB, sides 1–400) and are never fetched.

### 6.6 Images to send (`prepare_image`, same crate family)

A sibling crate `apps/core/crates/cindrly-image` (owned with cindrly-render by MESSAGES) exposed as
`cindrly-ffi/src/api/media.rs prepare_image(bytes, mime) -> PreparedImage {bytes, mime, w, h, thumb: Option<Thumb>}`,
matching `media.js`: resize when larger than 1.2 MiB or 2560 px on the long side, thumbnail at 480 px (quality 0.72)
when the image is larger than 624 px or 150 KiB, GIF and SVG untouched (SVG is sent as a file and never rendered
inline). Two deliberate differences, both stricter:

- **Metadata is always removed**, also when the web would send the file unchanged: JPEG APPn segments other than JFIF
  and ICC (and Adobe for CMYK), PNG `eXIf tEXt zTXt iTXt tIME` chunks, WebP `EXIF`/`XMP ` chunks (with the VP8X flags
  cleared) are dropped losslessly. When the EXIF orientation is not 1, the image is decoded, rotated and re-encoded
  instead, so dropping the tag never turns a photo sideways.
- Re-encoding produces JPEG (quality 86) for opaque images and PNG for images with alpha (the `image` crate has no
  lossy WebP encoder). Readers accept both (web `mediaKind`).

Attachment encryption is `cindrly-crypto::media` (iv‖ct, one random key per file) through the same `api/media.rs`.
Both get fuzz targets (`fuzz/fuzz_targets/prepare_image.rs`, `render_markdown.rs`, `clean_payload.rs`, `safe_link.rs`).

### 6.7 Word filter (content filter): cindrly-filter

`apps/core/crates/cindrly-filter` (owned by TRUST) ports `public/js/wordfilter.js` (438 lines): the folding (NFKC, small
capitals, enclosed letters, accent stripping for Latin/Greek/Cyrillic, invisible characters, confusables with the
"rest of the message suggests a disguise" rule, spelled-out letters, rendered-formatting reading through
cindrly-render, letter runs), whole-word and `*` matching, CJK/Thai/Lao/Khmer/Burmese substring rule, the bounded
cost and `TOO_COSTLY` → treated as matching. API: `filter_check(lists_json, text) -> Verdict {action: none|hide|blur,
by}` and `filter_validate_entry(entry) -> Result`. Vectors come from the real wordfilter.js (§6.8). The list format
and its sealing with the vault key follow `wordfilter-app.js`; sealing/unsealing is `cindrly-crypto::vault` (x1)
through `api/filter.rs`.

### 6.8 Vectors from the real JavaScript

As in M1/M2 (`apps/vectors`):

- `vectors/render-gen.mjs` imports the unchanged `public/js/markdown.js`, `linkpreview.js`, `attachments.js`,
  `disappear.js`, `binding.js` (and `wordfilter.js` for cindrly-filter) under Node, with stub resolvers that return
  fixed emoji/role/channel records, and writes `vectors/out/render.json` (and `filter.json`), each file recording the
  sha256 of every JS file it ran (the drift alarm covers them: a change to markdown.js fails CI until the vectors and
  the crate are updated in the same PR).
- Inputs: the cases in `test/markdown-client.test.js`, `test/linkpreview-client.test.js`,
  `test/attachments-client.test.js`, `test/wordfilter.test.js`, a hand-written edge corpus (nesting, unclosed markers,
  `***`, `_a_b_`, URLs ending in punctuation, `<t:…>` limits, CRLF, lone surrogates, 10 000-character lines), and 2 000
  seeded random strings from an alphabet weighted towards the special characters.
- Comparison: cindrly-render has a test-only `to_web_html(nodes)` serialiser that writes the exact HTML markdown.js
  writes for the same nodes (same class names and attributes, same escaping). Every vector must match byte for byte.
  That checks the AST is complete and right without trusting a second, separate description of the rules.
- `clean_payload`, `safe_attachment_url`, `previewableUrl`/`cleanLinks`, `cleanX`/`deadline`, `isJumbo`,
  `mentionsUser`, `linkedUrls` are compared as JSON values.
- CI: the `core` job runs the render and filter vectors; the drift check reruns `render-gen.mjs` when any of those JS
  files change.

---

## 7. Tests

### 7.1 Goldens on Linux

- Goldens run on Linux only (CI `dart` job on ubuntu, and agents' containers), tagged `golden`
  (`flutter test --tags golden`); other platforms skip the tag. Files live next to the tests:
  `test/<package>/goldens/<screenId>_<formFactor>_<theme>[_<variant>].png`.
- Determinism:
  - The bundled fonts (§4.3) are loaded with `FontLoader` in `test/support/fonts.dart` (`loadAppFonts()`) in
    `flutter_test_config.dart`, so no test renders Ahem boxes or system fonts. Emoji use a test-only monochrome
    Noto Emoji (OFL) at `test/support/fonts/NotoEmoji-Regular.ttf`.
  - Fixed clock (`clock` package, `withClock`), fixed locale `en_US`, fixed time zone (UTC formatting in tests), fixed
    `MediaQuery` (device pixel ratio 1.0 except one 2.0 set per screen, text scale 1.0 and 1.5), animations settled
    (`pumpAndSettle` with a bounded timeout), no network images (avatars are generated initials or fixture bytes).
  - Platform: `debugDefaultTargetPlatformOverride` per form factor (macOS for desktop, iOS and Android for phones), so
    adaptive widgets are covered.
- Matrix per screen: desktop + tablet + phone (where the screen exists) × dark + light, plus one 1.5× text scale and
  the screen's error/empty/offline states. A helper `goldenMatrix(id, builder, states: ...)` in `test/support/golden.dart`
  (SHELL) makes the files; no golden-toolkit dependency.
- Comparator: exact match (tolerance 0). If a Flutter or font update changes pixels, goldens are regenerated in one
  dedicated commit (`flutter test --update-goldens --tags golden`) and the diff images are looked at before committing.
- Fixtures: `test/support/fixtures/` holds a small world (2 servers with categories, a group, 3 DMs, 40 messages with
  every markdown construct, attachments, reactions, replies, a scheduled message, a disappearing one, an unknown-format
  one, an undecryptable one, a held member, a changed key) loaded into an in-memory database through the **real
  reducers**, so fixtures can't drift from what sync writes.

### 7.2 Widget and unit tests

- Controllers: every action with a fake `Session` (in-memory database, fake `ApiClient` transport as M3's tests use,
  fake `KeyRunner`/`TrustPort`).
- Interaction: tap, long-press, swipe-to-reply, keyboard shortcuts (`sendKeyEvent`), drag-to-scroll paging, text
  input, focus traversal, semantics (`meetsGuideline(androidTapTargetGuideline)`, `labeledTapTargetGuideline`,
  `textContrastGuideline`).
- Contrast test for the tokens (§4.2). Layout test for each breakpoint edge (760/761, 1240/1241, sideways phone).
- `test/core/sync_test.dart`'s server-events check keeps working (§8.5).
- The Rust crates: unit tests, vectors (§6.8), fuzz smoke (1 minute per target in CI as today).

### 7.3 The flow test against a real local server

`apps/tools/interop/app-flow.mjs` (SHELL) reuses `tools/interop/lib.mjs startServer` (temporary database, port in
47000–48999, robot check on) and the web client in Chromium (`test/e2e/harness.mjs Person`). It:

1. Starts the server. The web user (Playwright) registers, creates a server, makes an invite link.
2. Runs `xvfb-run -a flutter test integration_test/flow_test.dart -d linux --dart-define=CINDRLY_TEST_SERVER=<base>
   --dart-define=CINDRLY_TEST_INVITE=<link>` (PulseAudio null sink as README says, since flutter_webrtc is linked).
3. The Flutter test drives the real app UI with `tester` (no shortcuts into lib/core): server picker → sign up (robot
   check) → terms → join by invite → open #general → send "hello from the app" → wait for "hello from the web" →
   reply, react, edit, delete → attach an image (fixture with EXIF GPS, checked stripped by downloading it as the web
   user) → open a DM with the web user → d3 both ways → open safety number and accept → sign out.
4. The two sides coordinate **through the chat itself**: the node side watches the web page for the app's messages
   and answers with the next step's message, so there is no side channel to get out of step.
5. Each package adds its steps in `integration_test/steps/<package>.dart` and the matching web side in
   `tools/interop/app-flow/<package>.mjs`; the harness runs them in the order LISTS, MESSAGES, TRUST.

CI: a new job `app-flow` in `.github/workflows/cindrly-native.yml` (ubuntu, after `interop`, same path filters), run
by SHELL's change to the workflow. Only one copy of the server suite or interop runs at a time on an agent machine.

---

## 8. Packages and file ownership

### 8.1 The four packages

| Package | When | Agent-days | Builds |
|---|---|---|---|
| **SHELL** | first, alone | 6–8 | app shell, routing, theme, state layer, contracts, account screens (A1–A10, A12, A14), title bar, settings skeleton, secure-store adapters, TLS pinning, schema v2, the FFI stubs every package fills, golden and flow harnesses, CI |
| **LISTS** | after SHELL, in parallel | 5–7 | L1–L14 |
| **MESSAGES** | after SHELL, in parallel | 8–11 | M1–M13, cindrly-render, cindrly-image, attachments |
| **TRUST** | after SHELL, in parallel | 5–7 | S1–S10, A11, A13, A15, KeyRunner (KeyStore fully wired), cindrly-filter, report/block, terms |

Total 24–33 including 1–2 days of integration (§10), within the M4 budget's upper half.

### 8.2 Strict file ownership

A file belongs to exactly one package. A package changes only files it owns. Paths are under `hearth/apps/` unless
they start with `hearth/` or `.github/`.

**SHELL owns**

- `app/lib/main.dart`, `app/lib/checks.dart` (kept for the hello checks, reachable from Settings → About → Diagnostics)
- `app/lib/app/**` (bootstrap, `AppScope`, `accounts/`, `nav/`, `contracts/`, `errors.dart`, `platform/`)
- `app/lib/ui/**` (theme, tokens, text, icons, layout/form factor, shared widgets: Avatar, PresenceDot, Badge,
  IconBtn, Field, PasswordField, Dialogs/Sheets, Toaster, EmptyState, ErrorView, Skeleton, TitleBar)
- `app/lib/features/auth/**`, `app/lib/features/settings/**` (skeleton, registry, My account, Appearance, Accounts,
  Desktop, About)
- `app/lib/core/api/**`, `app/lib/core/realtime/**`, `app/lib/core/net/**` (new), `app/lib/core/store/**`,
  `app/lib/core/account/**`, `app/lib/core/crypto/**`, `app/lib/core/push/**` and `app/lib/core/calls/**` (hook stubs),
  `app/lib/core/sync/sync.dart`, `app/lib/core/sync/events.dart`, `app/lib/core/sync/registry.dart` (new)
- `app/lib/src/rust/**` (generated; see §8.4), `app/rust_builder/**`, `app/flutter_rust_bridge.yaml`
- `app/pubspec.yaml`, `app/pubspec.lock`, `app/analysis_options.yaml`, `app/assets/**`
- `app/linux/**`, `app/windows/**`, `app/macos/**`, `app/ios/**`, `app/android/**`
- `app/test/support/**`, `app/test/flutter_test_config.dart`, `app/test/shell/**`, `app/test/core/**` (existing M3
  tests), `app/test/widget_test.dart`
- `app/integration_test/app_test.dart`, `app/integration_test/flow_test.dart`, `app/integration_test/support/**`
- `core/Cargo.toml` (workspace), `core/Cargo.lock`, `core/crates/cindrly-crypto/**`, `core/crates/cindrly-ffi/Cargo.toml`,
  `core/crates/cindrly-ffi/src/lib.rs`, `core/crates/cindrly-ffi/src/api/mod.rs`, `.../api/proto.rs`,
  `.../api/smoke.rs`, `.../api/net.rs` (new: `cert_spki_sha256`), `core/crates/cindrly-ffi/include/**` (C ABI),
  `core/crates/cindrly-bot/**`, `core/crates/cindrly-vec/**`, `core/fuzz/Cargo.toml` and `core/fuzz/smoke.sh`
- `tool/**` (incl. new `tool/fonts.sh`), `tools/headless/**`, `tools/interop/*.mjs` (incl. new `app-flow.mjs`),
  `tools/interop/package*.json`
- `.github/workflows/cindrly-native.yml`
- `apps/README.md`, `hearth/docs/NATIVE-APPS-PLAN.md`, `hearth/docs/native-design/m4-ui-spec.md` (this file)

**LISTS owns**

- `app/lib/features/servers/**`, `app/lib/features/channels/**`, `app/lib/features/dms/**`,
  `app/lib/features/friends/**`, `app/lib/features/profile/**`, `app/lib/features/home/**`,
  `app/lib/features/invites/**`, `app/lib/features/members/**`
- `app/lib/core/lists/**` (queries, `ListsActions` implementation, notify levels, read markers, presence/status,
  profile/avatar upload)
- `app/lib/core/sync/reducers/lists.dart`
- `app/test/lists/**` (incl. goldens), `app/integration_test/steps/lists.dart`, `tools/interop/app-flow/lists.mjs`
- `hearth/docs/native-design/m4-status-lists.md`

**MESSAGES owns**

- `app/lib/features/messages/**`, `app/lib/features/composer/**`, `app/lib/features/attachments/**`
- `app/lib/core/messages/**` (history paging, outbox, edit/delete, reactions, typing, uploader, downloader, cache,
  disappearing timers, render cache)
- `app/lib/core/sync/reducers/messages.dart`
- `core/crates/cindrly-render/**`, `core/crates/cindrly-image/**`, `core/crates/cindrly-ffi/src/api/render.rs`,
  `core/crates/cindrly-ffi/src/api/media.rs`
- `core/fuzz/fuzz_targets/{render_markdown,clean_payload,safe_link,prepare_image,attachment}.rs`
- `vectors/render-gen.mjs`, `vectors/out/render.json`
- `app/test/messages/**`, `app/integration_test/steps/messages.dart`, `tools/interop/app-flow/messages.mjs`
- `hearth/docs/native-design/m4-status-messages.md`

**TRUST owns**

- `app/lib/features/safety/**` (S1–S5, S10, A15), `app/lib/features/moderation/**` (S6, S7, S8, A11/S9, A13)
- `app/lib/core/trust/**`, `app/lib/core/keys/**` (KeyRunner, persistence), `app/lib/core/filter/**`,
  `app/lib/core/moderation/**` (report, block)
- `app/lib/core/sync/reducers/trust.dart`
- `core/crates/cindrly-keys/**`, `core/crates/cindrly-filter/**`, `core/crates/cindrly-ffi/src/api/keys.rs`,
  `core/crates/cindrly-ffi/src/api/trust.rs`, `core/crates/cindrly-ffi/src/api/filter.rs`
- `core/fuzz/fuzz_targets/filter_check.rs`, `vectors/keys-*.mjs`, `vectors/filter-gen.mjs`, `vectors/out/filter.json`
- `app/test/trust/**` (the headless client's `tools/headless/test/trust_test.dart` stays SHELL's)
- `app/integration_test/steps/trust.dart`, `tools/interop/app-flow/trust.mjs`
- `hearth/docs/native-design/m4-status-trust.md`

**Shared files, by line** (each package edits only its own lines; git merges line-disjoint edits):

- `docs/native-design/server-events.md` and `app/lib/core/sync/events.dart`: SHELL first relabels every deferred M4
  event with its package (`M4 LISTS`, `M4 MESSAGES`, `M4 TRUST`, §8.5) and fixes the stale milestone labels (voice is
  M6 and notifications M5 in the plan). Afterwards a package changes only the rows labelled with its name.
- `core/fuzz/Cargo.toml` `[[bin]]` entries: SHELL adds the entries for every target named above in phase A (with
  stub bodies that call the stub APIs), so the packages only fill target files.

Anything else a package needs to change (a dependency, a table, a contract, a platform file) is a **request to SHELL**:
the package writes it in its status file under "Requests", and the SHELL maintainer (or the integrator in §10) makes
the change in its own small commit on the integration branch. A package never edits a file it does not own, even to
fix a typo.

### 8.3 What SHELL provides before the parallel work starts

All in `app/lib/app/contracts/` unless noted. These are the only types packages may import from each other's areas;
a package never imports another package's `features/` or `core/<package>/` directory.

```dart
/// One signed-in account (§5.3).
abstract class Session {
  String get accountKey;
  Uri get origin;
  String get userId;
  ApiClient get api;
  CindrlyDatabase get db;
  Account get account;
  Sync get sync;
  ServerClock get clock;                          // server-corrected now(), from serverNow
  ValueListenable<ServerConfig> get config;       // /config, refreshed on config:update
  ValueListenable<ConnectionStatus> get connection;
  ValueListenable<Map<String, Presence>> get presence;   // from user:presence (Sync)
  Stream<TypingEvent> get typing;                        // from typing (Sync)
  UserDirectory get users;                        // names, avatars, nicks (query over Users/Members)
  Registries get registries;                      // below
  T service<T extends Object>();                  // package services registered at session start
}

/// Where the app is (§3.5) and how to move.
sealed class NavLocation { ... }
abstract class Nav { ValueListenable<NavLocation> get location; void go(NavLocation l); void back(); void openOverlay(NavLocation l); }

/// Extension points packages register into at session start (package `register(Session)` functions,
/// called from lib/app/bootstrap.dart in a fixed order).
class Registries {
  final RouteRegistry routes;                 // overlay NavLocations -> page builders (profile, safety, settings sections)
  final SettingsRegistry settings;            // sections in §2.6
  final UserActionRegistry userActions;       // profile card / member / friend row menu items
  final MessageActionRegistry messageActions; // message menu items (Report)
  final HeaderSlotRegistry headerSlots;       // conversation header: encryption badge (TRUST), call button (M6)
  final ComposerGateRegistry composerGates;   // can block sending with a reason (TRUST)
  final MessageDecoratorRegistry decorators;  // per-message flags (binding mismatch, blocked author)
  final GateRegistry appGates;                // full-screen gates in order: terms (TRUST), welcome (TRUST)
}

/// Trust, for display. TRUST implements; SHELL ships a stub that says "unknown".
abstract class TrustPort {
  Stream<UserTrust> watchUser(String userId);            // ok | unverified | keyChanged | awaitingVerify
  Stream<ConversationTrust> watchConversation(ConversationRef c); // badge + composer gate reason
  Stream<bool> watchHeld(String serverId, String userId);
  Stream<BindingFlag?> bindingFlag(String messageId);
}
abstract class TrustActions { Future<void> openSafetyNumber(String userId); }

/// Blocking and reporting. TRUST implements; LISTS and MESSAGES call.
abstract class ModerationActions {
  Future<void> block(String userId); Future<void> unblock(String userId);
  Future<void> report({String? messageId, String? userId});
  Stream<bool> isBlocked(String userId);
}

/// The word filter. TRUST implements; MESSAGES asks per message.
abstract class ContentFilterPort { FilterVerdict check(String messageId, String text, String? serverId); Listenable get changed; }

/// List-side actions others need (open a DM from a profile card in the message list, mark read).
abstract class ListsActions { Future<void> openDm(String userId); Future<void> markRead(ConversationRef c, String messageId); }

/// Shared dialogs.
abstract class StepUp { Future<StepUpProof?> ask(BuildContext c, {required String reason}); } // A8
```

In `app/lib/core/account/account.dart` (SHELL refactor, phase A):

- `sealChannel`, `sealDm` (§5.5); `openChannel`/`openDm` return the full `Opened` (§2.4) with the payload JSON.
- An injected `GroupKeys` interface (`int? currentEpoch(serverId)`, `Uint8List? key(serverId, epoch)`,
  `Future<void> onKeyState(Map state)`); SHELL moves today's DB-backed code into `LegacyGroupKeys` so everything
  keeps working until TRUST's `KeyRunner` replaces it.
- `onSignedOut`, `logout`, `stepUp`, `register`, `login` unchanged in behaviour.

In `app/lib/core/store/database.dart`: **schema v2 with a migration from v1**, containing every table M4 needs
so no package edits it:

| Table | Change | Writer |
|---|---|---|
| Meta | unchanged; keys `keys.state` (TRUST), `nav.last`, `terms.accepted` | per key |
| Users | + `avatar`, `status`, `customStatus`, `bot` | LISTS reducer |
| Servers | + `kind` (server/group), `icon`, `position` | LISTS |
| Channels | + `categoryId`, `topic`, `json` (perms, slow mode, timer) | LISTS |
| Categories | new: `id, serverId, name, position` | LISTS |
| Members | + `roles` json, `joinedAt` | LISTS |
| Dms | + `hidden`, `groupId` (null for 1:1) | LISTS |
| Messages | + `payload` (clean_payload JSON), `reactions` json, `expiresAt`, `pending`, `nonce`, `state` (ok/failed/unknownFormat), `bindingFlag`, `sch` | MESSAGES (reducer + outbox) |
| Outbox | new: `nonce, conversationId, kind, payload, state, attempts, error, createdAt` | MESSAGES |
| Uploads | new: `id, localPath, size, offset, sha256, serverId, key, state` | MESSAGES |
| Drafts | new: `conversationId, text, replyTo` | MESSAGES |
| FileCache | new: `url, path, bytes, lastUsed` | MESSAGES |
| ReadStates | unchanged | LISTS |
| NotifyPrefs | new: `target, level` | LISTS |
| Relationships | unchanged | LISTS (blocks via TRUST's action, row written by the LISTS reducer from `relationship:update`) |
| Pins | kept for migration only; TRUST moves pins into `KeyStore` state | TRUST |
| GroupKeys | **dropped** in v2: group keys stay in memory (`KeyStore`), as secure.js and the M2 review fix ("group keys are session-only and never stored"); messages are stored opened, so history still reads offline | — |
| WordFilters | new: `scope` (me / serverId), `sealed`, `json`, `enabled`, `action` | TRUST |

In `app/lib/core/sync/`: `sync.dart` keeps ordering, tombstones and bootstrap, and dispatches each event to the
reducer registered for it in `registry.dart`; SHELL moves today's 21 reducers into `reducers/lists.dart`,
`reducers/messages.dart`, `reducers/trust.dart` unchanged (with their tests passing), then those files belong to the
packages. `Sync` exposes `presence` and `typing` as listenables/streams.

FFI stubs (phase A, so the generated Dart API is fixed before parallel work and codegen output does not change
afterwards): `cindrly-ffi/src/api/{render,media,trust,filter,net}.rs` with the **final signatures** of §6.2, §6.6, §6.7
and the TRUST additions below, bodies returning `Err("not built yet")` or empty values; crate skeletons
`cindrly-render`, `cindrly-image`, `cindrly-filter` with their external dependencies already declared (so `Cargo.lock`
is settled), workspace members, and the generated bindings committed.

TRUST's FFI additions, as stubs in `api/trust.rs` / `api/keys.rs` (TRUST fills them):
`KeyStore.safety_number(user_id) -> Result<Vec<String>, String>` (refuses when own keys are not proven),
`KeyStore.awaiting_verify(user_id) -> bool`, `KeyStore.held_back(server_id, user_id) -> bool`,
`KeyStore.is_held(server_id, user_id) -> bool`, `KeyStore.user_trust(user_id) -> UserTrust`.

Also SHELL, phase A: `test/support/` (fake Session builder, fixtures loader, `goldenMatrix`, fonts), the flow harness
(`flow_test.dart` running the steps files, `app-flow.mjs`) with SHELL's own steps (server picker, sign-up, terms
placeholder gate, sign-out), the CI job.

### 8.4 Generated bindings and parallel branches

`lib/src/rust/**` and `frb_generated.*` are regenerated by `flutter_rust_bridge_codegen`, never hand-merged. Because
SHELL fixed every M4 signature in phase A, filling a body does not change generated code. If a package must change a
signature, it is a contract change: request it from SHELL (§8.2), which changes the stub, regenerates and commits on
the integration branch; the packages rebase. CI's drift check catches a forgotten regeneration.

### 8.5 Server events by package

| Package | Events (M4) |
|---|---|
| LISTS | `server:add/update/remove`, `member:add/remove/nick`, `channel:create/update/delete`, `user:update` (profile part), `relationship:update`, `read:update`, `notify:update`, `notify:settings`, `rail:update`, `membership:update`, `timeout:update`, `user:activity` (stored, shown as status text later) |
| MESSAGES | `message:new/update/delete/delete-bulk`, `dm:message/update/delete/cleared`, `reaction:update`, `disappear:update`, `scheduled:update/remove` (only to show a web user's own scheduled items: deferred to P1 unless trivial), `thread:update` (count badge), `poll:update` (question text only) |
| TRUST | `keys:state`, `user:update` (keys part, through `KeyRunner`), `wordfilter:changed`, `server:wordfilter` |
| SHELL | `session:revoked`, `flood`, `config:update`, `server:maintenance`, `server:restarting`, `user:presence`, `typing` |

Events left deferred stay labelled with their real milestone (M5 push, M6 calls, P1–P4, M8 admin).

### 8.6 TRUST: wiring KeyStore fully (the M2/M3 open items)

- **Persisted state:** `KeyRunner` writes `KeyStore.exportState()` to `Meta('keys.state')` (encrypted database) after
  every event batch that changed it (debounced 500 ms) and on app pause/exit; reads it into `KeyStore(storedState:)`
  at session start. A stored state without schema or trust record is refused by the crate (M2 fix): then the account
  starts from empty pins and A15 says so.
- **Event loop:** `/bootstrap` key states, `keys:state`, `server:add/update/remove` (members, `memberIds`, key epoch),
  `user:update` keys, DM list changes → the matching `KeyStore` calls; returned actions are executed in order with
  one in flight per server (secure.js job loop, now `JobRun`/`ReadyRun` in the crate), timers through a `Clock` that
  tests fake, retries and refetches as the actions say.
- **Rotations:** after a leave or kick seen in `server:update`, the crate decides; `KeyRunner` calls
  `POST /servers/:id/keys/rotate` / `share` / `bad` / `keys/self` with the bytes the crate made and reports
  `rotate_done`/`rotate_failed`/`share_done` back. The flow test kicks a member from the web side while only the app
  is online and checks the web user reads the next message (plan risk 3).
- **Account handoff:** `Account.takeKeyState` goes away; the `GroupKeys` contract is implemented by `KeyRunner`.
- **Call checks:** `check_sdp` stays exposed for M6; nothing calls it in M4.
- **Not built in M4:** photo tags and chat backgrounds (POLICY K-5/K-6) stay P1/P2.

---

## 9. Hooks for M5 and M6

Only seams, no behaviour:

- `lib/core/push/push_hook.dart` (SHELL): `abstract class PushHook { Future<void> register(Session s); Future<void> unregister(Session s); }`
  with a no-op implementation; Settings → Notifications has an empty "System notifications" slot (LISTS registers
  the section, M5 fills the slot); `AppLifecycleListener` events are already routed to `Session.onPause/onResume`
  (resume refetches `/bootstrap`, which M5's exit criterion needs).
- `lib/core/calls/call_hook.dart` (SHELL): `abstract class CallHook { Widget? headerButton(ConversationRef c); Widget? voiceChannelRow(ChannelRow r); }`
  returning null; voice channels are visible and disabled; `HeaderSlotRegistry` has the call slot; the phone shell
  reserves the call bar position (`#m-callbar`) as an empty widget.
- The tray (Windows), menu bar icon (macOS) and start-at-login settings are present as disabled rows labelled
  "Coming in a later update" only on desktop.

---

## 10. Order of work and exit checklist

1. **SHELL (phase A)** on the integration branch: contracts, schema v2 + migration test, sync split, Account
   refactor, FFI stubs + regenerated bindings, theme and fonts, shells for the three form factors with placeholder
   panes, title bar, auth screens A1–A10/A12/A14, settings skeleton, secure-store adapters, TLS pinning, test support,
   flow harness and CI job. Exit: `flutter analyze`, `flutter test` (goldens for SHELL's screens), `cargo fmt`,
   `clippy -D warnings`, `cargo test --locked`, `dart format` (not `lib/src/rust`), the M3 interop and the new flow
   test (sign-up → sign-out) all pass.
2. **LISTS, MESSAGES, TRUST in parallel**, each on its own branch from phase A, touching only owned files (§8.2),
   each with its goldens and flow steps. Requests to SHELL are batched and landed on the integration branch daily.
3. **Integration (1–2 days):** merge in the order LISTS, TRUST, MESSAGES; regenerate bindings if any request changed a
   signature; run the whole flow; fold the three status files into the plan's M4 status note.
4. **Owner:** daily use of the Linux or Windows build against the real server; the internal Android build from CI on
   the owner's phone.

M4 is done when:

- [ ] Every screen in §2 exists with its states, and has goldens for desktop, tablet and phone (where it exists) in
      dark and light.
- [ ] Safety numbers (S1), the key-change warnings (S2), held members (S3) and the TOFU certificate screens (A2, A3)
      have goldens and widget tests.
- [ ] cindrly-render and cindrly-filter match their JS vectors byte for byte; fuzz targets run clean.
- [ ] `KeyStore` state survives restarts; a rotation after a kick done by the app is read by the web client in the
      flow test.
- [ ] The flow test (§7.3) passes in CI.
- [ ] No WebView, no secret in any log line (a test greps captured logs of the flow for the password, token and key
      material), no trust decision outside Rust.
- [ ] The owner has used the desktop build daily for a week and the Android internal build is installed.
