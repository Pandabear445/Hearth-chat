// Loads the web client's real hearth/public/js/e2ee.js under Node, with the two browser things it needs:
// window.crypto (Node's WebCrypto) and window.hashwasm (the same Argon2 library the server serves as /vendor/argon2.js).
// Nothing in e2ee.js is changed or copied.
//
// Seeded mode (milestone M1, plan section 4): seeded(label) makes everything random that e2ee.js and the vendored
// ML-KEM use reproducible, so vector files can be compared byte for byte:
//   - crypto.getRandomValues: a ChaCha20 key stream keyed with SHA-256(label) (e2ee.js rand(), noble's randomBytes);
//   - crypto.subtle.generateKey: P-256 (ECDH, ECDSA) and AES keys made from that stream (ephemeral keys included);
//   - crypto.subtle.sign (ECDSA P-256): RFC 6979 deterministic signatures (lib/rfc6979.mjs). Verify stays WebCrypto.
// unseeded() goes back to real randomness (what the round-trip and reverse harnesses use).
import { webcrypto, createHash, createCipheriv, createPrivateKey } from 'node:crypto';
import { createRequire } from 'node:module';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import * as R6979 from './lib/rfc6979.mjs';

const require = createRequire(import.meta.url);
const hashwasm = require('hash-wasm');

// hearth/, two folders up from apps/vectors.
export const HEARTH = fileURLToPath(new URL('../../', import.meta.url));
export const E2EE_PATH = HEARTH + 'public/js/e2ee.js';

const real = webcrypto;
const hex = (b) => Buffer.from(b.buffer ? new Uint8Array(b.buffer, b.byteOffset, b.byteLength) : b).toString('hex');
const b64url = (b) => Buffer.from(b).toString('base64url');

// ---------------------------------------------------------------- the seeded random stream
class Seeded {
  constructor(label) {
    this.label = label;
    const key = createHash('sha256').update('cindrly-vectors|' + label).digest();
    this.stream = createCipheriv('chacha20', key, Buffer.alloc(16));
    this.log = [];
  }
  next(n) {
    return new Uint8Array(this.stream.update(Buffer.alloc(n)));
  }
  /** crypto.getRandomValues */
  fill(arr) {
    const view = new Uint8Array(arr.buffer, arr.byteOffset, arr.byteLength);
    const b = this.next(view.length);
    view.set(b);
    this.log.push({ bytes: hex(b) });
    return arr;
  }
  /** A P-256 private scalar (1 <= d < n), drawn from the stream. */
  scalar() {
    for (;;) {
      const d = this.next(32);
      const n = BigInt('0x' + hex(d));
      if (n > 0n && n < R6979.N) return d;
    }
  }
  /** Start recording draws (for one vector case). */
  mark() {
    this.log = [];
  }
  /** What was drawn since mark(), in order. */
  take() {
    const t = this.log;
    this.log = [];
    return t;
  }
  /** A fixed P-256 key pair from the stream: { d (hex), spki (b64), pkcs8 (b64), ecdh/ecdsa CryptoKeys } */
  async p256(kind = 'ECDH') {
    const d = this.scalar();
    const keys = await importP256(d, kind, true, kind === 'ECDH' ? ['deriveBits'] : ['sign', 'verify']);
    const spki = Buffer.from(await real.subtle.exportKey('spki', keys.publicKey)).toString('base64');
    const pkcs8 = Buffer.from(await real.subtle.exportKey('pkcs8', keys.privateKey)).toString('base64');
    return { d: hex(d), spki, pkcs8, ...keys };
  }
}

let rng = null;
const privScalars = new WeakMap(); // ECDSA private CryptoKey -> 32-byte d (for the deterministic signer)

async function importP256(d, name, extractable, usages) {
  const pt = R6979.publicPoint(d);
  const jwk = { kty: 'EC', crv: 'P-256', x: b64url(pt.subarray(1, 33)), y: b64url(pt.subarray(33, 65)) };
  const privUsages = usages.filter((u) => ['deriveBits', 'deriveKey', 'sign'].includes(u));
  const pubUsages = usages.filter((u) => u === 'verify');
  const alg = { name, namedCurve: 'P-256' };
  const privateKey = await real.subtle.importKey('jwk', { ...jwk, d: b64url(d) }, alg, extractable, privUsages);
  const publicKey = await real.subtle.importKey('jwk', jwk, alg, true, pubUsages);
  if (name === 'ECDSA') privScalars.set(privateKey, d);
  return { privateKey, publicKey };
}

