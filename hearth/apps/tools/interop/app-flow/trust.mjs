// TRUST's web side of the app flow test (tools/interop/app-flow.mjs; owned by TRUST). The app's steps
// (apps/app/integration_test/steps/trust.dart) print FLOW lines; this checks the server's copy of each:
//   the word filter is stored sealed (the server can't read it), the block and the report are there.
import { check, sleep } from '../lib.mjs';

// Waits for a line containing `text`, or for the test to end (then the step simply didn't run).
async function line(lines, text, timeoutMs = 14 * 60 * 1000) {
  const end = Date.now() + timeoutMs;
  while (Date.now() < end) {
    const l = lines.find((x) => x.includes(text));
    if (l) return l;
    if (lines.some((x) => /All tests passed|Some tests failed|FLOW done:/.test(x))) return null;
    await sleep(250);
  }
  return null;
}

export async function run({ srv, lines }) {
  const signUp = await line(lines, 'FLOW sign up:');
  if (!signUp) return;
  const username = signUp.split(': ').pop().trim();
  const me = srv.sql('SELECT id FROM users WHERE username = ?', username)[0];
  check(!!me, `trust: the app's account ${username} exists`);

  if (await line(lines, 'FLOW trust word filter:')) {
    const wf = srv.sql('SELECT data FROM word_filters WHERE user_id = ?', me.id)[0];
    check(!!wf && /^x1:[A-Za-z0-9+/=]+:[A-Za-z0-9+/=]+$/.test(wf.data), 'trust: the word filter is stored sealed (x1)');
    check(!wf.data.includes('flowword'), 'trust: the server never sees the words');
  }
  const blocked = await line(lines, 'FLOW trust block:');
  if (blocked) {
    const id = blocked.split(': ').pop().trim();
    check(srv.sql('SELECT 1 FROM blocks WHERE blocker_id = ? AND blocked_id = ?', me.id, id).length === 1, 'trust: the block is on the server');
  }
  const reported = await line(lines, 'FLOW trust report:');
  if (reported) {
    const id = reported.split(': ').pop().trim();
    const r = srv.sql('SELECT category FROM reports WHERE reporter_id = ? AND target_id = ?', me.id, id);
    check(r.length === 1 && r[0].category === 'spam', 'trust: the report reached the admins');
  }
  const numbers = await line(lines, 'FLOW trust safety number:');
  if (numbers && !numbers.includes('skipped')) {
    check(/(\d{5} ){11}\d{5}$/.test(numbers.trim()), 'trust: the safety number is 12 groups of 5 digits');
  }
}
