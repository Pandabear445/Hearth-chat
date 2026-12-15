// Test vectors for attachments, the personal vault, chat backgrounds and push (milestone M1, package C), made by
// running the web client's and the server's own code:
//   - hearth/public/js/e2ee.js (encryptFile, sealVault, encryptDmLook, encryptGroupLook, padded) and their decrypt side
//   - attachments.js cleanFiles, secure.js cleanLook, files.js sha256Hex, my-reels.js (the vault list body)
//   - the server's web-push library (and http_ece under it) for RFC 8291 pushes
//   - the Android app's PushPayload.java / PushPolicy.java (javac) for reading a decrypted push
//
//   node gen-m1c.mjs           writes out/files.json, out/blobs.json, out/push.json (commit them)
//   node gen-m1c.mjs --check   makes them again and checks the committed ones still hold (CI)
//
// crypto.getRandomValues is seeded, so every e2ee.js output that only uses it (file keys, IVs, salts) is the same on
// every run and --check compares it byte for byte. ECDSA signatures (WebCrypto) and pushes (web-push makes its own
// key) are random: --check verifies and decrypts the committed ones with today's code instead. Negative vectors are
// only written when the JavaScript side refuses them too, and --check makes sure it still does.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createECDH, createHash, webcrypto } from 'node:crypto';
import { execFileSync, spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { E, HEARTH, e2eeSha256 } from './shim.mjs';
import { serverPushBody, serverApnsBody, sourceSha256 } from './lib/snippets.mjs';

const require = createRequire(HEARTH + 'package.json');
const webpush = require('web-push');
const ece = require('http_ece');
const store = new Map();
globalThis.localStorage = { getItem: (k) => (store.has(k) ? store.get(k) : null), setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) };
const A = await import(HEARTH + 'public/js/attachments.js');
const S = await import(HEARTH + 'public/js/secure.js');
const F = await import(HEARTH + 'public/js/files.js');
const R = await import(HEARTH + 'public/js/my-reels.js');

const check = process.argv.includes('--check');
const OUT = (n) => new URL(`./out/${n}`, import.meta.url);
const subtle = webcrypto.subtle;

// ------------------------------------------------------------------ seeded getRandomValues (what e2ee.js rand() calls)
let seed = null;
let counter = 0;
const seeded = (arr) => {
  const out = new Uint8Array(arr.buffer, arr.byteOffset, arr.byteLength);
  for (let i = 0; i < out.length; i += 32) {
    const block = createHash('sha256').update(`${seed}|${counter++}`).digest();
    out.set(block.subarray(0, Math.min(32, out.length - i)), i);
  }
  return arr;
};
const real = globalThis.crypto;
Object.defineProperty(globalThis, 'crypto', { configurable: true, value: { subtle: real.subtle, getRandomValues: (a) => (seed ? seeded(a) : real.getRandomValues(a)), randomUUID: () => real.randomUUID() } });
const reseed = (s) => { seed = `cindrly-m1c|${s}`; counter = 0; };

// ------------------------------------------------------------------ helpers
const hex = (b) => Buffer.from(b).toString('hex');
const unhex = (h) => new Uint8Array(Buffer.from(h, 'hex'));
const b64 = (b) => Buffer.from(b).toString('base64');
const b64url = (b) => Buffer.from(b).toString('base64url');
const wellFormed = (v) => JSON.parse(JSON.stringify(v), (_k, x) => (typeof x === 'string' ? x.toWellFormed() : x));
const refuses = async (f) => { try { await f(); return false; } catch { return true; } };
const fail = (why) => { throw new Error(why); };

// A fixed P-256 key from a fixed scalar: WebCrypto keys for e2ee.js, PKCS#8 and SPKI for Rust.
async function fixedKey(label, alg, usages) {
  const d = createHash('sha256').update(`cindrly-m1c-key|${label}`).digest();
  const ecdh = createECDH('prime256v1');
  ecdh.setPrivateKey(d);
  const pub = ecdh.getPublicKey();
  const jwk = { kty: 'EC', crv: 'P-256', d: b64url(d), x: b64url(pub.subarray(1, 33)), y: b64url(pub.subarray(33)), ext: true };
  const priv = await subtle.importKey('jwk', jwk, alg, true, usages);
  const { d: _d, ...pubJwk } = jwk;
  const pubKey = await subtle.importKey('jwk', pubJwk, alg, true, alg.name === 'ECDH' ? [] : ['verify']);
  return { priv, pkcs8: b64(await subtle.exportKey('pkcs8', priv)), spki: b64(await subtle.exportKey('spki', pubKey)) };
}
const ECDH = { name: 'ECDH', namedCurve: 'P-256' };
const ECDSA = { name: 'ECDSA', namedCurve: 'P-256' };
const K = {
  alice: await fixedKey('alice', ECDH, ['deriveBits']),
  bob: await fixedKey('bob', ECDH, ['deriveBits']),
  carol: await fixedKey('carol', ECDH, ['deriveBits']),
  aliceSign: await fixedKey('alice-sign', ECDSA, ['sign']),
  otherSign: await fixedKey('other-sign', ECDSA, ['sign']),
};
const groupRaw = new Uint8Array(createHash('sha256').update('cindrly-m1c|group raw epoch 3').digest());
const otherRaw = new Uint8Array(createHash('sha256').update('cindrly-m1c|group raw epoch 2').digest());
const keysOut = {
  ...Object.fromEntries(Object.entries(K).map(([n, k]) => [n, { pkcs8: k.pkcs8, spki: k.spki }])),
  groupRaw: b64(groupRaw), otherRaw: b64(otherRaw),
};

