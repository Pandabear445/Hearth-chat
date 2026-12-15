#!/usr/bin/env node
// Milestone M3 interop: the native clients against the real web client, through the real server.
//
//   node interop.mjs [--clients bot,headless] [--keep]
//
// Starts hearth/server on a temporary database and an unusual port (47000-48999), with the robot check on. The web
// client runs in headless Chromium (Playwright), driven through its own forms exactly as hearth/test/e2e does: it
// signs up (Argon2id and its keys made in the page), creates a server and shares the server key. Each native client
// (cindrly-bot in Rust, tools/headless in Dart over the app's lib/core; both are JSON-lines processes, see lib.mjs)
// then signs up with the robot check, joins with the invite, takes the server key (w2, wrapped by the web client),
// and both directions are checked:
//   c2  native -> web: the web shows the message with no warning flag (decrypted, signature verified)
//       web -> native: the native client decrypts it and verifies the web user's signature
//   d3  native -> web: a DM the native client writes as d3 (both sides have verified post-quantum keys)
//       web -> native: the web's reply is d3 too (checked in the database), and the native client opens it
// Then the session rules (tools/interop/sessions.mjs) run against the same server.
// The web side uses its real public/js (app.js, e2ee.js, secure.js, binding.js), unchanged.
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { APPS, HEARTH, startServer, startClient, check, newPassword, sleep } from './lib.mjs';
import { clientCommand } from './clients.mjs';

const args = process.argv.slice(2);
const opt = (n) => (args.find((a) => a.startsWith(`--${n}=`)) || '').split('=').slice(1).join('=');
const clients = (opt('clients') || 'bot,headless').split(',').filter(Boolean);
const keep = args.includes('--keep');

const { Person, launchBrowser } = await import(pathToFileURL(path.join(HEARTH, 'test/e2e/harness.mjs')).href);

