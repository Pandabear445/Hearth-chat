# M4 status: MESSAGES

Package MESSAGES of M4 (see `m4-ui-spec.md` §8.2). It is on the branch `claude/native-m4-messages`, based on the
SHELL commit `a7f6a96`. This file says what the package does, how it is tested, which shared files it touched, what
it still lacks, and what it needs from SHELL.

## What it does

**Rust: `cindrly-render`** (new crate, `core/crates/cindrly-render`)

- Ports these web functions with no change in behaviour:
  - `markdown.js`: the markdown tree, mentions, timestamps and jumbo emoji.
  - The link filter `safeLink`.
  - `linkpreview.js`: link cards.
  - `attachments.js`: `cleanFiles` (its upload-URL check lives in `cindrly-crypto::files`).
  - `disappear.js`: timers and deadlines.
  - `binding.js` and `secure.js`: building payloads and `cleanPayload`.
- The vectors come from the real JavaScript. `vectors/gen-render.mjs` runs the web modules in Node and writes
  `vectors/out/render.json`. That file holds 4352 render cases, 2784 text cases, 610 URLs, 75 timer cases, and more.
  The crate's tests replay every vector.
- Source hashes guard against drift: if one of the web files changes, the generator and `run-gens` catch it.
- Called through `cindrly-ffi/src/api/render.rs`:
  - `renderMarkdown`, `isJumbo`, `readableTokens`.
  - `cleanPayload`, `buildPayload`, `classifyCiphertext`.
  - `safeLink`, `safeAttachmentUrl`.

**Rust: `cindrly-image`** (new crate)

- `prepare_image` does the following:
  - Decodes with limits on pixel count and size.
  - Applies the EXIF orientation.
  - Drops all metadata (EXIF, GPS, comments, text chunks). A JPEG that needs no turning or resizing loses only its
    metadata segments, with its picture bytes kept as they are; anything else is re-encoded.
  - Resizes to the web's maximum edge.
  - Makes the thumbnail.
- Also provides `sealFile` / `openFile`.
- Called through `cindrly-ffi/src/api/media.rs`.

**Fuzz targets**

- `render_markdown`, `clean_payload`, `safe_link`, `prepare_image`, `attachment`.
- A 45 s smoke run of each target found no crashes.

**Dart core** (`app/lib/core/messages/**`, `app/lib/core/sync/reducers/messages.dart`)

- **Reducers.** They handle these events: `message:new/update/delete(-bulk)`, `dm:message/update/delete/cleared`,
  `reaction:update`, `disappear:update`.
  - Every row goes through `cleanPayload` in Rust and is stored in cleaned form, with its state: ok, failed, or
    needs a newer app.
  - They also store the binding mismatch flag and the scheduled flag.
  - The deadline is the earlier of the server's and the payload's.
- **History** (`history.dart`): paging older and newer, and jump-around. Gaps are dropped, and timer events are
  kept.
- **Outbox** (`outbox.dart`):
  - Sends c2 channel messages, d3 DMs (d2 fallback in `Account`) and group chats.
  - The pending copy shows at once.
  - It retries on network errors and 429/5xx. Other errors leave a "Couldn't send" row with Retry and Delete.
  - It sends `ttl` only when the timer is known. It also sends mentions and `@everyone` the way the web does.
  - It handles edit, delete and react.
- **Typing** (`typing.dart`): the web's 3 s and 1 s throttles. A "typing" indicator shows for 6 s.
- **Files** (`files.dart`):
  - Staging runs `prepare_image` for images (GIFs are kept as they are), then `sealFile`.
  - Uploads of 8 MiB or less use the simple multipart route. Larger uploads use the resumable one, which picks up
    from the server's offset.
  - Only ciphertext is cached on disk. Decrypted files are kept in memory only.
- **Sweep**: removes messages past their deadline.

**UI** (`features/messages`, `features/composer`, `features/attachments`)

- **Conversation pane** for channels, DMs, group chats and jump-to-message, registered as `panes.main`.
- **Header**: shows the registry's encryption and call slots, the member toggle, and "Mark as read".
- **Message list**:
  - 7-minute grouping, day dividers, a "New messages" line and the unread bar.
  - Timer change lines.
  - "Jump to present" and the welcome block.
- **Rows**:
  - Hover toolbar, right-click menu, phone long-press sheet and swipe-to-reply.
  - Reactions with a picker, replies, edited marks, the countdown and the scheduled flag.
  - The binding flag, read through `TrustPort`.
  - The word filter, read through `ContentFilterPort`.
  - Polls, shown read-only.
  - Link cards.
  - These placeholders:
    - "needs a newer version" with "Learn more".
    - "could not be decrypted".
    - "waiting for the key".
- **Markdown** is drawn from the Rust tree. Spoilers are covered until tapped, and a covered spoiler cannot be
  tapped through or read out.
- **Links**: every tap goes through `safeLink`. The result opens the link, asks first (showing the host and the
  punycode), handles it inside the app, or refuses it.
- **Composer**:
  - Saves drafts.
  - Shows the reason from composer gates.
  - Suggests `@mentions`.
  - Shows reply and edit bars.
  - Enter sends on desktop and Shift+Enter adds a new line.
  - Up edits your last message and Esc cancels.
  - Attaching files lets you add alt text and mark a file as a spoiler.
- **Attachments**: an image grid, an image viewer (zoom, arrows, Save, alt text), and file cards with download.

## Tests