// ================================================================== files.json
async function filesVectors() {
  reseed('files');
  const sizes = [['empty', 0], ['one byte', 1], ['15 bytes', 15], ['16 bytes', 16], ['17 bytes', 17], ['a kilobyte', 1000], ['5000 bytes', 5000]];
  const encrypt = [];
  for (const [name, n] of sizes) {
    const plain = Uint8Array.from({ length: n }, (_, i) => (i * 31 + n) & 0xff);
    const { blob, k } = await E.encryptFile(plain.buffer);
    encrypt.push({ name, plain: hex(plain), k, blob: hex(blob), sha256: await F.sha256Hex(blob) });
  }
  const base = encrypt[3];
  const blob = unhex(base.blob);
  const flip = (i) => { const b = blob.slice(); b[i] ^= 1; return hex(b); };
  const otherKey = b64(new Uint8Array(32).fill(9));
  const reject = [
    { name: 'tag changed', k: base.k, blob: flip(blob.length - 1) },
    { name: 'ciphertext changed', k: base.k, blob: flip(12) },
    { name: 'iv changed', k: base.k, blob: flip(0) },
    { name: 'wrong key', k: otherKey, blob: base.blob },
    { name: 'tag cut short', k: base.k, blob: hex(blob.subarray(0, blob.length - 1)) },
    { name: 'only the iv', k: base.k, blob: hex(blob.subarray(0, 12)) },
    { name: 'shorter than an iv', k: base.k, blob: hex(blob.subarray(0, 5)) },
    { name: 'nothing', k: base.k, blob: '' },
    { name: 'key not base64', k: base.k.replace(/.$/, '!'), blob: base.blob },
    { name: 'empty file key', k: '', blob: base.blob },
    { name: 'another file (empty) with this key', k: base.k, blob: encrypt[0].blob },
  ];
  for (const c of reject) if (!(await refuses(() => E.decryptFile(c.k, unhex(c.blob))))) fail(`files: e2ee.js opens "${c.name}"`);
  // What atob reads the same as the 44-character key: e2ee.js opens these, so must the app.
  const accept = [
    { name: 'key without its padding', k: base.k.replace(/=$/, ''), blob: base.blob, plain: base.plain },
    { name: 'key with spaces and a line break', k: base.k.slice(0, 20) + ' \n' + base.k.slice(20), blob: base.blob, plain: base.plain },
  ];
  for (const c of accept) if (hex(await E.decryptFile(c.k, unhex(c.blob))) !== c.plain) fail(`files: e2ee.js refuses "${c.name}"`);

  const u = (id) => `/uploads/${id}`;
  const cleanCases = [
    ['not a list', { url: u('a1') }],
    ['a full entry', [{ url: u('abc123.jpg'), name: 'cat.jpg', type: 'image/jpeg', size: 1234, k: 'K'.repeat(43) + '=', w: 640, h: 480, th: { url: u('def456.jpg'), k: 'T'.repeat(43) + '=' }, alt: 'a cat', sp: 1 }]],
    ['tracking pixel and look-alike addresses dropped', [{ url: 'https://evil.example/p.gif' }, { url: '/uploads/../x' }, { url: '/uploads/a_b' }, { url: '/uploads/a.b.c' }, { url: '/uploads/a.123456789' }, { url: '/UPLOADS/a' }, { url: u('ABC.PNG') }, { url: u('x') }]],
    ['names, types and sizes as JavaScript makes them', [
      { url: u('a1'), name: 123, type: true, size: '12' },
      { url: u('a2'), name: 0, type: null, size: -5 },
      { url: u('a3'), name: ['a', null, 2], type: { x: 1 }, size: 'abc' },
      { url: u('a4'), name: false, size: [7] },
      { url: u('a5'), name: 1.5e21, size: '0x10' },
      { url: u('a6'), name: 0.000001, size: ' 1e3 ' },
      { url: u('a7'), name: 1e-7, size: true },
      { url: u('a8'), size: 1.5 },
      { url: u('a9'), size: '-Infinity' },
      { url: u('b1'), size: 'Infinity' },
      { url: u('b2'), size: '' },
      { url: u('b3'), size: '.5' },
    ]],
    ['long names cut at 255 UTF-16 units, a cut pair becomes U+FFFD', [{ url: u('a1'), name: 'x'.repeat(254) + '🔥tail', type: 't'.repeat(150) }, { url: u('a2'), name: 'y'.repeat(300) }]],
    ['thumbnails', [
      { url: u('a1'), th: null }, { url: u('a2'), th: 'x' }, { url: u('a3'), th: { url: 'https://evil.example/t' } },
      { url: u('a4'), th: [] }, { url: u('a5'), th: { url: u('t5'), k: 1 } }, { url: u('a6'), th: false },
    ]],
    ['alt text and spoiler', [
      { url: u('a1'), alt: '  line one\n\n\tline two\u0007  ', sp: true },
      { url: u('a2'), alt: '\u0000\u001f', sp: 2 },
      { url: u('a3'), alt: 5, sp: '1' },
      { url: u('a4'), alt: 'z'.repeat(999) + '🔥', sp: 1.0 },
      { url: u('a5'), alt: '   spaced ﻿', sp: false },
      { url: u('a6'), alt: '\u0085next', sp: null },
    ]],
    ['entries that are not objects', [null, 1, 'x', [u('a1')], true, { url: 5 }, { name: 'no url' }, { url: u('ok1') }]],
    ['other fields kept as sent', [{ url: u('a1'), k: 7, w: 'wide', extra: { deep: [1] } }]],
    ['at most 100', Array.from({ length: 130 }, (_, i) => ({ url: u(`f${i}`) }))],
  ];
  const clean = cleanCases.map(([name, input]) => ({ name, in: input, out: wellFormed(A.cleanFiles(input)) }));
  const uploadUrl = ['/uploads/abc', '/uploads/ABC123.webp', '/uploads/a.', '/uploads/.png', '/uploads/a.12345678', '/uploads/a.123456789',
    '/uploads/', 'uploads/a', '/uploads/a/b', '/uploads/a.b.c', '/uploads/a-b', '/uploads/é', ' /uploads/a', '/uploads/a ', '/uploads/a\n', '/UpLoads/a', '/uploadſ/a', '/uploads/\u212a', '/uploads/\u0131.png', '/uploads/a.\u017f']
    .map((url) => ({ url, ok: A.isUploadUrl(url) }));
  return { e2eeSha256: e2eeSha256(), encrypt, reject, accept, clean, uploadUrl };
}

// ================================================================== blobs.json
const AAD = (s) => new TextEncoder().encode(s);
// An lkd1 sealed by hand with a payload that is not 512 bytes: e2ee.js must refuse it after it decrypts.
async function lkd1Sized(len, { dmId, version, authorId }) {
  const bits = await subtle.deriveBits({ name: 'ECDH', public: await subtle.importKey('spki', Buffer.from(K.bob.spki, 'base64'), ECDH, false, []) }, K.alice.priv, 256);
  const base = await subtle.importKey('raw', bits, 'HKDF', false, ['deriveKey']);
  const salt = new Uint8Array(32).fill(1);
  const iv = new Uint8Array(12).fill(2);
  const key = await subtle.deriveKey({ name: 'HKDF', hash: 'SHA-256', salt, info: AAD(`hearth-dm-look-v1|${dmId}`) }, base, { name: 'AES-GCM', length: 256 }, false, ['encrypt']);
  const plain = new Uint8Array(len).fill(0x20);
  plain.set(AAD('{"bg":{"kind":"preset","preset":"dusk"},"dim":0}'));
  const ct = new Uint8Array(await subtle.encrypt({ name: 'AES-GCM', iv, additionalData: AAD(`hearth-lkd1|${dmId}|${version}|${authorId}`) }, key, plain));
  return `lkd1:${b64(salt)}:${b64(iv)}:${b64(ct)}`;
}
// A raw r||s signature as DER, which WebCrypto (and the app) must not take.
function derSig(sigB64) {
  const raw = Buffer.from(sigB64, 'base64');
  const int = (b) => { let i = 0; while (i < b.length - 1 && b[i] === 0) i++; b = b.subarray(i); return b[0] & 0x80 ? Buffer.concat([Buffer.from([0]), b]) : b; };
  const r = int(raw.subarray(0, 32)); const s = int(raw.subarray(32));
  const body = Buffer.concat([Buffer.from([2, r.length]), r, Buffer.from([2, s.length]), s]);
  return Buffer.concat([Buffer.from([0x30, body.length]), body]).toString('base64');
}

