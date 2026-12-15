// What the interop tests share: the real Cindrly server on a temporary database, and a JSON-lines driver for the two
// native test clients (cindrly-bot and tools/headless speak the same commands; see cindrly-bot src/main.rs).
import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import readline from 'node:readline';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

export const HEARTH = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
export const APPS = path.join(HEARTH, 'apps');
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
export const newPassword = () => `pw-${crypto.randomBytes(9).toString('base64url')}`;

// An unusual port (47000-48999) that is free now, so a server started here never collides with a test suite's.
async function freePort() {
  for (let i = 0; i < 50; i++) {
    const port = 47000 + crypto.randomInt(2000);
    const ok = await new Promise((resolve) => {
      const s = net.createServer();
      s.once('error', () => resolve(false));
      s.listen(port, '127.0.0.1', () => s.close(() => resolve(true)));
    });
    if (ok) return port;
  }
  throw new Error('no free port');
}

// The real server (hearth/server/index.js) on a fresh data folder, as hearth/test/helpers.js starts it. The robot
// check stays on: the native clients solve it. env: more settings (SESSION_IDLE_DAYS and the like).
export async function startServer(env = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cindrly-interop-'));
  const port = await freePort();
  const base = `http://127.0.0.1:${port}`;
  const childEnv = {
    ...process.env, DATA_DIR: dir, PORT: String(port), HOST: '127.0.0.1', HTTPS: 'false', NODE_ENV: 'test',
    PUBLIC_URL: base, LOG_FORMAT: 'pretty', SMTP_HOST: '', ...env,
  };
  let log = '';
  const child = spawn(process.execPath, ['server/index.js'], { cwd: HEARTH, env: childEnv, stdio: ['ignore', 'pipe', 'pipe'] });
  child.stdout.on('data', (d) => { log += d; });
  child.stderr.on('data', (d) => { log += d; });
  for (let i = 0; ; i++) {
    try { const r = await fetch(base + '/api/config'); if (r.ok) break; } catch { /* not up yet */ }
    if (i > 300 || child.exitCode !== null) throw new Error(`The server didn't start:\n${log}`);
    await sleep(100);
  }
  const db = () => {
    const Database = createRequire(path.join(HEARTH, 'package.json'))('better-sqlite3');
    const d = new Database(path.join(dir, 'hearth.db'));
    d.pragma('busy_timeout = 5000');
    return d;
  };
  return {
    base, dir, port, get log() { return log; },
    sql(q, ...args) { const d = db(); try { return /^\s*select/i.test(q) ? d.prepare(q).all(...args) : d.prepare(q).run(...args); } finally { d.close(); } },
    async stop() {
      if (child.exitCode === null) {
        child.kill('SIGTERM');
        for (let i = 0; i < 60 && child.exitCode === null; i++) await sleep(50);
        if (child.exitCode === null) child.kill('SIGKILL');
      }
      fs.rmSync(dir, { recursive: true, force: true });
    },
  };
}

// A native client process driven over stdin/stdout: call(cmd, args) sends {"id", "cmd", ...args} and resolves with
// its answer (rejects with the client's error when ok is false, unless { allowFail: true }).
export function startClient(name, command, args, { cwd, env } = {}) {
  const child = spawn(command, args, { cwd, env: { ...process.env, ...env }, stdio: ['pipe', 'pipe', 'pipe'] });
  const waiting = new Map();
  let next = 1;
  let stderr = '';
  child.stderr.on('data', (d) => { stderr += d; });
  readline.createInterface({ input: child.stdout }).on('line', (line) => {
    let msg;
    try { msg = JSON.parse(line); } catch { stderr += `[stdout] ${line}\n`; return; }
    const w = waiting.get(msg.id);
    if (w) { waiting.delete(msg.id); w(msg); }
  });
  const exited = new Promise((r) => child.on('exit', (code) => r(code)));
  exited.then((code) => { for (const w of waiting.values()) w({ ok: false, code: 'exited', error: `${name} exited (${code}):\n${stderr}` }); waiting.clear(); });
  return {
    name,
    get stderr() { return stderr; },
    async call(cmd, a = {}, { allowFail = false } = {}) {
      const id = next++;
      const t0 = Date.now();
      const reply = await new Promise((resolve) => { waiting.set(id, resolve); child.stdin.write(JSON.stringify({ id, cmd, ...a }) + '\n'); });
      const ms = Date.now() - t0;
      if (!reply.ok && !allowFail) throw new Error(`${name} ${cmd}: ${reply.code}: ${reply.error}`);
      console.log(`  ${name.padEnd(9)} ${cmd.padEnd(15)} ${reply.ok ? 'ok ' : 'NO '} ${String(ms).padStart(5)} ms ${brief(reply)}`);
      return reply;
    },
    async quit() { try { child.stdin.write(JSON.stringify({ id: 0, cmd: 'quit' }) + '\n'); } catch { /* gone */ } await Promise.race([exited, sleep(3000)]); child.kill(); },
  };
}

function brief(r) {
  const { id, ok, ...rest } = r;
  const s = JSON.stringify(rest);
  return s.length > 160 ? s.slice(0, 157) + '...' : s;
}

export function check(cond, what) {
  if (!cond) throw new Error(`check failed: ${what}`);
  console.log(`  PASS ${what}`);
}
