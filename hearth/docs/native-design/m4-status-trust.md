# M4 status: TRUST

Package TRUST of the M4 native app (`m4-ui-spec.md` §2.5, §8). Branch `claude/native-m4-trust`, from
`claude/exciting-mendel-5c0wen` (SHELL's phase A). Owned files only, except the shared-file edits listed under
"Requests", which are small and additive.

## What is done

### Rust core

- **cindrly-filter**: a port of `public/js/wordfilter.js` (fold, readings as typed, entries and their limits,
  `parseList`, the matcher with its cost budget and `TOO_COSTLY`, the own list's clean-up and padding). Checked
  against `vectors/out/filter.json`, which `vectors/gen-filter.mjs` makes from the web's own module (limits, fold,
  wordsOf, parseEntry, parseList and 3110 find cases, including a too-costly one).
- **cindrly-ffi `api/filter.rs`**: `WordFilter` (lists `[{by, action, words}]`, the own list first, hiding wins),
  `filter_parse_list`, `filter_try`, `filter_validate_entry`, and `filter_seal` / `filter_unseal`. Sealing derives
  the personal vault key from the identity key in Rust (`cindrly_crypto::blobs`), as `wordfilter-app.js` does with
  `E2EE.sealVault(…, 'wordfilter', me.id, body)`.
- **cindrly-ffi `api/keys.rs`**: the display queries the screens need: `safety_view` (numbers from the keys this
  device proved, never from a server record of you; changed, vouch, madeTheLink, meAwaiting), `accept_user`,
  `user_trust`, `trust_summary`, `servers_with` (alongside the existing `awaiting_verify` and `is_held`). Also what the KeyRunner
  needs: `adopt_signing_key` (proves the own keys), `group_key`, `take_missing`, `serve_pq_batch`, `user_fetched`.
- Fuzz target `filter_check` covers check, try, parse and validate.

### KeyStore wired into the app (plan §6's M2/M3 open items)

- `core/keys/key_runner.dart`: the **KeyRunner** is the account's `GroupKeys` from session start. It replaces
  LegacyGroupKeys and `Account.takeKeyState`'s in-memory unwrapping. It carries out cindrly-keys' actions:
  rotation and share jobs (`/keys/rotate`, `/keys/share`, then rotateDone, rotateFailed or shareDone, then jobDone),
  keep-for-myself, bad-key reports, the backup and maintain timers, user and post-quantum lookups (served and
  retried), the batched `/users/pq-keys` check, server refreshes, key warnings, and needPassword.
- The key manager's state (`exportState`, which holds no secrets) is written to `Meta('keys.state')` 500 ms after a
  change and on session close. `SessionManager.open` hands it to `KeysTrustPolicy` when the account opens, so pins
  and held lists survive a restart. A refused stored state opens fresh (`storedStateRefused`).
- Servers (members, voice channels) and DMs go to the key manager from the database, and again on `server:*`,
  `member:*`, `channel:*`, `dm:*`, `group:*` and each /bootstrap. User records go in through `KeysTrustPolicy.feed`.
- `check_sdp` stays exposed and unused here (calls are M6).

### Screens (all trust decisions are the key manager's; the UI shows them)

| ID | Where | Notes |
|---|---|---|
| S1 | `features/safety/safety_number_page.dart` (route `SafetyLocation`) | 12 groups of 5, 3 columns on phones and 4 wider, mono. The web's titles, warnings, buttons and the three vouch sentences. |
| S2 | header badge (HeaderSlot.encryption), composer gate | "Key changed" in a DM; the composer waits until accepted. |
| S3 | composer gate for a held account, badge → S4 | The web's key-bar sentence. `watchHeld` for LISTS' member rows. |
| S4 | `showGetVerified` | `GET /me/verifiers`, with the web's texts and fallbacks. |
| S5 | header badge | "Not verified · compare safety numbers" for keys from a reset. |
| S10 | Privacy & safety → Your keys | Proven on this device, own number, pinned and verified counts, key warnings, Get verified. |
| A15 | app gate `welcome` (order 20) | Once per account database on this install, "Got it" or "Show my safety number". |
| S6 | `features/moderation/report_page.dart` (route `ReportLocation`) | Categories, details (2000), the moderators choice (off for child safety, none for groups), evidence as decrypted here with up to 4 earlier messages, then the offer to block. |
| S7 | user actions Block / Unblock, `ModerationActions` | The web's confirm sentence and toasts; `POST`/`DELETE /blocks/:id`; the blocked list from /bootstrap, kept for offline starts. |
| S8 | Privacy & safety → Word filter | Own list with the limits, errors and count, hide/blur, Try it, servers' lists on/off, "changed on another device". Sealed `GET/PUT /me/word-filter` with `base` and the `stale` reload, the device's own numbered copy kept when the server sends an older one. |
| A11 / S9 | app gate `terms` (order 10), About slot | Shows when `/config` termsVersion is newer than /bootstrap's `tosAccepted` (config:update asks again). "Log out" / "I agree". |
| A13 | Privacy & safety → Delete account | Step-up (A8), type the username, `DELETE /me {authKey, confirm, totp/stepUpTicket}`; the next request answers `account_deleted`, which wipes the device and shows A12. |

Menus: user actions Verify encryption, Report, Block or Unblock (not on yourself); message action Report message
(not on your own). Decorator: the binding flag (`Messages.bindingFlag`) with the label of app.js `bindingFlag`.

Events: `wordfilter:changed` and `server:wordfilter` are handled (`core/sync/reducers/trust.dart`; `events.dart` and
`server-events.md` rows updated).

## Tests

- `test/trust/services_test.dart`: the KeyRunner (jobs, a refused rotation, keep, bad key, timers, lookups, warnings,
  the persisted state, servers and DMs from the database), TrustService (badges, composer gates, accept and vouch with
  the web's sentences, the no-numbers sentence), ModerationService (block, report bodies, evidence, terms,
  delete), FilterService (seal, server lists on/off, reveal, stale, older server copy).
- `test/trust/safety_screens_test.dart`, `test/trust/moderation_screens_test.dart`: widget tests for every screen,
  and goldens (Linux) `safety_number`, `safety_changed`, `get_verified`, `own_keys`, `welcome`, `report`,
  `word_filter`, `terms_gate` per form factor and theme (+ 1.5× text where the matrix takes it).
- `test/trust/rust_core_test.dart`: the same cores over the real library (skipped without
  `core/target/release/libcindrly_ffi.so`): cindrly-filter parse, try, match, seal and open (bound to the account),
  and cindrly-keys own keys proven, numbers, a changed key, accept.
- Flow: `integration_test/steps/trust.dart` (welcome, the KeyRunner holding the keys, the word filter saved through
  the screen and reopened from the server's copy, the safety number with the web user and "Numbers match", block,
  report); `tools/interop/app-flow/trust.mjs` checks the server's copy (sealed `x1:` data without the words, the
  block, the report, 12 groups).

