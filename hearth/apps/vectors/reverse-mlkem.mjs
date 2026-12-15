// Reverse harness, ML-KEM-768: every case Rust (libcrux) made with fresh randomness must check out with the web
// client's own code: the same public key and fingerprint from the seed (e2ee.js pqKeyPair, pqFingerprint), the key is
// accepted (isPqPublicKey), and noble decapsulates Rust's ciphertext to Rust's shared secret.
// Usage: node reverse-mlkem.mjs <from-rust.json>
import fs from 'node:fs';
import { E, HEARTH, hex, unhex, unb64 } from './lib/vec.mjs';

const { ml_kem768 } = await import(HEARTH + 'public/vendor/ml-kem.js');
const doc = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
let ok = 0;
const bad = [];
for (const [i, c] of doc.cases.entries()) {
  const why = [];
  const seed = unhex(c.seed);
  const kp = E.pqKeyPair(seed);
  if (kp.publicKey !== c.publicKey) why.push('public key from seed differs');
  if (!E.isPqPublicKey(c.publicKey)) why.push('e2ee.js refuses the public key');
  if ((await E.pqFingerprint(c.publicKey)) !== c.fingerprint) why.push('fingerprint differs');
  const ss = ml_kem768.decapsulate(unb64(c.ciphertext), kp.secretKey);
  if (hex(ss) !== c.sharedSecret) why.push('noble decapsulates to another secret');
  if (why.length) bad.push(`case ${i}: ${why.join(', ')}`);
  else ok++;
}
// Control: the check is not vacuous. A changed ciphertext must give another secret (implicit rejection).
if (doc.cases.length) {
  const c = doc.cases[0];
  const ct = unb64(c.ciphertext);
  ct[100] ^= 1;
  if (hex(ml_kem768.decapsulate(ct, E.pqKeyPair(unhex(c.seed)).secretKey)) === c.sharedSecret) bad.push('control: a changed ciphertext still gave the secret');
}
for (const b of bad.slice(0, 10)) console.log('FAIL ', b);
console.log(`SUMMARY mlkem: ${ok}/${doc.cases.length} Rust-made cases open with the real e2ee.js/ml-kem.js`);
if (bad.length || !doc.cases.length) process.exit(1);
