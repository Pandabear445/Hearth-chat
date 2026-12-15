// The server's own push code, read out of its files and run as is, for the push vectors (gen-m1c.mjs), and hashed for
// the drift alarm (drift.mjs). server/index.js starts a server when loaded and apns.js keeps pushBody's padding and
// the APNs body inside createApns, so the exact source text of each piece is cut out and evaluated on its own. A
// source entry "server/index.js#pushBody" in a vector file is the SHA-256 of that piece alone, so unrelated changes
// to index.js do not set off the alarm, and a change to the piece always does.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { createHash } from 'node:crypto';

function cut(text, from, endsWith, what) {
  const a = text.indexOf(from);
  if (a < 0) throw new Error(`Protocol changed: ${what} not found (${JSON.stringify(from)})`);
  const b = text.indexOf(endsWith, a);
  if (b < 0) throw new Error(`Protocol changed: end of ${what} not found`);
  return text.slice(a, b + endsWith.length);
}

// Each piece: the file, where it starts and the text it ends with.
const PIECES = {
  // PUSH_STEP ... function pushBody(){...}: the constants, cutCodePoints and the padding.
  'server/index.js#pushBody': (t) => cut(t, 'const PUSH_STEP = ', '\n}\n', 'server/index.js pushBody'),
  // MAX_BODY, clip, and createApns's apnsBody(): the JSON Apple gets, with `enc`.
  'server/apns.js#apnsBody': (t) => [
    cut(t, 'const MAX_BODY = ', '\n', 'apns.js MAX_BODY'),
    cut(t, 'const clip = ', '\n', 'apns.js clip'),
    cut(t, '  function apnsBody(', '\n  }\n', 'apns.js apnsBody'),
  ].join(''),
  // The "I'm not a robot" check: its limits, zeroBits and verifyCaptcha (gen-captcha.mjs runs them as they are).
  'server/index.js#captcha': (t) => [
    cut(t, 'const CAPTCHA_BASE = ', '\n', 'server/index.js CAPTCHA_BASE'),
    cut(t, 'const CAPTCHA_MAX = ', '\n', 'server/index.js CAPTCHA_MAX'),
    cut(t, 'function zeroBits(buf) {', '\n}\n', 'server/index.js zeroBits'),
    cut(t, 'function verifyCaptcha(c, purpose, ip) {', '\n}\n', 'server/index.js verifyCaptcha'),
  ].join(''),
  // The server's Web Push libraries, which make every push the phone decrypts: their locked versions and hashes.
  'package-lock.json#push-libraries': (t) => {
    const lock = JSON.parse(t).packages || {};
    return JSON.stringify(['node_modules/web-push', 'node_modules/http_ece'].map((k) => [k, lock[k]?.version, lock[k]?.integrity]));
  },
};

/** The text of `file#piece` (or the whole file), from the hearth directory. */
export function source(hearth, ref) {
  const [file, piece] = ref.split('#');
  const text = fs.readFileSync(path.join(hearth, file), 'utf8');
  if (!piece) return text;
  const get = PIECES[ref];
  if (!get) throw new Error(`unknown piece ${ref}`);
  return get(text);
}

/** SHA-256 (hex) of `file#piece`, or of the whole file; 'missing' if it cannot be read. */
export function sourceSha256(hearth, ref) {
  try {
    if (!ref.includes('#')) return createHash('sha256').update(fs.readFileSync(path.join(hearth, ref))).digest('hex');
    return createHash('sha256').update(source(hearth, ref)).digest('hex');
  } catch {
    return 'missing';
  }
}

/** pushBody, PUSH_MAX_BYTES and APNS_PUSH_MAX_BYTES as server/index.js defines them. */
export function serverPushBody(hearth) {
  const code = source(hearth, 'server/index.js#pushBody');
  return vm.runInNewContext(`${code}\n({ pushBody, PUSH_MAX_BYTES, APNS_PUSH_MAX_BYTES })`, { Buffer, Math, JSON, String });
}

/** apnsBody(payload, keys, kind, generic) as createApns makes it, with the given pad and brand name. */
export function serverApnsBody(hearth, { webpush, pad, brandName }) {
  const code = source(hearth, 'server/apns.js#apnsBody');
  return vm.runInNewContext(`${code}\napnsBody`, { Buffer, JSON, String, webpush, pad, brandName });
}

/**
 * zeroBits and verifyCaptcha as server/index.js defines them. verifyCaptcha runs with the signature, expiry, reuse and
 * per-address difficulty checks stubbed to pass (they are the server's own business), so what is left is the proof of
 * work itself: it throws for an answer the server would refuse.
 */
export function serverCaptcha(hearth, crypto) {
  const code = source(hearth, 'server/index.js#captcha');
  const fail = (status, message, code2) => { const e = new Error(message); e.status = status; e.code = code2; throw e; };
  return vm.runInNewContext(`${code}\n({ zeroBits, verifyCaptcha, CAPTCHA_BASE, CAPTCHA_MAX })`, {
    crypto, Number, String, Math, Map,
    fail, captchaMode: () => 'on', safeEqual: () => true, captchaSig: () => '', now: () => 0,
    usedCaptchas: new Map(), captchaDifficulty: () => 0, secEvent: () => {},
  });
}