## Requests (shared files changed, for SHELL to review)

- `lib/core/account/account.dart`: `late final GroupKeys keys` → `late GroupKeys keys`, so the KeyRunner can take
  over after the session opened.
- `lib/core/sync/sync.dart`: `bootstrapHooks` (after rows, before key states), `eventObservers` (after each event's
  reducer, unhandled ones too), `lastBootstrap`. Additive.
- `lib/app/accounts/session_manager.dart`: `open()` reads `Meta('keys.state')` and passes it to `KeysTrustPolicy`.
- SHELL's flow step `shellSignUp` (and LISTS' and MESSAGES' steps, which run before TRUST's) meet A15 right after
  sign-up: it is a full-screen gate. `trustSteps` closes it if still open (`Key('welcome-done')`); steps that type or
  tap before that need to close it first. Suggest: `shellSignUp` taps `welcome-done` when shown.
- `test/support/harness.dart`'s `TestFrame` puts the toaster above the Navigator, so a toast's Dismiss tooltip throws
  "No Overlay widget found" in widget tests. TRUST's tests use their own `TrustFrame` (toaster inside `home`).
- `Cargo.toml` (workspace) and `cindrly-filter/Cargo.toml`: `regex-syntax = "0.8.12"` (Unicode classes for the
  filter's folding); `Cargo.lock` gains it.

## Gaps

- The filter matches the text as typed only. The web also matches the text as shown (markdown rendered); that
  reading waits for cindrly-render's plain-text output (MESSAGES).
- The terms text is shown as plain selectable text, not through cindrly-render's document mode.
- The key-changed warning line inside the conversation is not drawn (no slot for a conversation banner): the header
  badge and the composer gate carry it. The same for S3's banner with "Get verified": the badge opens S4.
- needPassword (the post-quantum upgrade asking for the password once) is kept on the KeyRunner but no screen asks yet.
- "Reset trust for a person" is LATER (spec).
- A15 is per account database (it is wiped on sign-out), not per install.
- Signature changes against the M3 stubs: `KeyStore.user_trust` takes `now_ms` (and `&mut`); `filter_seal` /
  `filter_unseal` take the identity key and account id (the vault key is derived in Rust). The vector generator is
  `vectors/gen-filter.mjs` (so `run-gens.mjs` picks it up).
- Flow test (`node app-flow.mjs`): 3 of 4 runs here passed every TRUST step and check. In one run the account's
  session had closed by TRUST's first step (the A15 card never showed, then the overlay notifier was disposed); it
  did not happen again. `trustSteps` now fails with the signed-out reason and the account's log when the session is
  gone, and waits up to 10 s for A15.
