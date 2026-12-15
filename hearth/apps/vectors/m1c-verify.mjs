// Reverse harness, step 2: the web client's real e2ee.js (and the server's http_ece for pushes) opens everything the
// Rust core made in step 1 (vec-m1c), with Rust's own random keys, IVs, salts and signatures.
// For the formats whose only randomness is crypto.getRandomValues, e2ee.js is also handed Rust's random bytes and must
// then write exactly the same text: byte-for-byte proof for random payloads, not only "it opens".
// Usage: node m1c-verify.mjs <rust.json>
import fs from 'node:fs';
import assert from 'node:assert/strict';
import { createECDH } from 'node:crypto';
import { createRequire } from 'node:module';
import { E, HEARTH } from './shim.mjs';

const require = createRequire(HEARTH + 'package.json');
const ece = require('http_ece');
const r = JSON.parse(fs.readFileSync(process.argv[2]));
const blobs = JSON.parse(fs.readFileSync(new URL('./out/blobs.json', import.meta.url)));
const push = JSON.parse(fs.readFileSync(new URL('./out/push.json', import.meta.url)));
const subtle = globalThis.crypto.subtle;

// getRandomValues that hands out queued bytes (Rust's), so e2ee.js makes the same choices Rust made.
let queue = [];
const real = globalThis.crypto;
Object.defineProperty(globalThis, 'crypto', { configurable: true, value: { subtle: real.subtle, randomUUID: () => real.randomUUID(),
  getRandomValues: (a) => {
    if (!queue.length) return real.getRandomValues(a);
    const next = queue.shift();
    assert.equal(next.length, a.length, 'e2ee.js asked for a different number of random bytes');
    a.set(next);
    return a;
  } } });
const b64 = (s) => new Uint8Array(Buffer.from(s, 'base64'));
const hex = (b) => Buffer.from(b).toString('hex');
const importPriv = async (name, alg, use) => subtle.importKey('pkcs8', b64(blobs.keys[name].pkcs8), alg, false, use);
const ECDH = { name: 'ECDH', namedCurve: 'P-256' };
const alice = await importPriv('alice', ECDH, ['deriveBits']);
const bob = await importPriv('bob', ECDH, ['deriveBits']);
const raw = b64(blobs.keys.groupRaw);
const signPub = blobs.keys.aliceSign.spki;

let pass = 0;
const counts = {};
const ok = (what) => { pass++; counts[what] = (counts[what] || 0) + 1; };

for (const c of r.files) {
  const blob = Buffer.from(c.blob, 'hex');
  assert.equal(hex(await E.decryptFile(c.k, blob)), c.plain, 'file opens');
  queue = [b64(c.k), blob.subarray(0, 12)];
  const again = await E.encryptFile(Buffer.from(c.plain, 'hex'));
  assert.equal(hex(again.blob), c.blob, 'e2ee.js makes the same blob');
  ok('files (opened, and the same bytes)');
}

const vk = await E.vaultKey(alice, blobs.keys.alice.spki);
for (const c of r.vault) {
  assert.deepEqual(await E.openVault(vk, c.kind, c.id, c.text), c.payload);
  queue = [b64(c.text.split(':')[1])];
  assert.equal(await E.sealVault(vk, c.kind, c.id, c.payload), c.text, 'e2ee.js seals the same x1');
  if (c.kind === 'myreels') assert.equal(new TextEncoder().encode(JSON.stringify(c.payload)).length % 16384, 0, 'list padded to 16 KiB');
  ok('vault x1 (opened, and the same bytes)');
}

for (const c of r.dmLook) {
  const back = await E.decryptDmLook({ myPriv: bob, theirPub: blobs.keys.alice.spki, ...c });
  assert.deepEqual(back.payload, c.payload);
  const [, salt, iv] = c.text.split(':');
  queue = [b64(salt), b64(iv)];
  assert.equal(await E.encryptDmLook({ myPriv: alice, theirPub: blobs.keys.bob.spki, ...c }), c.text, 'e2ee.js seals the same lkd1');
  ok('dm background lkd1 (opened, and the same bytes)');
}

const signKey = await importPriv('aliceSign', { name: 'ECDSA', namedCurve: 'P-256' }, ['sign']);
for (const c of r.groupLook) {
  const back = await E.decryptGroupLook({ raw, ...c, authorSignPub: signPub });
  assert.deepEqual(back.payload, c.payload);
  assert.equal(back.verified, true, 'Rust signature verified by WebCrypto');
  const p = c.text.split(':');
  assert.equal(E.lookEpoch(c.text), Number(p[1]));
  queue = [b64(p[2]), b64(p[3])];
  const again = (await E.encryptGroupLook({ raw, ...c, epoch: Number(p[1]), signKey })).split(':');
  assert.equal(again.slice(0, 5).join(':'), p.slice(0, 5).join(':'), 'e2ee.js seals the same lkc1 up to its signature');
  ok('group background lkc1 (opened, signature verified, the same bytes)');
}

const phones = Object.fromEntries(Object.entries(push.phones).map(([n, p]) => {
  const ecdh = createECDH('prime256v1');
  ecdh.setPrivateKey(Buffer.from(p.d, 'base64url'));
  return [n, { ecdh, auth: p.auth }];
}));
for (const c of r.push) {
  const ph = phones[c.phone];
  const plain = ece.decrypt(Buffer.from(c.enc, 'base64'), { version: 'aes128gcm', privateKey: ph.ecdh, authSecret: ph.auth });
  assert.equal(hex(plain), c.plain);
  assert.equal(Buffer.from(c.enc, 'base64').readUInt32BE(16), c.rs);
  ok('push aes128gcm (opened by http_ece)');
}

for (const [what, n] of Object.entries(counts)) console.log(`PASS  JS opens Rust: ${n} x ${what}`);
console.log(`JS SUMMARY: ${pass} passed, 0 failed`);
