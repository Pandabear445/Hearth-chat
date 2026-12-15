// ML-KEM-768 vectors (map-crypto section 3) from the web client's own code: e2ee.js pqKeyPair / isPqPublicKey /
// pqModulusOk / pqFingerprint and the vendored noble ml-kem.js (the same module instance e2ee.js imports).
//   keygen   seed (d || z) -> public key (b64, as published), FIPS 203 secret key, fingerprint
//   encaps   public key + fixed m -> ciphertext, shared secret (and decapsulation gives it back)
//   reject   a changed ciphertext -> FIPS 203 implicit rejection secret (decapsulation never fails, it returns
//            J(z || c), so a native implementation must give exactly these bytes)
//   keys     published-key checks: out-of-range coefficients, wrong lengths, bad base64. The JS verdict of each is
//            recorded by running it, never written by hand.
//   ciphertexts of the wrong length: what noble does with them.
import { E, seeded, emit, hex, b64, unb64, HEARTH } from './lib/vec.mjs';

const { ml_kem768 } = await import(HEARTH + 'public/vendor/ml-kem.js');
const SEED = 'mlkem v1';
const rng = seeded(SEED);
const draw = (n) => crypto.getRandomValues(new Uint8Array(n));

// --- keygen: random seeds plus the two extremes
const seeds = [new Uint8Array(64), new Uint8Array(64).fill(0xff), ...Array.from({ length: 6 }, () => draw(64))];
const keygen = [];
for (const seed of seeds) {
  const kp = E.pqKeyPair(seed); // e2ee.js's own path (publishes b64)
  const { secretKey } = ml_kem768.keygen(seed);
  keygen.push({ seed: hex(seed), publicKey: kp.publicKey, secretKey: hex(secretKey), fingerprint: await E.pqFingerprint(kp.publicKey) });
}

// --- encapsulation with fixed m, and decapsulation
const encaps = [];
for (let k = 0; k < keygen.length; k++) {
  const pk = unb64(keygen[k].publicKey);
  const sk = ml_kem768.keygen(seeds[k]).secretKey;
  for (const m of [k === 0 ? new Uint8Array(32) : draw(32), draw(32)]) {
    const { cipherText, sharedSecret } = ml_kem768.encapsulate(pk, m);
    const back = ml_kem768.decapsulate(cipherText, sk);
    if (hex(back) !== hex(sharedSecret)) throw new Error('noble decapsulation disagrees with its encapsulation');
    encaps.push({ key: k, m: hex(m), ciphertext: hex(cipherText), sharedSecret: hex(sharedSecret) });
  }
}

// --- implicit rejection: one changed byte (or bit) anywhere in the ciphertext
const reject = [];
for (const [i, pos, mask] of [[2, 0, 0x01], [3, 543, 0x80], [5, 1087, 0xff], [9, 960, 0x10]]) {
  const e = encaps[i];
  const ct = Buffer.from(e.ciphertext, 'hex');
  ct[pos] ^= mask;
  const sk = ml_kem768.keygen(seeds[e.key]).secretKey;
  const ss = ml_kem768.decapsulate(new Uint8Array(ct), sk);
  if (hex(ss) === e.sharedSecret) throw new Error('implicit rejection gave the real secret');
  reject.push({ key: e.key, changed: `byte ${pos} ^ 0x${mask.toString(16)}`, ciphertext: hex(ct), sharedSecret: hex(ss) });
}

// --- published public keys: what e2ee.js accepts
const good = unb64(keygen[2].publicKey);
const withBytes = (edit) => {
  const b = new Uint8Array(good);
  edit(b);
  return b;
};
// Coefficient j of the 768 (two per 3 bytes, little-endian 12-bit) set to v.
const setCoeff = (b, j, v) => {
  const i = (j >> 1) * 3;
  if (j % 2 === 0) {
    b[i] = v & 0xff;
    b[i + 1] = (b[i + 1] & 0xf0) | (v >> 8);
  } else {
    b[i + 1] = (b[i + 1] & 0x0f) | ((v & 0x0f) << 4);
    b[i + 2] = v >> 4;
  }
};
const keyCases = [
  ['valid', b64(good)],
  ['first coefficient = q (3329)', b64(withBytes((b) => setCoeff(b, 0, 3329)))],
  ['first coefficient = q - 1 (3328, in range)', b64(withBytes((b) => setCoeff(b, 0, 3328)))],
  ['second coefficient = 4095', b64(withBytes((b) => setCoeff(b, 1, 4095)))],
  ['last coefficient (767) = q', b64(withBytes((b) => setCoeff(b, 767, 3329)))],
  ['coefficient 300 = 3330', b64(withBytes((b) => setCoeff(b, 300, 3330)))],
  ['every byte 0xff', b64(new Uint8Array(1184).fill(0xff))],
  ['seed rho (last 32 bytes) changed: still a valid encoding', b64(withBytes((b) => b.fill(0xab, 1152)))],
  ['all zero (valid encoding)', b64(new Uint8Array(1184))],
  ['1183 bytes', b64(good.slice(0, 1183))],
  ['1185 bytes', b64(new Uint8Array([...good, 0]))],
  ['empty', ''],
  ['1580 characters, not base64', '!'.repeat(1580)],
  ['1580 characters with a space in it', b64(good).slice(0, 700) + ' ' + b64(good).slice(701)],
  ['base64url alphabet', b64(withBytes((b) => b.fill(0xfb, 0, 3))).replace(/\+/g, '-').replace(/\//g, '_')],
  ['no padding (1579 characters)', b64(good).replace(/=+$/, '')],
  // atob ignores the unused low bits of the last character; e2ee.js therefore accepts this one.
  ['last character with unused bits set', b64(good).slice(0, 1578) + String.fromCharCode(b64(good).charCodeAt(1578) + 1) + '='],
];
const keys = [];
for (const [name, text] of keyCases) {
  let bytesOk = null;
  try {
    bytesOk = E.pqModulusOk(unb64(text));
  } catch { /* not base64 */ }
  let nobleEncaps;
  try {
    ml_kem768.encapsulate(new Uint8Array(Buffer.from(text, 'base64')), new Uint8Array(32));
    nobleEncaps = 'accepted';
  } catch {
    nobleEncaps = 'rejected';
  }
  keys.push({
    name,
    publicKey: text,
    js: E.isPqPublicKey(text) ? 'accepted' : 'rejected',
    fingerprint: await E.pqFingerprint(text),
    modulusOk: bytesOk,
    nobleEncaps,
  });
}

// --- ciphertexts of the wrong length (noble refuses; a native decapsulation must too)
const ctLen = [];
const sk2 = ml_kem768.keygen(seeds[2]).secretKey;
for (const n of [0, 1087, 1089, 2176]) {
  let js;
  try {
    ml_kem768.decapsulate(new Uint8Array(n), sk2);
    js = 'accepted';
  } catch {
    js = 'rejected';
  }
  ctLen.push({ key: 2, length: n, js });
}

await emit('mlkem', { keygen, encaps, reject, keys, ciphertextLength: ctLen }, import.meta.url,
  { seed: SEED, sources: ['public/js/e2ee.js', 'public/vendor/ml-kem.js'] });
void rng;
