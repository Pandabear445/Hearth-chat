# Interop: native clients against the real web client (M3)

`interop.mjs` starts `hearth/server` on a temporary database and a free port in 47000-48999, with the robot check on.
The web client (`hearth/public/js`, unchanged) runs in headless Chromium through `hearth/test/e2e/harness.mjs`. Then
each native client works against it:

- `bot`: `apps/core/crates/cindrly-bot`, in Rust.
- `headless`: `apps/tools/headless`, in Dart over the app's `lib/core`.

Each client signs up, joins the web user's server, takes its key, and exchanges c2 channel messages and d3 DMs with
the web user in both directions. Then `sessions.mjs` checks against the same server:

- an account from before Argon2id and the post-quantum key (PBKDF2 keys, an envelope with no ML-KEM seed), with
  two-factor on: `need_2fa` without a code, then the upgrade to Argon2id and the post-quantum key at sign-in
- sign-out leaving nothing behind (headless: no database rows, no secret but the database key)
- step-up, with keys from the typed password
- two-factor turned on, then sign-in with and without a code
- the reconnect after a `flood` drop, and the reload of what was missed (headless: a display name changed in the
  database with no event shows up after the reconnect's `/bootstrap`)
- the sign-out when another device revokes the session (`DELETE /me/sessions/:id`, reason `revoked`)

```sh
cd hearth && npm ci                                        # the server's packages
cd apps/core && cargo build --release -p cindrly-bot -p cindrly_ffi
cd ../tools/headless && flutter pub get --enforce-lockfile
cd ../interop && node interop.mjs --clients=bot,headless   # --keep keeps the server's data folder
```

Overrides:

- Playwright comes from `PLAYWRIGHT_MODULE`, or from `playwright` if it is installed. `npm ci` here installs the
  version CI uses (locked in `package-lock.json`); then set `PLAYWRIGHT_MODULE=$PWD/node_modules/playwright/index.mjs`.
- `CINDRLY_BOT` and `CINDRLY_HEADLESS` point at other client binaries.
- `CINDRLY_FFI_LIB` points at the Rust library the headless client loads.

`smoke-bot.mjs` checks only the bot against the server, with no browser.

Each client gets its own X-Forwarded-For address in 198.18.0.0/15, the benchmarking range. The server trusts that
header from localhost, so the per-network sign-up limit (5 per hour) does not get in the way. The two clients are the
same JSON-lines processes: one command per line on stdin, one reply per line on stdout. See the header of
`core/crates/cindrly-bot/src/main.rs` for the commands.

## app-flow.mjs: the app's own screens against the server (M4)

`app-flow.mjs` starts the server the same way. The web user signs up, creates a server called Flow and makes an
invite. Then it runs `integration_test/flow_test.dart` in the Linux app (under `xvfb-run` when there is no screen):
the app is driven through its screens with the real Rust core and a real `SessionManager`, and prints one
`FLOW <step>: <detail>` line per step (server picker, sign up, the packages' steps, sign out, sign in, done).
The script then checks every step was reached, that the account exists in the server's database, and that no output
line contains the account's password (it reaches the app only as `CINDRLY_FLOW_PASSWORD`).

```sh
cd hearth && npm ci
cd apps/tools/interop && node app-flow.mjs        # --keep keeps the data folder, --no-web skips the browser
```

Packages add steps without touching the runner: `app/integration_test/steps/<package>.dart` (`listsSteps`,
`messagesSteps`, `trustSteps`, each `Future<void> Function(FlowContext)`), and optionally the web side in
`app-flow/<package>.mjs`, which exports `run({ srv, web, lines })` and is started before the app. CI runs it as the
job `app-flow` after `interop`.