async function blobsVectors() {
  // padded(): lengths around each step.
  const padded = [1, 2, 254, 255, 256, 257, 511, 512, 4094, 4095, 4096, 4097, 5119, 5120, 5121]
    .map((n) => ({ n, len: E.padded(n === 1 ? 0 : 'x'.repeat(n - 2)).length }));

  reseed('vault');
  const vk = await E.vaultKey(K.alice.priv, K.alice.spki);
  const vaultCases = [
    ['saved', 'm_abc123', { n: 'remember this' }],
    ['scheduled', 's_1|c_9|', { t: 'see you at 5 🔥', f: [], ts: 1760000000000 }],
    ['nicknames', 'u_alice', { v: 1, n: 4, names: { u_bob: 'Bobby', u_eve: 'Zoë' }, pad: '   ' }],
    ['myreels', 'u_alice', { v: 1, n: 2, list: [{ k: 't', id: '7300000000000000001', at: 1760000000000 }], pad: '' }],
    ['wordfilter', 'u_alice', { v: 1, words: ['a\u0001b', 'tab\there', 'quote"back\\slash/'], frac: 0.25, big: 1e21, tiny: 1.5e-7, neg: -0, flag: true, none: null }],
    ['sound', 'snd_1', { name: 'Airhorn', emoji: '📯', volume: 0.8, k: 'K'.repeat(43) + '=' }],
    ['sound-layout', 'layout', { order: ['snd_1', 'snd_2'], cols: 4 }],
    ['recall-deck', 'deck_1', { title: 'Big deck', cards: Array.from({ length: 60 }, (_, i) => ({ q: `question ${i} ${'é'.repeat(i % 7)}`, a: `answer ${i}` })) }],
  ];
  const vault = [];
  for (const [kind, id, payload] of vaultCases) {
    const text = await E.sealVault(vk, kind, id, payload);
    if (JSON.stringify(await E.openVault(vk, kind, id, text)) !== JSON.stringify(payload)) fail('vault: does not open');
    vault.push({ kind, id, payload, text });
  }

  // The list bodies My Reels saves (the pad that makes the JSON a multiple of 16 KiB), as my-reels.js makes them.
  const vaultBodies = [];
  for (const items of [[], [{ k: 't', id: '7300000000000000001', at: 5 }], Array.from({ length: 40 }, (_, i) => ({ k: 'i', id: `Code${i}_x`, ty: i % 2 ? 'p' : 'reel', at: 1760000000000 + i }))]) {
    let put = null;
    const reels = R.createMyReels({
      api: async (method, _p, body) => (method === 'GET' ? { data: null } : ((put = body), { updatedAt: 1 })),
      vaultKey: async () => vk, me: () => 'u_alice', store: { get: () => null, set: () => {} },
    });
    await reels.add(items);
    const body = await E.openVault(vk, 'myreels', 'u_alice', put.data);
    const { pad, ...rest } = body;
    vaultBodies.push({ step: 16384, in: rest, out: body });
  }

  reseed('dm-look');
  const dmLook = [];
  const looks = [
    { bg: { kind: 'preset', preset: 'dusk' }, dim: 0 },
    { bg: { kind: 'image', url: '/uploads/abc123.bin', k: 'K'.repeat(43) + '=', w: 1920, h: 1080, type: 'image/webp' }, dim: 0.35 },
    { bg: { kind: 'preset', preset: 'aurora-2' }, dim: 0.8, note: 'ünïcödé 🔥' },
  ];
  for (const [i, payload] of looks.entries()) {
    const c = { dmId: `dm_${i}`, version: [1, 7, 1000000000][i], authorId: 'u_alice', payload };
    c.text = await E.encryptDmLook({ myPriv: K.alice.priv, theirPub: K.bob.spki, ...c });
    const back = await E.decryptDmLook({ myPriv: K.bob.priv, theirPub: K.alice.spki, ...c, text: c.text });
    if (JSON.stringify(back.payload) !== JSON.stringify(payload)) fail('lkd1 does not open');
    dmLook.push(c);
  }

  // Group backgrounds: the bytes before the signature are fixed by the seed; WebCrypto's signatures are random, so a
  // few are made until one of them is high-S (WebCrypto does not normalise s, and such a signature must verify).
  let groupLook;
  for (let tries = 0; ; tries++) {
    reseed('group-look');
    groupLook = [];
    for (let i = 0; i < 12; i++) {
      const c = { serverId: `s_${i % 3}`, epoch: [3, 3, 999999999][i % 3], version: 1 + i, authorId: 'u_alice', payload: looks[i % looks.length] };
      const raw = groupRaw;
      c.text = await E.encryptGroupLook({ raw, signKey: K.aliceSign.priv, ...c });
      const r = await E.decryptGroupLook({ raw, ...c, authorSignPub: K.aliceSign.spki, text: c.text });
      if (!r.verified) fail('lkc1 does not verify');
      delete c.epoch;
      groupLook.push(c);
    }
    if (groupLook.some((c) => Buffer.from(c.text.split(':')[5], 'base64')[32] >= 0x80)) break;
    if (tries > 20) fail('no high-S signature');
  }

  // Negative vectors: each one is checked here to be refused by e2ee.js as well.
  const reject = [];
  const v0 = vault[0];
  const vparts = v0.text.split(':');
  const flipB64 = (s, at = -3) => { const b = Buffer.from(s, 'base64'); b[(b.length + at) % b.length] ^= 1; return b.toString('base64'); };
  for (const [name, over] of [
    ['vault: another kind', { vkind: 'scheduled' }],
    ['vault: another id', { id: 'm_other' }],
    ['vault: someone else opens it', { who: 'bob' }],
    ['vault: ciphertext changed', { text: `x1:${vparts[1]}:${flipB64(vparts[2])}` }],
    ['vault: iv changed', { text: `x1:${flipB64(vparts[1], 0)}:${vparts[2]}` }],
    ['vault: cut short', { text: v0.text.slice(0, -8) }],
    ['vault: no x1 prefix', { text: v0.text.slice(3) }],
    ['vault: another prefix', { text: 'x2:' + v0.text.slice(3) }],
    ['vault: no ciphertext', { text: `x1:${vparts[1]}` }],
  ]) {
    const c = { kind: 'vault', name, who: 'alice', vkind: v0.kind, id: v0.id, text: v0.text, ...over };
    const key = await E.vaultKey(K[c.who].priv, K[c.who].spki);
    if (!(await refuses(() => E.openVault(key, c.vkind, c.id, c.text)))) fail(`e2ee.js opens ${name}`);
    reject.push(c);
  }
  const d0 = dmLook[1];
  const dparts = d0.text.split(':');
  for (const [name, over] of [
    ['lkd1: moved to another DM', { dmId: 'dm_other' }],
    ['lkd1: an older version', { version: d0.version - 1 }],
    ['lkd1: another author', { authorId: 'u_bob' }],
    ['lkd1: version 0', { version: 0 }],
    ['lkd1: version over 10^9', { version: 1000000001 }],
    ['lkd1: a third person opens it', { who: 'carol' }],
    ['lkd1: opened against the wrong key', { theirPub: K.carol.spki }],
    ['lkd1: ciphertext changed', { text: [dparts[0], dparts[1], dparts[2], flipB64(dparts[3])].join(':') }],
    ['lkd1: salt changed', { text: [dparts[0], flipB64(dparts[1], 0), dparts[2], dparts[3]].join(':') }],
    ['lkd1: cut short', { text: d0.text.slice(0, -10) }],
    ['lkd1: an extra part', { text: d0.text + ':x' }],
    ['lkd1: called lkc1', { text: 'lkc1' + d0.text.slice(4) }],
    ['lkd1: a payload of 511 bytes', { text: await lkd1Sized(511, d0) }],
    ['lkd1: a payload of 513 bytes', { text: await lkd1Sized(513, d0) }],
  ]) {
    const c = { kind: 'lkd1', name, who: 'bob', theirPub: K.alice.spki, dmId: d0.dmId, version: d0.version, authorId: d0.authorId, text: d0.text, ...over };
    if (!(await refuses(() => E.decryptDmLook({ myPriv: K[c.who].priv, ...c })))) fail(`e2ee.js opens ${name}`);
    reject.push(c);
  }
  const g0 = groupLook[1];
  const gp = g0.text.split(':');
  const gtext = (i, v) => gp.map((x, j) => (j === i ? v : x)).join(':');
  const otherSig = await E.sign(K.otherSign.priv, `hearth-lkc1|${g0.serverId}|${gp[1]}|${g0.version}|${g0.authorId}|${gp.slice(1, 5).join(':')}`);
  for (const [name, over, unsigned] of [
    ['lkc1: a lower epoch written in', { text: gtext(1, '2') }],
    ['lkc1: a higher epoch written in', { text: gtext(1, '4') }],
    ['lkc1: the key of another epoch', { raw: b64(otherRaw) }],
    ['lkc1: moved to another group', { serverId: 's_other' }],
    ['lkc1: an older version', { version: g0.version - 1 }],
    ['lkc1: another author', { authorId: 'u_bob' }],
    ['lkc1: epoch 0', { text: gtext(1, '0') }],
    ['lkc1: epoch with a leading zero', { text: gtext(1, '03') }],
    ['lkc1: ciphertext changed', { text: gtext(4, flipB64(gp[4])) }],
    ['lkc1: cut short (no signature)', { text: gp.slice(0, 5).join(':') }],
    ['lkc1: called lkd1', { text: gtext(0, 'lkd1') }],
    ['lkc1: signature changed', { text: gtext(5, flipB64(gp[5], 10)) }, true],
    ['lkc1: signature in DER', { text: gtext(5, derSig(gp[5])) }, true],
    ['lkc1: signed by someone else', { text: gtext(5, otherSig) }, true],
    ['lkc1: no signature', { text: gtext(5, '') }, true],
  ]) {
    const c = { kind: 'lkc1', name, serverId: g0.serverId, version: g0.version, authorId: g0.authorId, text: g0.text, ...over, ...(unsigned ? { unsigned: true } : {}) };
    const raw = c.raw ? new Uint8Array(Buffer.from(c.raw, 'base64')) : groupRaw;
    let refused;
    try {
      const r = await E.decryptGroupLook({ raw, ...c, authorSignPub: K.aliceSign.spki });
      refused = unsigned && !r.verified;
    } catch { refused = !unsigned; }
    if (!refused) fail(`e2ee.js accepts ${name}`);
    reject.push(c);
  }

  const L = (bg, dim) => ({ bg, dim });
  const img = { kind: 'image', url: '/uploads/abc123.bin', k: 'K'.repeat(43) + '=', w: 640, h: 480, type: 'image/png' };
  const cleanLook = [
    L({ kind: 'preset', preset: 'dusk' }, 0.35), L({ kind: 'preset', preset: 'dusk', extra: 1 }, 2), L({ kind: 'preset', preset: 'Dusk' }, 0),
    L({ kind: 'preset', preset: 'a'.repeat(32) }, -1), L({ kind: 'preset', preset: 'a'.repeat(33) }, 0), L({ kind: 'preset', preset: '1a' }, 0),
    L(img, 0.125), L(img, 0.005), L(img, 0.015), L(img, 0.7949999), L(img, '0.5'), L(img, null), L({ ...img, w: 20001, h: -1 }, 0.1),
    L({ ...img, w: 1.5, h: '480' }, 0.1), L({ ...img, w: -0, h: 20000 }, 0.1), L({ ...img, type: 'image/svg+xml' }, 0), L({ ...img, url: '/uploads/abc.png' }, 0),
    L({ ...img, url: '/uploads/ABC.bin' }, 0), L({ ...img, k: 'K'.repeat(43) }, 0), L({ ...img, k: 'K'.repeat(42) + '-=' }, 0), L({ ...img, kind: 'video' }, 0),
    L([], 0), L(null, 0), { dim: 0.5 }, [], 'x', null, { bg: { kind: 'image', ...img, extra: '<script>' }, dim: 0.3, more: true },
  ].map((x) => ({ in: x, out: S.cleanLook(x) }));

  // Number.prototype.toString for doubles of every size (what JSON.stringify writes inside every payload): 3000 from
  // seeded bits, plus some that need the closest of several shortest spellings.
  const le = (x) => { const b = Buffer.alloc(8); b.writeDoubleLE(x); return b.toString('hex'); };
  const numbers = [];
  for (let i = 0; i < 3000; i++) {
    const b = createHash('sha256').update(`cindrly-m1c|number|${i}`).digest();
    const x = b.readDoubleBE(0) * (i % 3 === 0 ? 1 : 0) + (i % 3 === 1 ? b.readUInt32BE(8) / (1 + b[12]) : 0) + (i % 3 === 2 ? Number(b.readBigUInt64BE(16) >> BigInt(b[24] % 64)) / 10 ** (b[25] % 20) : 0);
    if (Number.isFinite(x)) numbers.push({ bits: b.subarray(0, 8).toString('hex'), x: le(x), js: String(x) });
  }
  for (const x of [2208545687094781.2, 5e-324, 1.7976931348623157e308, 0.1 + 0.2, 1e21, 1e-7, 123e-20, -0]) numbers.push({ x: le(x), js: String(x) });

  // Vault items JSON.parse reads and a strict JSON reader would not: a cut emoji (saved and scheduled messages keep
  // what app.js sliced in UTF-16 units), nesting deeper than 128, a number beyond a double and a leading byte-order
  // mark (the last two sealed here with the vault key around chosen bytes). `expect` is what the page holds, written
  // as JSON.stringify would once made well formed.
  reseed('vault-odd');
  const wellFormed = (x) => JSON.stringify(x, (k, y) => (typeof y === 'string' ? y.toWellFormed() : y));
  const vbits = await subtle.deriveBits({ name: 'ECDH', public: await subtle.importKey('spki', Buffer.from(K.alice.spki, 'base64'), ECDH, false, []) }, K.alice.priv, 256);
  const vraw = await subtle.deriveKey({ name: 'HKDF', hash: 'SHA-256', salt: AAD('hearth-vault-salt'), info: AAD('hearth-vault-v1') }, await subtle.importKey('raw', vbits, 'HKDF', false, ['deriveKey']), { name: 'AES-GCM', length: 256 }, false, ['encrypt']);
  const sealRaw = async (kind, id, plain) => {
    const iv = new Uint8Array(12); crypto.getRandomValues(iv);
    return `x1:${b64(iv)}:${b64(new Uint8Array(await subtle.encrypt({ name: 'AES-GCM', iv, additionalData: AAD(`hearth-vault|${kind}|${id}`) }, vraw, plain)))}`;
  };
  let deepest = 'end'; for (let i = 0; i < 200; i++) deepest = i % 2 ? { d: deepest } : [deepest];
  const vaultOdd = [];
  for (const [kind, id, payload] of [
    ['scheduled', 's_1|c_9|', { t: '🔥🔥🔥'.slice(0, 5), f: [{ name: ('n'.repeat(254) + '🔥.jpg').slice(0, 255) }], ts: 1760000000000 }],
    ['saved', 'm_deep', { n: 'deep', p: deepest }],
    ['saved', 'm_big', Buffer.from('{"n":1e400,"m":-1e400}')],
    ['nicknames', 'u_alice', Buffer.concat([Buffer.from([0xef, 0xbb, 0xbf]), Buffer.from('{"v":1,"n":0,"names":{}}  ')])],
  ]) {
    const text = Buffer.isBuffer(payload) ? await sealRaw(kind, id, payload) : await E.sealVault(vk, kind, id, payload);
    vaultOdd.push({ kind, id, text, expect: wellFormed(await E.openVault(vk, kind, id, text)) });
  }
  // Spellings e2ee.js opens (x1 is not signed; AES-GCM guards the bytes, not their base64): the padding left out, and a
  // part after the ciphertext, which openBytes ignores.
  const [, xiv, xct] = vault[0].text.split(':');
  for (const text of [`x1:${xiv.replace(/=+$/, '')}:${xct}`, `${vault[0].text}:x`]) {
    vaultOdd.push({ kind: vault[0].kind, id: vault[0].id, text, expect: wellFormed(await E.openVault(vk, vault[0].kind, vault[0].id, text)) });
  }
  return { e2eeSha256: e2eeSha256(), keys: keysOut, padded, numbers, vault, vaultBodies, vaultOdd, dmLook, groupLook, cleanLook, reject };
}

