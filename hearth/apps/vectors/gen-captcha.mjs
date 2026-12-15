// Test vectors for the "I'm not a robot" proof of work (cindrly-crypto src/captcha.rs), made by running the server's
// own zeroBits and verifyCaptcha (cut out of server/index.js, lib/snippets.mjs) and the web client's solver
// (public/js/captcha-worker.js, evaluated as test/helpers.js does):
//   zeroBits: for fixed salts and nonces, the number of leading zero bits the server counts
//   solved:   puzzles at the server's lowest difficulty, the nonce the web worker finds (the smallest), which the
//             server's verifyCaptcha accepts; the nonce before it is refused
//
//   node gen-captcha.mjs           writes out/captcha.json (commit it)
//   node gen-captcha.mjs --check   makes it again and compares (CI)
// Nothing random: salts come from SHA-256 of a counter, so --check compares byte for byte.
import fs from 'node:fs';
import crypto from 'node:crypto';
import { emit, HEARTH } from './lib/vec.mjs';
import { serverCaptcha } from './lib/snippets.mjs';

const { zeroBits, verifyCaptcha, CAPTCHA_BASE } = serverCaptcha(HEARTH, crypto);
const workerSrc = fs.readFileSync(HEARTH + 'public/js/captcha-worker.js', 'utf8').replace(/self\.onmessage[\s\S]*$/, '');
const solve = new Function(`${workerSrc}\nreturn solve;`)();

const salt = (i) => crypto.createHash('sha256').update(`cindrly-captcha|${i}`).digest('hex').slice(0, 32);
const accepted = (s, d, nonce) => {
  try { verifyCaptcha({ salt: s, difficulty: d, expires: 1, sig: '0'.repeat(64), nonce }, 'login', '198.18.0.1'); return true; } catch { return false; }
};

const zero = [];
for (let i = 0; i < 64; i++) {
  for (const nonce of [0, 1, 7, 1000 + i, 123456789 + i]) {
    const s = salt(i);
    zero.push({ salt: s, nonce, bits: zeroBits(crypto.createHash('sha256').update(`${s}:${nonce}`).digest()) });
  }
}
// A few with many zero bits, so the count across byte boundaries is checked.
for (let i = 0; i < 24; i++) {
  const s = salt(1000 + i);
  const nonce = solve(s, 12 + (i % 6));
  zero.push({ salt: s, nonce, bits: zeroBits(crypto.createHash('sha256').update(`${s}:${nonce}`).digest()) });
}

const solved = [];
for (let i = 0; i < 24; i++) {
  const s = salt(2000 + i);
  const d = CAPTCHA_BASE;
  const nonce = solve(s, d);
  if (nonce < 0 || !accepted(s, d, nonce)) throw new Error(`the server refused the web solver's answer for ${s}`);
  if (nonce > 0 && accepted(s, d, nonce - 1)) throw new Error(`the server accepted ${s}:${nonce - 1}`);
  solved.push({ salt: s, difficulty: d, nonce });
}

await emit('captcha', { zeroBits: zero, solved }, import.meta.url, { sources: ['server/index.js#captcha', 'public/js/captcha-worker.js'] });