| What | Where | Count |
|---|---|---|
| Render vectors, payloads, links, timers | `core/crates/cindrly-render` (`cargo test --locked`) | every vector in `render.json` |
| Render and image unit tests | `core/crates/cindrly-render` (17 tests that also replay the vectors), `core/crates/cindrly-image` (6: JPEG metadata, a turned photo, resize and thumbnail, PNG text chunks, WebP chunks, odd inputs), `cindrly-ffi` api/render.rs (1) | 24 |
| Service tests | `app/test/messages/core_test.dart` | 18: reducers, history, outbox, typing, attachments (a real PNG with a text chunk), the sweep, drafts |
| Widget tests | `app/test/messages/widgets_test.dart` | 12: history and grouping, placeholders, sending, reply/Escape/Up-to-edit, reactions, the link sheet, composer gates, typing and timer lines, failed sends, phone sheet and swipe, DMs, tap-target labels |
| Goldens (Linux) | `app/test/messages/goldens/` | 24: `messages-channel` (every form factor and theme, plus 1.5× text), `messages-dm`, `messages-files`, `messages-placeholders`, `composer-reply` |
| Flow test | `app/integration_test/steps/messages.dart` and `tools/interop/app-flow/messages.mjs` | In #general of the web user's server: the app sends, the web user answers, the app reacts, edits and deletes. The web client checks that each change arrives. A local run of `node app-flow.mjs` passed (sign-up, every MESSAGES stage, sign-out and sign-in, 77 s with the Linux build cached). |

The MESSAGES tests load the built Rust core: `CINDRLY_FFI_LIB`, else `core/target/{release,debug}`. The CI job
builds `cindrly_ffi` before `flutter test` (see the shared edits below).

The flow run found two bugs that the fakes could not show, and both are fixed. First, the long-press sheet
overflowed a short window, so Delete could not be reached; it now scrolls. Second, the composer saved its draft into
a database that sign-out had already closed.

Running the widget tests taught one rule. Sync's queue and the history loads start in the test's fake time, so a test
lets real time and fake time take turns (`drain`) and closes its session itself before it ends (`finish`). A
`runAsync` that waits on that queue never returns.

## Shared files this package touched

Each edit is small and only adds. SHELL should review them and land them on the integration branch.

- `app/lib/core/api/transport.dart`: added the getter `HttpClient get client`. Uploads and downloads are binary and
  use the same pinned client.
- `app/lib/core/sync/events.dart` and `docs/native-design/server-events.md`: `reaction:update` and
  `disappear:update` are now marked handled. These are MESSAGES' own rows.
- `app/test/core/sync_test.dart`: the deferred-events example now uses `pin:update` instead of `reaction:update`,
  because MESSAGES now handles `reaction:update`.
- `app/pubspec.yaml` / `pubspec.lock`, plus the generated plugin registrants for Linux, macOS and Windows: added
  `file_selector: 1.0.3` for picking files to attach.
- `.github/workflows/cindrly-native.yml`: the Linux job builds `cindrly_ffi` before `flutter test`.
- `app/lib/src/rust/api/render.dart`: regenerated with `flutter_rust_bridge_codegen`. Only doc comments changed.
- Deviation: the vector generator is `vectors/gen-render.mjs`, not `render-gen.mjs` as §8.2 names it. The new name
  matches the other generators, so `run-gens` and the drift check pick it up.

## Gaps

- **DM timers.** The disappearing timer of a DM is only known from a `dm:message` or `disappear:update` this device
  saw. Until then the app sends no `ttl` and the server applies its own. See the requests below.
- **Read-only channels.** The composer does not check channel permissions before sending. A server 403 shows as a
  "Couldn't send" row. See the requests below.
- **Notification level.** The header has no notification-level button. It belongs to LISTS and needs a slot. See
  the requests below.
- **Mentions.** Only `@username` and `@everyone` are matched. Role mentions are not in M4.
- **Custom server emoji** show as `:name:` text.
- **Polls** are shown but cannot be voted on ("Vote in a newer app").
- **Edit, delete and react** are sent directly, not queued in the outbox. Offline, they fail with a toast.
- **Thread replies** are left out of the main list. A jump to one shows it with an "in a thread" tag.
- **Flow test coverage.** It does not cover attachments or DMs yet; widget and service tests cover them.
- **Flow test without LISTS.** Until LISTS' steps open Flow, the step joins with the invite through the server's
  join route (it still uses the app's own API client and sync).
- **Flow test without a server key.** If the server key never reaches the app, the step reports
  `FLOW messages: skipped (...)` and does not fail.

## Requests to SHELL

1. **Origin in the render contexts.** Add the account's origin to `PayloadCtx` (for link previews) and to the
   places that build `LinkCtx`. `cindrly-render` takes it, but the FFI `PayloadCtx` has no field for it yet. The
   gap is noted in `core/crates/cindrly-render/RULES.md`.
2. **The DM timer.** Expose each DM's disappearing timer from the bootstrap or DM rows, for example a `disappear`
   column on `Dms` filled by the LISTS reducer. Then the outbox can send `ttl` for DMs without having seen an event
   first.
3. **Channel permissions.** Give the composer a way to know a channel is read-only, for example a
   `canSend(ConversationRef)` on a port or a composer gate that LISTS registers. Then the composer can say why
   before sending, instead of showing a failed row.
4. **A header slot for the notification level.** Add a `HeaderSlot.notifications` (or similar) that LISTS fills.
   The conversation header already builds the registry's slots.
5. **Land the shared edits listed above**, in particular the CI step that builds `cindrly_ffi` before
   `flutter test`. Without it, the MESSAGES tests cannot load the Rust core.
