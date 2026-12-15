#!/usr/bin/env node
// M4 flow test (hearth/docs/native-design/m4-ui-spec.md §7.3): the real Flutter app's UI against the real server.
//
//   node app-flow.mjs [--keep] [--no-web]
//
// 1. Starts hearth/server (lib.mjs startServer: temporary database, a port in 47000-48999, robot check on). The web
//    user (Playwright, hearth/test/e2e/harness.mjs) signs up, creates a server and makes an invite link.
// 2. Runs `xvfb-run -a flutter test integration_test/flow_test.dart -d linux` in apps/app with
//    CINDRLY_TEST_SERVER / CINDRLY_TEST_INVITE, the app driven through its own screens (sign up with the robot
//    check, the packages' steps, sign out, sign in again). Each step prints a `FLOW <step>: ...` line.
// 3. Each package's web side (tools/interop/app-flow/<package>.mjs, when it exists) runs alongside, in the order
//    LISTS, MESSAGES, TRUST; it gets { srv, web, lines } and answers the app through the chat itself.
// 4. Checks no output line contains the account's password (spec §10: no secret in any log line).
//
// Linux only (the CI job app-flow). PulseAudio's null sink is started when pactl is there, because flutter_webrtc is
// linked. Only one copy of the server suite or interop runs at a time on a machine.
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import readline from 'node:readline';
import { pathToFileURL } from 'node:url';
import { APPS, HEARTH, startServer, check, newPassword } from './lib.mjs';

const args = process.argv.slice(2);
const keep = args.includes('--keep');
const withWeb = !args.includes('--no-web');
const PACKAGES = ['lists', 'messages', 'trust'];

if (spawnSync('pactl', ['info'], { stdio: 'ignore' }).status !== 0 && spawnSync('which', ['pulseaudio']).status === 0) {
  spawnSync('pulseaudio', ['--start', '--exit-idle-time=-1'], { stdio: 'ignore' });
  spawnSync('pactl', ['load-module', 'module-null-sink', 'sink_name=cindrly_null'], { stdio: 'ignore' });
}

const t0 = Date.now();
const srv = await startServer();
console.log(`Cindrly app flow: server ${srv.base} (data ${srv.dir})`);
let browser;
let web;
let invite = '';
let failed = null;
const lines = [];
try {
  if (withWeb) {
    const { Person, launchBrowser } = await import(pathToFileURL(path.join(HEARTH, 'test/e2e/harness.mjs')).href);
    browser = await launchBrowser();
    web = await Person.open(browser, srv.base, 'web');
    await web.register('webuser', newPassword());
    const welcome = await web.createServer('Flow', { keepInvite: true });
    invite = await welcome.locator('input[aria-label="Invite link"]').inputValue();
    await welcome.locator('.modal-foot .btn.primary', { hasText: 'Done' }).click();
    await web.noModals();
    console.log(`  web: server Flow, invite ${invite}`);
  }

  // The packages' web sides, started before the app so they see its first message.
  const sides = [];
  for (const p of PACKAGES) {
    const f = path.join(path.dirname(new URL(import.meta.url).pathname), 'app-flow', `${p}.mjs`);
    if (!fs.existsSync(f)) continue;
    const mod = await import(pathToFileURL(f).href);
    if (typeof mod.run === 'function') sides.push(mod.run({ srv, web, lines }));
  }

  const password = newPassword();
  const flutter = process.env.FLUTTER || 'flutter';
  const cmd = [
    // --reporter expanded: on GitHub Actions the default reporter holds a test's output until the test ends, and the
    // web sides answer the app's FLOW lines as they come.
    flutter, 'test', 'integration_test/flow_test.dart', '-d', 'linux', '--reporter', 'expanded',
    `--dart-define=CINDRLY_TEST_SERVER=${srv.base}`, `--dart-define=CINDRLY_TEST_INVITE=${invite}`,
  ];
  const useXvfb = !process.env.DISPLAY && spawnSync('which', ['xvfb-run']).status === 0;
  const [exe, ...rest] = useXvfb ? ['xvfb-run', '-a', ...cmd] : cmd;
  console.log(`  app: ${[exe, ...rest].join(' ')}`);
  const child = spawn(exe, rest, {
    cwd: path.join(APPS, 'app'),
    env: { ...process.env, CINDRLY_FLOW_PASSWORD: password },
    stdio: ['ignore', 'pipe', 'pipe'],
    detached: true, // its own process group, so a stop reaches flutter test and the app under it
  });
  // Flutter's exception reports are relayed whole (from the EXCEPTION line to the closing rule), so a CI log says
  // what failed even when the run then hangs.
  let inReport = false;
  const read = (s) => readline.createInterface({ input: s }).on('line', (l) => {
    lines.push(l);
    if (/EXCEPTION CAUGHT/.test(l)) inReport = true;
    if (inReport || /^FLOW |\+\d+|-\d+:|EXCEPTION|Error/.test(l)) console.log(`  | ${l}`);
    if (inReport && /^═+/.test(l) && !/EXCEPTION/.test(l)) inReport = false;
  });
  read(child.stdout);
  read(child.stderr);
  // A run that hangs (the app's own test timeout does not always fire on a device) is stopped, not left to the job's
  // timeout: FLOW_DEADLINE_MIN minutes for the whole app run (default 25).
  const deadlineMin = Number(process.env.FLOW_DEADLINE_MIN || 25);
  let timedOut = false;
  const deadline = setTimeout(() => {
    timedOut = true;
    console.error(`\n  app: no end after ${deadlineMin} min, stopping it`);
    try {
      process.kill(-child.pid, 'SIGTERM');
    } catch {
      child.kill('SIGTERM');
    }
  }, deadlineMin * 60 * 1000);
  const code = await new Promise((r) => child.on('close', r));
  clearTimeout(deadline);
  // The web sides wait for the app's end marker: a run that was stopped or crashed never printed one.
  if (!lines.some((l) => /All tests passed|Some tests failed|FLOW done:/.test(l))) {
    lines.push('Some tests failed (the app run ended without a result)');
  }
  await Promise.all(sides);
  check(!timedOut, `the app run ended by itself within ${deadlineMin} min`);

  check(code === 0, `flutter test exited ${code}`);
  for (const step of ['server picker', 'sign up', 'sign out', 'sign in', 'done']) {
    check(lines.some((l) => l.includes(`FLOW ${step}:`)), `the app reached "${step}"`);
  }
  const leaked = lines.filter((l) => l.includes(password));
  check(leaked.length === 0, `no output line contains the password (${leaked.length} did)`);
  const user = (lines.find((l) => l.includes('FLOW sign up:')) || '').split(': ').pop();
  check(srv.sql('SELECT id FROM users WHERE username = ?', user).length === 1, `the server has the app's account ${user}`);
} catch (e) {
  failed = e;
  console.error(`\nFAILED: ${e.message}`);
  if (lines.length) console.error(lines.slice(-80).join('\n'));
} finally {
  await browser?.close().catch(() => {});
  if (!keep) await srv.stop();
  else console.log(`(kept ${srv.dir})`);
  if (failed) console.error(`\nServer log (tail):\n${srv.log.split('\n').slice(-40).join('\n')}`);
}
console.log(`\n${failed ? 'FAILED' : 'passed'} in ${((Date.now() - t0) / 1000).toFixed(0)} s`);
process.exit(failed ? 1 : 0);