// ================================================================== push.json
async function javaRun(lines, now) {
  if (spawnSync('javac', ['-version'], { stdio: 'ignore' }).status !== 0) return null;
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'cindrly-m1c-java-'));
  try {
    const src = `package app.hearth.mobile;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
public class Check {
  static String q(String s) {
    if (s == null) return "null";
    StringBuilder b = new StringBuilder("\\"");
    for (char c : s.toCharArray()) {
      if (c == '"' || c == '\\\\') b.append('\\\\').append(c);
      else if (c < 0x20 || c > 0x7e) b.append(String.format("\\\\u%04x", (int) c));
      else b.append(c);
    }
    return b.append('"').toString();
  }
  static byte[] hex(String h) { byte[] o = new byte[h.length() / 2]; for (int i = 0; i < o.length; i++) o[i] = (byte) Integer.parseInt(h.substring(2 * i, 2 * i + 2), 16); return o; }
  static String str(String h) { return new String(hex(h), StandardCharsets.UTF_8); }
  public static void main(String[] a) throws Exception {
    long now = Long.parseLong(a[1]);
    for (String line : Files.readAllLines(Paths.get(a[0]))) {
      String[] p = line.split(" ", -1);
      switch (p[0]) {
        case "payload": {
          PushPayload x = PushPayload.parse(hex(p[1]));
          if (x == null) { System.out.println("null"); break; }
          // HearthNotifications.showPush, with the app's name left out of the title (the Swift extension keeps the alert's).
          boolean call = x.tag.startsWith("call:");
          boolean fresh = !call || PushPolicy.freshCall(x.at, now);
          String body = call && !fresh ? "Missed call" : PushPolicy.clean(x.body, 240);
          if (body.isEmpty()) body = "New activity";
          String pub = call && !fresh ? "Missed call" : PushPolicy.clean(x.generic, 60);
          if (pub.isEmpty()) pub = x.generic.isEmpty() ? body : "New activity";
          String tag = call && !fresh ? "missed-" + x.tag : x.tag;
          System.out.println("{\\"title\\":" + q(x.title) + ",\\"body\\":" + q(x.body) + ",\\"tag\\":" + q(x.tag) + ",\\"url\\":" + q(x.url)
            + ",\\"at\\":\\"" + x.at + "\\",\\"generic\\":" + q(x.generic) + ",\\"show\\":{\\"title\\":" + q(PushPolicy.clean(x.title, 120))
            + ",\\"body\\":" + q(body) + ",\\"tag\\":" + q(tag) + ",\\"ring\\":" + (call && fresh) + ",\\"missed\\":" + (call && !fresh) + ",\\"public\\":" + q(pub) + "}}");
          break;
        }
        case "clean": System.out.println(q(PushPolicy.clean(str(p[1]), Integer.parseInt(p[2])))); break;
        case "policy": {
          String s = str(p[1]);
          System.out.println("{\\"open\\":" + q(PushPolicy.safeOpenPath(s)) + ",\\"tag\\":" + PushPolicy.validTag(s) + ",\\"vapid\\":" + PushPolicy.validVapid(s)
            + ",\\"instance\\":" + q(PushPolicy.instanceFor(s)) + ",\\"ring\\":" + q(PushPolicy.ringingCallPath(s)) + ",\\"channel\\":" + q(PushPolicy.channelFor(s)) + "}");
          break;
        }
        case "fresh": System.out.println(PushPolicy.freshCall(Long.parseLong(p[1]), Long.parseLong(p[2]))); break;
        default: throw new IllegalArgumentException(p[0]);
      }
    }
  }
}`;
    fs.writeFileSync(path.join(tmp, 'Check.java'), src);
    fs.writeFileSync(path.join(tmp, 'cases.txt'), lines.join('\n'));
    const n = (f) => path.join(HEARTH, 'mobile', 'native', f);
    execFileSync('javac', ['-encoding', 'UTF-8', '-d', tmp, n('PushPolicy.java'), n('PushPayload.java'), path.join(tmp, 'Check.java')], { stdio: 'pipe' });
    const out = execFileSync('java', ['-cp', tmp, 'app.hearth.mobile.Check', path.join(tmp, 'cases.txt'), String(now)], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
    return out.trimEnd().split('\n').map((l) => wellFormed(JSON.parse(l)));
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}

const NOW = 1760000000000;
function payloadCases() {
  const s = (x) => Buffer.from(x, 'utf8');
  const deep = (n) => '['.repeat(n) + ']'.repeat(n);
  return [
    '{"title":"Hearth","body":"New message","tag":"d:abc123","url":"/#m/xyz789","at":1760000000000,"_":"   "}',
    '{"title":"Alex","body":"Sent you a message","tag":"d:abc","url":"/#m/42","at":1790000000000,"generic":"New message","_":"    "}',
    '{"tag":"c:a","_":"' + ' '.repeat(4096 - 20) + '"}', '{"tag":"c:a","_":"' + ' '.repeat(4097 - 20) + '"}',
    '', '[]', '{}', '{"title":"x"}', '{"tag":"c:<script>"}', '{"tag":""}', '{"tag":"c:' + 'a'.repeat(99) + '"}', '{"tag":"c:' + 'a'.repeat(98) + '"}',
    '{"tag":"c:a"} x', '{"tag":"c:a"', '{"tag":"c:a","t":"a\\qb"}', '{"tag":"c:a","t":"a\nb"}',
    '{"x":{"y":[1,"}",{"z":null}]},"tag":"c:abc","ok":true,"no":false,"n":null}',
    '{"tag":"c:a","x":' + deep(33) + '}', '{"tag":"c:a","x":' + deep(32) + '}',
    '{"tag":"c:a","title":"caf\\u00e9 \\"x\\" \\/ \\\\"}', '{"tag":"c:a","title":"\\ud83d\\udd25"}', '{"tag":"c:a","title":"\\ud83d alone"}',
    '{"tag":"c:a","url":"https://evil.example/"}', '{"tag":"c:a","title":"one","title":"two"}', '{"tag":"c:a","title":"one","title":{}}',
    '{"tag":"c:a","at":"soon"}', '{"tag":"c:a","title":5}', ' \r\n\t{ "tag" : "c:a" , "at" : 2 } \n',
    '{"tag":"c:a","title":"\\u+041"}', '{"tag":"c:a","title":"\\u-041"}', '{"tag":"c:a","title":"\\u00g1"}', '{"tag":"c:a","title":"\\u00"}',
    '{"tag":"c:a","at":1e400}', '{"tag":"c:a","at":1e999999999999}', '{"tag":"c:a","at":-5}', '{"tag":"c:a","at":1.9e3}', '{"tag":"c:a","at":1.}',
    '{"tag":"c:a","at":-.5}', '{"tag":"c:a","at":1760000000000.9}', '{"tag":"c:a","at":1e}', '{"tag":"c:a","at":--1}', '{"tag":"c:a","at":1-2}',
    '{"tag":"c:a","at":tru}', '{"tag":"c:a","at":9.3e18}', '{"tag":"c:a","at":1E+2}', '{"tag":"c:a","at":0.5e1}',
    `{"tag":"call:dm:abc","title":"Alex","body":"hi","url":"/#call/dm:abc","at":${NOW - 5000}}`,
    `{"tag":"call:dm:abc","title":"Alex","body":"hi","url":"/#call/dm:abc","at":${NOW - 121000}}`,
    `{"tag":"call:abc","generic":"Incoming call","at":${NOW + 300001}}`,
    '{"tag":"call:dm:abc","at":0}', '{"tag":"d:abc","title":"","body":""}', '{"tag":"d:abc","generic":"   "}',
    '{"tag":"c:abc","title":"' + 't'.repeat(200) + '","body":"a\\u202eb","generic":"' + 'g'.repeat(70) + '"}',
    '{"tag":"c:abc","title":"evil‮\u0085txt  ‎  x","body":"\\u0007bell\\t\\ttabs"}',
    '{"tag":"c:abc","url":"/#call/dm:abc/x"}', '{"tag":"c:abc","url":"/#updates\\n"}', '{"tag":"c:abc","url":"/#scheduled"}',
  ].map(s).concat([
    Buffer.from('7b22746167223a22633a61222c227469746c65223a2261ff62227d', 'hex'), // bad UTF-8 in a string
    Buffer.from('7b22746167223a22633a61222c227469746c65223a22e282227d', 'hex'), // a cut three-byte sequence
    Buffer.from('efbbbf7b22746167223a22633a61227d', 'hex'), // a byte-order mark first
    Buffer.from('7b22746167223a22633a61222c227469746c65223a22c080227d', 'hex'), // an overlong NUL
  ]);
}
const CLEAN = [['evil‮\u0000txt', 50], ['a‎b', 50], ['a⁦b⁩c‪', 50], ['x'.repeat(500), 120], ['', 10],
  ['🔥🔥🔥', 2], ['abc', 0], ['  a  b  ', 50], ['\u0007bell', 50], ['x\u0085y', 50], ['\t\ttabs\t', 50], ['ab cd', 4], ['a  b', 50], ['é'.repeat(130), 120]];
const POLICY = ['/', '/#m/abc123', '/#c/abc', '/#d/abc', '/#call/dm:abc', '/#call/abc', '/#updates', '/#study', '/#scheduled', 'https://evil.example/',
  '//evil.example', '/#m/ABC', '/#m/abc?x', '/#call/dm:abc/x', '', '/#invite/abc', '/x', '/#m/' + 'a'.repeat(64), '/#m/' + 'a'.repeat(65),
  'call:dm:abc', 'call:abc', 'call:', 'call:ABC', 'missed-call:dm:abc_1', 'd:abc', 'c:abc', 'c:ab c', 'event:abc', 'https://a.example', 'https://zoë.example',
  'BNcRdreALRFXTkOOUHK1EtK2wtaz5Ry4YfYCA_0QTpQtUbVlUls0VJXg7A8u-Ts1XbjhazAkj7I99e8QcYP7DkM', 'ANcRdreALRFXTkOOUHK1EtK2wtaz5Ry4YfYCA_0QTpQtUbVlUls0VJXg7A8u-Ts1XbjhazAkj7I99e8QcYP7DkM'];
const FRESH = [[NOW - 119000, NOW], [NOW - 120000, NOW], [NOW - 121000, NOW], [NOW + 300000, NOW], [NOW + 300001, NOW], [0, NOW], [-1, NOW],
  ['9223372036854775807', NOW], ['-9223372036854775808', NOW], [NOW, '-9223372036854775808']];

function phone(label) {
  const ecdh = createECDH('prime256v1');
  ecdh.setPrivateKey(createHash('sha256').update(`cindrly-m1c-phone|${label}`).digest());
  const auth = createHash('sha256').update(`cindrly-m1c-auth|${label}`).digest().subarray(0, 16);
  return { ecdh, auth, out: { d: b64url(ecdh.getPrivateKey()), auth: b64url(auth), p256dh: b64url(ecdh.getPublicKey()) } };
}
const P = { a: phone('a'), b: phone('b') };
const eceOpen = (encB64, ph) => ece.decrypt(Buffer.from(encB64, 'base64'), { version: 'aes128gcm', privateKey: ph.ecdh, authSecret: b64url(ph.auth) });

const SERVER = serverPushBody(HEARTH);
// What Apple gets for an iPhone (server/apns.js apnsBody, run as is), with `enc` padded by the server's pushBody.
const apnsBody = serverApnsBody(HEARTH, { webpush, pad: (p) => SERVER.pushBody(p, SERVER.APNS_PUSH_MAX_BYTES), brandName: () => 'Cindrly' });

async function pushVectors(java) {
  const plains = [
    // The server's own pushBody (server/index.js, run as is: lib/snippets.mjs), so a change to its fields or padding
    // changes these vectors.
    ['what the server sends (pushBody, 256-byte steps)', SERVER.pushBody({ title: 'Zoë 🔥', body: 'Sent you a message', tag: 'd:abc123', url: '/#m/xyz789', at: NOW, generic: 'New message' })],
    ['the largest UnifiedPush one', JSON.stringify({ title: 't', body: 'b', tag: 'c:a', url: '/', at: NOW, _: ' '.repeat(SERVER.PUSH_MAX_BYTES - 55) })],
    ['empty', ''],
  ];
  const decrypt = [];
  for (const [name, text] of plains) {
    decrypt.push({ name, phone: 'a', enc: b64(webpush.encrypt(P.a.out.p256dh, P.a.out.auth, text, 'aes128gcm').cipherText), plain: hex(Buffer.from(text)) });
  }
  const text = plains[0][1];
  for (const rs of [18, 100, 4096]) {
    const sender = createECDH('prime256v1'); sender.generateKeys();
    const body = ece.encrypt(Buffer.from(text), { version: 'aes128gcm', dh: P.b.out.p256dh, authSecret: P.b.out.auth, rs, privateKey: sender, salt: b64url(Buffer.alloc(16, rs)) });
    decrypt.push({ name: `records of ${rs} bytes (http_ece)`, phone: 'b', enc: b64(body), plain: hex(Buffer.from(text)) });
  }
  const sender = createECDH('prime256v1'); sender.generateKeys();
  decrypt.push({ name: 'zero padding after the delimiter (http_ece pad)', phone: 'b', plain: hex(Buffer.from(text)),
    enc: b64(ece.encrypt(Buffer.from(text), { version: 'aes128gcm', dh: P.b.out.p256dh, authSecret: P.b.out.auth, rs: 4096, pad: 40, privateKey: sender })) });
  decrypt.push({ name: 'enc in base64url without padding', phone: 'a', plain: decrypt[0].plain, enc: Buffer.from(decrypt[0].enc, 'base64').toString('base64url') });
  for (const c of decrypt) if (hex(eceOpen(c.enc, P[c.phone])) !== c.plain) fail(`push: http_ece does not open ${c.name}`);

  const body = Buffer.from(decrypt[0].enc, 'base64');
  const edit = (f) => { const b = Buffer.from(body); f(b); return b64(b); };
  // A record whose plaintext ends with the wrong delimiter (1 in the last record), sealed by hand with the right keys.
  const wrongDelimiter = (() => {
    const salt = Buffer.alloc(16, 7);
    const eph = createECDH('prime256v1'); eph.generateKeys();
    const keys = ece.encrypt(Buffer.from('x'), { version: 'aes128gcm', dh: P.a.out.p256dh, authSecret: P.a.out.auth, privateKey: eph, salt: b64url(salt) });
    // Same keys, same salt: http_ece's record 0 nonce; seal "x" 0x01 instead of "x" 0x02.
    const { createCipheriv, hkdfSync } = require('node:crypto');
    const ikm = Buffer.from(hkdfSync('sha256', eph.computeSecret(P.a.ecdh.getPublicKey()), P.a.auth, Buffer.concat([Buffer.from('WebPush: info\0'), P.a.ecdh.getPublicKey(), eph.getPublicKey()]), 32));
    const cek = Buffer.from(hkdfSync('sha256', ikm, salt, Buffer.from('Content-Encoding: aes128gcm\0'), 16));
    const nonce = Buffer.from(hkdfSync('sha256', ikm, salt, Buffer.from('Content-Encoding: nonce\0'), 12));
    const seal = (plain) => { const c = createCipheriv('aes-128-gcm', cek, nonce); return Buffer.concat([c.update(plain), c.final(), c.getAuthTag()]); };
    const header = keys.subarray(0, 86);
    return { one: b64(Buffer.concat([header, seal(Buffer.from([0x78, 0x01]))])), zeros: b64(Buffer.concat([header, seal(Buffer.alloc(5))])), check: b64(Buffer.concat([header, seal(Buffer.from([0x78, 0x02]))])) };
  })();
  if (eceOpen(wrongDelimiter.check, P.a).toString() !== 'x') fail('push: the hand-sealed record is wrong');
  const reject = [
    { name: 'tag changed', enc: edit((b) => { b[b.length - 1] ^= 1; }) },
    { name: 'ciphertext changed', enc: edit((b) => { b[90] ^= 1; }) },
    { name: 'salt changed', enc: edit((b) => { b[0] ^= 1; }) },
    { name: 'the server key changed (off the curve)', enc: edit((b) => { b[40] ^= 1; }) },
    { name: 'the server key is not uncompressed', enc: edit((b) => { b[21] = 0x05; }) },
    { name: 'idlen 64', enc: edit((b) => { b[20] = 64; }) },
    { name: 'cut inside the header', enc: b64(body.subarray(0, 50)) },
    { name: 'cut inside the record', enc: b64(body.subarray(0, body.length - 20)) },
    { name: 'a record of 16 bytes', enc: b64(body.subarray(0, 86 + 16)) },
    { name: 'to another phone', enc: decrypt[0].enc, phone: 'b' },
    { name: 'the last record ends with 1', enc: wrongDelimiter.one },
    { name: 'a record of only zeros', enc: wrongDelimiter.zeros },
    { name: 'records split at another size', enc: edit((b) => { b.writeUInt32BE(100, 16); }) },
  ].map((c) => ({ phone: 'a', ...c }));
  for (const c of reject) if (!(await refuses(() => eceOpen(c.enc, P[c.phone])))) fail(`push: http_ece opens ${c.name}`);

  // APNs bodies as the server sends them: the routing fields beside `enc` (parse_apns), and `enc` opening to the
  // server's padded push (the iOS extension's path). `plain` is fixed (pushBody is); `json` is not (enc is random).
  const apns = [];
  for (const [name, payload, kind, generic] of [
    ['a message', { title: 'Zoë 🔥', body: 'Sent you a message', tag: 'd:abc123', url: '/#m/xyz789', at: NOW, generic: 'New message' }, 'message', 'New message'],
    ['a call', { title: 'Alex', body: 'Incoming call', tag: 'call:dm:abc', url: '/#call/dm:abc', at: NOW }, 'call', 'Incoming call'],
    ['names too long for Apple (the hidden-preview text instead)', { title: 'é'.repeat(200), body: '🔥'.repeat(300), generic: 'g'.repeat(100), tag: 'c:abc', url: '/#c/abc', at: NOW }, 'message', 'New activity'],
  ]) {
    const json = apnsBody(payload, P.a.out, kind, generic);
    if (!json) fail(`apns: no body for ${name}`);
    apns.push({ name, phone: 'a', json, plain: hex(eceOpen(JSON.parse(json).enc, P.a)) });
  }
  const out = { phones: { a: P.a.out, b: P.b.out }, decrypt, reject, apns, now: NOW };
  if (java) {
    const pc = payloadCases();
    const lines = [...pc.map((b) => `payload ${hex(b)}`), ...CLEAN.map(([s, m]) => `clean ${hex(Buffer.from(s))} ${m}`),
      ...POLICY.map((s) => `policy ${hex(Buffer.from(s))}`), ...FRESH.map(([a, n]) => `fresh ${a} ${n}`)];
    const res = await javaRun(lines, NOW);
    if (!res) return out;
    let i = 0;
    out.payloads = pc.map((b) => ({ in: hex(b), out: res[i++] }));
    out.clean = CLEAN.map(([s, max]) => ({ in: s, max, out: res[i++] }));
    out.policy = POLICY.map((s) => ({ in: s, ...res[i++] }));
    out.fresh = FRESH.map(([at, now]) => ({ at: String(at), now: String(now), ok: res[i++] }));
  }
  return out;
}

// ================================================================== write or check
const files = await filesVectors();
const blobs = await blobsVectors();
const push = await pushVectors(true);
const write = (n, v) => fs.writeFileSync(OUT(n), JSON.stringify(v, null, 1) + '\n');
// The drift alarm (drift.mjs) checks these: push.json follows the Android app's push reader, not the web client.
// Also the server's side of the push protocol (pushBody, apnsBody, its Web Push libraries) and HearthKit's push reader,
// the iPhone reference the Rust extension code replaces: a change to any of them must regenerate these vectors.
const PUSH_SOURCES = ['mobile/native/PushPayload.java', 'mobile/native/PushPolicy.java', 'server/index.js#pushBody', 'server/apns.js#apnsBody',
  'package-lock.json#push-libraries', 'mobile/ios-native/HearthKit/Sources/HearthKit/PushPayload.swift', 'mobile/ios-native/HearthKit/Sources/HearthKit/WebPushDecrypt.swift'];
const pushSources = Object.fromEntries(PUSH_SOURCES.map((p) => [p, sourceSha256(HEARTH, p)]));

if (!check) {
  if (!push.payloads) fail('javac is needed to make push.json (the Android app\'s PushPayload.java is the reference)');
  fs.mkdirSync(OUT(''), { recursive: true });
  write('files.json', files); write('blobs.json', blobs); write('push.json', { sources: pushSources, ...push });
  console.log('wrote out/files.json, out/blobs.json, out/push.json');
  process.exit(0);
}

let failed = 0;
const same = (what, a, b) => {
  if (JSON.stringify(a) === JSON.stringify(b)) return console.log('PASS ', what);
  failed++;
  console.log('FAIL ', what);
};
const saved = { files: JSON.parse(fs.readFileSync(OUT('files.json'))), blobs: JSON.parse(fs.readFileSync(OUT('blobs.json'))), push: JSON.parse(fs.readFileSync(OUT('push.json'))) };
// files.json and most of blobs.json are fixed by the seed: compared whole.
for (const k of ['encrypt', 'reject', 'accept', 'clean', 'uploadUrl']) same(`files ${k}`, files[k], saved.files[k]);
for (const k of ['keys', 'padded', 'numbers', 'vault', 'vaultBodies', 'vaultOdd', 'dmLook', 'cleanLook']) same(`blobs ${k}`, blobs[k], saved.blobs[k]);
// Group backgrounds: the same bytes up to the signature, and each committed signature still verifies.
const unsigned = (l) => l.map((c) => ({ ...c, text: c.text.split(':').slice(0, 5).join(':') }));
same('blobs groupLook (up to the signature)', unsigned(blobs.groupLook), unsigned(saved.blobs.groupLook));
let ok = true;
for (const c of saved.blobs.groupLook) {
  const r = await E.decryptGroupLook({ raw: groupRaw, ...c, authorSignPub: K.aliceSign.spki });
  ok = ok && r.verified && JSON.stringify(r.payload) === JSON.stringify(c.payload);
}
same('blobs groupLook: committed signatures verify with WebCrypto', ok, true);
// Negative vectors: the same refusals by today's e2ee.js (the blob texts are fixed, except those built from signatures).
same('blobs reject (names)', blobs.reject.map((c) => c.name), saved.blobs.reject.map((c) => c.name));
ok = true;
for (const c of saved.blobs.reject) {
  try {
    if (c.kind === 'vault') { await E.openVault(await E.vaultKey(K[c.who].priv, K[c.who].spki), c.vkind, c.id, c.text); ok = false; }
    else if (c.kind === 'lkd1') { await E.decryptDmLook({ myPriv: K[c.who].priv, ...c }); ok = false; }
    else {
      const r = await E.decryptGroupLook({ raw: c.raw ? new Uint8Array(Buffer.from(c.raw, 'base64')) : groupRaw, ...c, authorSignPub: K.aliceSign.spki });
      if (!c.unsigned || r.verified) ok = false;
    }
  } catch (e) { if (c.unsigned) ok = false; }
  if (!ok) { console.log('  accepted:', c.name); break; }
}
same('blobs reject: e2ee.js still refuses every one', ok, true);
// Pushes are random: the committed ones still open (and the negative ones still don't) with the server's library.
ok = saved.push.decrypt.every((c) => hex(eceOpen(c.enc, P[c.phone])) === c.plain);
same('push decrypt: http_ece opens the committed pushes', ok, true);
ok = true;
for (const c of saved.push.reject) if (!(await refuses(() => eceOpen(c.enc, P[c.phone])))) { ok = false; console.log('  opened:', c.name); }
same('push reject: http_ece refuses every one', ok, true);
same('push phones', push.phones, saved.push.phones);
// APNs bodies: the same routing fields and the same padded push (pushBody, apnsBody), and the committed ones still open.
const noEnc = (l) => l.map((c) => ({ ...c, json: JSON.stringify({ ...JSON.parse(c.json), enc: undefined }) }));
same('push apns (server/apns.js apnsBody, server/index.js pushBody)', noEnc(push.apns), noEnc(saved.push.apns || []));
same('push apns: http_ece opens the committed enc', (saved.push.apns || []).every((c) => hex(eceOpen(JSON.parse(c.json).enc, P[c.phone])) === c.plain), true);
same('push sources (server push code, HearthKit, the Android reader)', pushSources, saved.push.sources);
if (push.payloads) {
  for (const k of ['payloads', 'clean', 'policy', 'fresh']) same(`push ${k} (PushPayload.java / PushPolicy.java)`, push[k], saved.push[k]);
} else console.log('SKIP  push payloads: no javac here');
if (files.e2eeSha256 !== saved.files.e2eeSha256) {
  console.log('::warning title=Cindrly vectors::hearth/public/js/e2ee.js changed since apps/vectors/out/files.json was made. ' +
    'If the vectors still pass, run `node gen-m1c.mjs` in hearth/apps/vectors and commit the result.');
}
if (failed) {
  console.log('::error title=Protocol changed::the web client, the server or the Android app no longer produce the committed vectors (files, blobs, push). Update the Rust core (hearth/apps/core) in the same PR, then run `node gen-m1c.mjs`.');
  process.exit(1);
}
console.log('M1-C vectors match the web client, the server and the Android app');