// ---------------------------------------------------------------- crypto.subtle with the seeded parts
const algName = (a) => (typeof a === 'string' ? a : a?.name || '').toUpperCase();

async function generateKey(alg, extractable, usages) {
  if (!rng) return real.subtle.generateKey(alg, extractable, usages);
  const name = algName(alg);
  if ((name === 'ECDH' || name === 'ECDSA') && alg.namedCurve === 'P-256') {
    const d = rng.scalar();
    const keys = await importP256(d, name, extractable, usages);
    const spki = Buffer.from(await real.subtle.exportKey('spki', keys.publicKey)).toString('base64');
    rng.log.push({ p256: { d: hex(d), spki } });
    return keys;
  }
  if (name.startsWith('AES-') && alg.length) {
    const raw = rng.next(alg.length / 8);
    rng.log.push({ bytes: hex(raw) });
    return real.subtle.importKey('raw', raw, alg, extractable, usages);
  }
  throw new Error(`seeded shim: generateKey(${name}) is not supported; add it to vectors/shim.mjs`);
}

async function importKey(format, keyData, alg, extractable, usages) {
  const key = await real.subtle.importKey(format, keyData, alg, extractable, usages);
  if (algName(alg) === 'ECDSA' && key.type === 'private') {
    try {
      const jwk = format === 'jwk' ? keyData
        : createPrivateKey({ key: Buffer.from(keyData), format: 'der', type: 'pkcs8' }).export({ format: 'jwk' });
      privScalars.set(key, Buffer.from(jwk.d, 'base64url'));
    } catch { /* not a key we can sign with deterministically; sign() says so if it is ever used seeded */ }
  }
  return key;
}

async function sign(alg, key, data) {
  if (!rng || algName(alg) !== 'ECDSA') return real.subtle.sign(alg, key, data);
  if (String(alg.hash?.name || alg.hash).toUpperCase() !== 'SHA-256' || key.algorithm.namedCurve !== 'P-256') {
    throw new Error('seeded shim: only ECDSA P-256 / SHA-256 is deterministic');
  }
  let d = privScalars.get(key);
  if (!d && key.extractable) d = Buffer.from((await real.subtle.exportKey('jwk', key)).d, 'base64url');
  if (!d) throw new Error('seeded shim: ECDSA key unknown to the shim (generate or import it while seeded)');
  const bytes = data instanceof ArrayBuffer ? new Uint8Array(data) : new Uint8Array(data.buffer, data.byteOffset, data.byteLength);
  return R6979.sign(d, bytes).buffer;
}

const subtle = new Proxy(real.subtle, {
  get(target, prop) {
    if (prop === 'generateKey') return generateKey;
    if (prop === 'importKey') return importKey;
    if (prop === 'sign') return sign;
    const v = target[prop];
    return typeof v === 'function' ? v.bind(target) : v;
  },
});

export const cryptoShim = {
  subtle,
  getRandomValues: (arr) => (rng ? rng.fill(arr) : real.getRandomValues(arr)),
  randomUUID: () => {
    if (rng) throw new Error('seeded shim: randomUUID is not supported');
    return real.randomUUID();
  },
};
Object.defineProperty(globalThis, 'crypto', { value: cryptoShim, configurable: true, writable: true, enumerable: true });
globalThis.window = { crypto: cryptoShim, hashwasm: { argon2id: hashwasm.argon2id } };

/** Deterministic mode from here on. Returns the stream (mark/take/p256). */
export function seeded(label) {
  rng = new Seeded(label);
  return rng;
}
/** Real randomness again. */
export function unseeded() {
  rng = null;
}

export const E = await import(E2EE_PATH);

/** SHA-256 (hex) of a file under hearth/. */
export const fileSha256 = (rel) => createHash('sha256').update(fs.readFileSync(HEARTH + rel)).digest('hex');
// Which e2ee.js made a vector file (the drift alarm compares it).
export const e2eeSha256 = () => fileSha256('public/js/e2ee.js');