const t0 = Date.now();
const srv = await startServer();
console.log(`Cindrly interop: server ${srv.base} (data ${srv.dir}), clients: ${clients.join(', ')}`);
const browser = await launchBrowser();
const running = [];
let web;
let failed = null;
try {
  // ---------------------------------------------------------------- the web client: sign up, a server, its invite
  web = await Person.open(browser, srv.base, 'web');
  const webPw = newPassword();
  await web.register('webuser', webPw);
  const webId = srv.sql("SELECT id FROM users WHERE username = 'webuser'")[0].id;
  check(!!srv.sql("SELECT pq_public_key FROM users WHERE id = ?", webId)[0].pq_public_key, 'the web client signed up and published its post-quantum key');
  const welcome = await web.createServer('Interop', { keepInvite: true });
  const link = await welcome.locator('input[aria-label="Invite link"]').inputValue();
  const code = /\/invite\/(\w+)/.exec(link)[1];
  await welcome.locator('.modal-foot .btn.primary', { hasText: 'Done' }).click();
  await web.noModals();
  console.log(`  web: server Interop, invite ${code}`);

  let n = 0;
  for (const kind of clients) {
    n++;
    const name = `${kind}${n}`;
    const [cmd, cargs, cwd] = clientCommand(kind);
    const c = startClient(kind, cmd, [...cargs, '--server', srv.base, '--forwarded-for', `198.18.${10 + n}.1`], { cwd });
    running.push(c);
    console.log(`\n[${kind}] as ${name}`);
    const pw = newPassword();
    const reg = await c.call('register', { username: name, password: pw }, { timeoutMs: 120000 });
    check(!!reg.userId, `${kind}: signs up (Argon2id, robot check solved natively, signing key, post-quantum key)`);
    const row = srv.sql('SELECT kdf, sign_public_key, pq_public_key FROM users WHERE id = ?', reg.userId)[0];
    check(row.kdf === 'argon2id' && !!row.sign_public_key && !!row.pq_public_key, `${kind}: the server lists its signing and post-quantum keys`);
    await c.call('connect');
    const joined = await c.call('join', { code });
    const { serverId, channelId } = joined;
    const key = await c.call('wait_key', { serverId, timeoutMs: 60000 });
    const wrapped = srv.sql('SELECT wrapped, wrapper_id FROM server_keys WHERE server_id = ? AND user_id = ? AND epoch = ?', serverId, reg.userId, key.epoch)[0];
    check(wrapped.wrapped.startsWith('w2:') && wrapped.wrapper_id === webId, `${kind}: took the server key the web client wrapped for it (w2, epoch ${key.epoch})`);

    // c2, native -> web
    const fromNative = `c2 from ${name}: ${newPassword()}`;
    await c.call('channel_send', { channelId, text: fromNative });
    await web.openChannel('general');
    const shown = web.message(fromNative).first();
    await shown.waitFor({ timeout: 30000 });
    check(!(await shown.locator('.msg-flag').count()), `${kind} -> web: c2 decrypted and verified by the web client (no flag)`);
    // c2, web -> native
    const fromWeb = `c2 from web to ${name}: ${newPassword()}`;
    await web.send(fromWeb);
    check(srv.sql('SELECT ciphertext FROM messages WHERE channel_id = ? AND author_id = ? ORDER BY created_at DESC LIMIT 1', channelId, webId)[0].ciphertext.startsWith('c2:'), 'web wrote c2');
    const got = await c.call('wait_channel', { channelId, text: fromWeb });
    check(got.verified && got.bound && got.authorId === webId, `web -> ${kind}: c2 decrypted, the web user's signature verified, binding checked`);

    // d3, native -> web
    const dm = await c.call('dm_open', { userId: webId });
    const dmText = `d3 from ${name}: ${newPassword()}`;
    const sent = await c.call('dm_send', { dmId: dm.dmId, text: dmText });
    check(sent.format === 'd3', `${kind}: writes the DM as d3 (the web user's post-quantum key verified)`);
    await web.railButton('Direct messages');
    await web.dmRow(name).click();
    const dmShown = web.message(dmText).first();
    await dmShown.waitFor({ timeout: 30000 });
    check(!(await dmShown.locator('.msg-flag').count()), `${kind} -> web: d3 decrypted by the web client (no flag)`);
    // d3, web -> native
    const reply = `d3 from web to ${name}: ${newPassword()}`;
    await web.send(reply);
    const webCt = srv.sql('SELECT ciphertext FROM dm_messages WHERE dm_id = ? AND author_id = ? ORDER BY created_at DESC LIMIT 1', dm.dmId, webId)[0].ciphertext;
    check(webCt.startsWith('d3:'), 'web wrote d3');
    const gotDm = await c.call('wait_dm', { dmId: dm.dmId, text: reply });
    check(gotDm.format === 'd3' && gotDm.bound, `web -> ${kind}: d3 decrypted, binding checked`);
    await web.railButton('Interop');
  }

  // ---------------------------------------------------------------- sign-in: PBKDF2 upgrade, two-factor, step-up
  const { sessionChecks } = await import('./sessions.mjs');
  await sessionChecks({ srv, clients, running });
  console.log(`\nInterop passed in ${((Date.now() - t0) / 1000).toFixed(1)} s`);
} catch (e) {
  failed = e;
  console.log(`\nFAILED: ${e.stack || e.message}`);
  if (web) console.log(`--- web console (last 40)\n${web.log.slice(-40).join('\n')}`);
  for (const c of running) console.log(`--- ${c.name} stderr\n${c.stderr.slice(-3000)}`);
  console.log(`--- server log (last 3000)\n${srv.log.slice(-3000)}`);
} finally {
  for (const c of running) await c.quit();
  if (web) await web.close();
  await browser.close();
  if (!keep) await srv.stop();
  else console.log(`kept ${srv.dir}`);
  await sleep(10);
}
process.exit(failed ? 1 : 0);
