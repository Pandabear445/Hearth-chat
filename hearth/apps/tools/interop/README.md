# Interop: native clients against the real web client (M3)

`interop.mjs` starts `hearth/server` on a temporary database and a free port in 47000-48999, with the robot check on.
The web client (`hearth/public/js`, unchanged) runs in headless Chromium through `hearth/test/e2e/harness.mjs`. Then
each native client works against it:

- `bot`: `apps/core/crates/cindrly-bot`, in Rust.
- `headless`: `apps/tools/headless`, in Dart over the app's `lib/core`.

Each client signs up, joins the web user's server, takes its key, and exchanges c2 channel messages and d3 DMs with
the web user in both directions. Then `sessions.mjs` checks against the same server:

- the PBKDF2 → Argon2id upgrade
- two-factor sign-in
- step-up
- the reconnect after a `flood` drop
- the sign-out of a revoked session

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
