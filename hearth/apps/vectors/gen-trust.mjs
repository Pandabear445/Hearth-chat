// Fixed test vectors for the trust rules (pins, trust on first use, post-quantum pins, which keys vouch for what),
// made by RUNNING the web client's real e2ee.js (checkPin, checkPins, acceptPin, pinnedKeys, pinnedUntil, retiredPins,
// listedPastKeys, notePqListed, pinPq, pinnedPq, changeSeenAt) and secure.js (signKeysFor, pqKeyOf).
//   node gen-trust.mjs           writes out/trust.json (commit it)
//   node gen-trust.mjs --check   CI: today's e2ee.js and secure.js give the same answers, step by step
// One device's store (localStorage) goes through a story, step by step, with the clock (Date.now) set at each step;
// every step records its answer and the whole store after it. The Rust tests replay the story on cindrly_keys::pins::PinStore.
import fs from 'node:fs';
import { webcrypto, createHash, createECDH } from 'node:crypto';

const store = new Map();
globalThis.localStorage = { getItem: (k) => (store.has(k) ? store.get(k) : null), setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) };
const { E, HEARTH } = await import('./shim.mjs');
const { createSecure } = await import(HEARTH + 'public/js/secure.js');

const OUT = new URL('./out/trust.json', import.meta.url);
const check = process.argv.includes('--check');
const group = JSON.parse(fs.readFileSync(new URL('./out/group.json', import.meta.url), 'utf8'));
const ME = 'me';
const T = 1_800_000_000_000;
const MIN = 60000;

// Canonical P-256 keys (SPKI base64), made from labels.
const SPKI = Buffer.from('3059301306072a8648ce3d020106082a8648ce3d030107034200', 'hex');
const key = (label) => {
  const ecdh = createECDH('prime256v1');
  ecdh.setPrivateKey(createHash('sha256').update(`trust|${label}`).digest());
  return Buffer.concat([SPKI, ecdh.getPublicKey()]).toString('base64');
};
const K = Object.fromEntries(['b1', 'b1s', 'b2', 'b2s', 'c1', 'c1s', 'd1', 'd1s', 'e1', 'e1s', 'e2', 'g1', 'g1s', 'x1', 'x1s'].map((n) => [n, key(n)]));
const F = Array.from({ length: 13 }, (_, i) => [key(`f${i}`), key(`f${i}s`)]);
const A = group.people.alice;
const C = group.people.carol;
const signKeyA = await webcrypto.subtle.importKey('pkcs8', Buffer.from(A.signPkcs8, 'base64'), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
const signKeyC = await webcrypto.subtle.importKey('pkcs8', Buffer.from(C.signPkcs8, 'base64'), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
const fpA = await E.pqFingerprint(A.pqPublicKey);

const steps = [];
let now = T;
Date.now = () => now;
const snapshot = () => ({ pins: JSON.parse(store.get(`hearth.pins.${ME}`) || '{}'), seen: JSON.parse(store.get(`hearth.pinseen.${ME}`) || '{}') });
const S = { me: { id: ME }, users: {} };
let pqRecord = null;
globalThis.fetch = async () => new Response(JSON.stringify(pqRecord), { status: 200, headers: { 'content-type': 'application/json' } });
const sec = createSecure({ S });
async function step(name, op, args, run, at = now) {
  now = at;
  let out;
  try { out = await run(); } catch (e) { out = { error: e.code || e.message }; }
  if (out instanceof Set) out = [...out].sort();
  steps.push({ name, op, now, ...args, out: out === undefined ? null : out, ...snapshot() });
}
const checkPin = (name, user, at) => step(name, 'checkPin', { user }, () => E.checkPin(ME, user), at);
const signKeys = (name, user, past, when, at) => step(name, 'signKeysFor', { user, past, at: when }, () => sec.signKeysFor(user, { past, at: when }), at);
const pinnedKeys = (name, user, when) => step(name, 'pinnedKeys', { user, at: when }, () => E.pinnedKeys(ME, user, when));
const pinnedUntil = (name, user, local) => step(name, 'pinnedUntil', { user, local }, () => E.pinnedUntil(ME, user, { local }));
const pqKeyOf = async (name, user, record) => {
  pqRecord = record;
  // A fresh key manager each time: pqKeyOf keeps answers per session.
  await step(name, 'pqKeyOf', { user, record }, () => createSecure({ S }).pqKeyOf(user));
};

// bob: first sight, then his keys change, the server lists his old ones as past keys, this device accepts the new ones.
const bob1 = { id: 'bob', publicKey: K.b1, signPublicKey: K.b1s };
const bob2 = { id: 'bob', publicKey: K.b2, signPublicKey: K.b2s, pastKeys: [{ publicKey: K.b1, signPublicKey: K.b1s, retiredAt: T + 30 * MIN }] };
await checkPin('first sight pins bob', bob1);
await checkPin('the same keys again', bob1, T + MIN);
await checkPin('yourself is never pinned', { id: ME, publicKey: K.x1, signPublicKey: K.x1s });
await signKeys('bob now', bob1, true, 0);
await checkPin('bob listed with new keys: changed, change seen now', bob2, T + 40 * MIN);
await checkPin('still changed; the first time seen stays', bob2, T + 50 * MIN);
await step('change seen at', 'changeSeenAt', { user: bob2 }, () => E.changeSeenAt(ME, bob2));
await pinnedUntil('pinned key counts until the server\'s earlier date', bob2, true);
await pinnedUntil('undated: the server\'s date only', bob2, false);
await signKeys('changed: pinned key for what was written before', bob2, true, T + 10 * MIN, T + 60 * MIN);
await signKeys('changed: nothing for what was written after', bob2, true, T + 35 * MIN, T + 60 * MIN);
await signKeys('changed, undated', bob2, true, 0, T + 60 * MIN);
await signKeys('changed, not the past', bob2, false, T + 10 * MIN, T + 60 * MIN);
await step('listed past keys at a time', 'listedPastKeys', { user: bob2, at: T + 20 * MIN }, () => E.listedPastKeys(bob2, T + 20 * MIN));
await step('accept bob\'s new keys', 'acceptPin', { user: bob2 }, () => E.acceptPin(ME, bob2), T + 70 * MIN);
await pinnedKeys('after accepting: old key until the server\'s date', bob2, T + 20 * MIN);
await pinnedKeys('after the server\'s date', bob2, T + 31 * MIN);
await pinnedKeys('undated: no old keys', bob2, 0);
await signKeys('accepted: new key now, old for the past', bob2, true, T + 20 * MIN, T + 80 * MIN);
await step('retired pins', 'retiredPins', { user: bob2 }, () => E.retiredPins(ME, bob2));
const bobBack = { id: 'bob', publicKey: K.b1, signPublicKey: K.b1s };
await checkPin('the server lists bob\'s old keys again: changed', bobBack, T + 90 * MIN);
await signKeys('an old key listed again is never new', bobBack, true, 0, T + 90 * MIN);

// carol: pinned before she had a signing key; the first one listed is filled in. dave: verified with none, so a new
// signing key is a change.
await checkPin('carol without a signing key', { id: 'carol', publicKey: K.c1, signPublicKey: null });
await checkPin('carol\'s first signing key is filled in', { id: 'carol', publicKey: K.c1, signPublicKey: K.c1s });
await checkPin('dave without a signing key', { id: 'dave', publicKey: K.d1 });
await step('dave verified (no signing key)', 'acceptPin', { user: { id: 'dave', publicKey: K.d1 } }, () => E.acceptPin(ME, { id: 'dave', publicKey: K.d1 }));
await checkPin('verified dave gets a signing key: changed', { id: 'dave', publicKey: K.d1, signPublicKey: K.d1s });

// Records that leave keys out, blank them or spell them oddly.
await checkPin('carol: neither key field (a placeholder): ok', { id: 'carol' });
await checkPin('carol: identity key left out, signing key there: changed', { id: 'carol', signPublicKey: K.c1s });
await checkPin('carol: identity key null: changed', { id: 'carol', publicKey: null, signPublicKey: K.c1s });
await checkPin('carol: signing key field left out (not a whole record): ok', { id: 'carol', publicKey: K.c1 });
await checkPin('carol: signing key null: changed', { id: 'carol', publicKey: K.c1, signPublicKey: null });
await checkPin('carol deleted, no keys: ok', { id: 'carol', deleted: true, publicKey: null, signPublicKey: null });
await checkPin('carol deleted but a signing key: changed', { id: 'carol', deleted: true, publicKey: null, signPublicKey: K.c1s });
await checkPin('first sight of a key without padding: not pinned', { id: 'gina', publicKey: K.g1.slice(0, 122), signPublicKey: K.g1s });
await checkPin('first sight with a non-canonical signing key: pinned without it', { id: 'gina', publicKey: K.g1, signPublicKey: K.g1s.slice(0, 122) });
await checkPin('accepting a record with no identity key changes nothing', { id: 'gina', publicKey: '' });
await step('acceptPin with no identity key', 'acceptPin', { user: { id: 'gina', publicKey: '' } }, () => E.acceptPin(ME, { id: 'gina', publicKey: '' }));

// Post-quantum pins.
const eve = { id: 'eve', publicKey: K.e1, signPublicKey: K.e1s, pq: 'ZXZlLXBxLWZwLTEyMzQ=' };
await step('member list: eve pinned and her PQ key noted', 'checkPins', { users: [eve, { ...bob2 }, { id: ME, publicKey: K.x1 }, { id: 'hal', publicKey: K.x1, pq: 'short' }] }, () => E.checkPins(ME, [eve, { ...bob2 }, { id: ME, publicKey: K.x1 }, { id: 'hal', publicKey: K.x1, pq: 'short' }]));
await step('eve has a PQ pin', 'pinnedPq', { user: eve }, () => E.pinnedPq(ME, eve));
await pqKeyOf('eve listed without her PQ key: refused (downgrade)', { id: 'eve', publicKey: K.e1, signPublicKey: K.e1s });
await pqKeyOf('hal: none listed, none pinned: P-256 alone', { id: 'hal', publicKey: K.x1 });
await step('accepting eve\'s same identity key keeps the PQ pin', 'acceptPin', { user: { id: 'eve', publicKey: K.e1, signPublicKey: K.e1s } }, () => E.acceptPin(ME, { id: 'eve', publicKey: K.e1, signPublicKey: K.e1s }));
await step('pinPq for another identity key does nothing', 'pinPq', { user: { id: 'eve', publicKey: K.e2 }, fp: 'other-fp-xxxx' }, () => E.pinPq(ME, { id: 'eve', publicKey: K.e2 }, 'other-fp-xxxx'));
await step('pinPq replaces the fingerprint', 'pinPq', { user: eve, fp: 'newer-fp-xxxx' }, () => E.pinPq(ME, eve, 'newer-fp-xxxx'));
await step('notePqListed leaves an existing PQ pin', 'notePqListed', { user: { ...eve, pq: 'third-fp-xxxx' } }, () => E.notePqListed(ME, { ...eve, pq: 'third-fp-xxxx' }));
await step('accepting eve\'s new identity key starts the PQ pin over', 'acceptPin', { user: { id: 'eve', publicKey: K.e2, signPublicKey: null } }, () => E.acceptPin(ME, { id: 'eve', publicKey: K.e2, signPublicKey: null }));
await step('no PQ pin for the new key', 'pinnedPq', { user: { id: 'eve', publicKey: K.e2 } }, () => E.pinnedPq(ME, { id: 'eve', publicKey: K.e2 }));
await step('notePqListed for yourself does nothing', 'notePqListed', { user: { id: ME, publicKey: K.x1, pq: 'my-own-fp-xx' } }, () => E.notePqListed(ME, { id: ME, publicKey: K.x1, pq: 'my-own-fp-xx' }));

// pqKeyOf against what the server answers (alice from group.json: a real ML-KEM key, signed by her signing key).
const alice = { id: 'alice', publicKey: A.publicKey, signPublicKey: A.signPublicKey, pq: fpA };
const sigA = await E.signPqKey(signKeyA, 'alice', A.publicKey, A.pqPublicKey);
const good = { publicKey: A.publicKey, pqPublicKey: A.pqPublicKey, pqSig: sigA };
await checkPin('alice pinned', alice);
await pqKeyOf('alice\'s PQ key from another identity key: refused', alice, { ...good, publicKey: C.publicKey });
await pqKeyOf('alice\'s PQ key signed by someone else: refused', alice, { ...good, pqSig: await E.signPqKey(signKeyC, 'alice', A.publicKey, A.pqPublicKey) });
await pqKeyOf('alice\'s PQ key not the fingerprint listed: refused', alice, { ...good, pqPublicKey: C.pqPublicKey, pqSig: await E.signPqKey(signKeyA, 'alice', A.publicKey, C.pqPublicKey) });
await pqKeyOf('a PQ key signed for another account: refused', alice, { ...good, pqSig: await E.signPqKey(signKeyA, 'carol', A.publicKey, A.pqPublicKey) });
await pqKeyOf('alice\'s PQ key checks out and is pinned', alice, good);
await pqKeyOf('alice listed without it now: refused', { id: 'alice', publicKey: A.publicKey, signPublicKey: A.signPublicKey });
await pqKeyOf('alice with a changed signing key: refused (no trusted key)', { ...alice, signPublicKey: C.signPublicKey }, good);

// Listed past keys: only canonical ones with a usable date, at most 10.
const lst = { id: 'ivy', publicKey: K.x1, pastKeys: [
  { publicKey: F[0][0], signPublicKey: F[0][1], retiredAt: T },
  { publicKey: F[1][0].slice(0, 122), signPublicKey: F[1][1], retiredAt: T },
  { publicKey: F[2][0], signPublicKey: 'junk', retiredAt: String(T + 1) },
  { publicKey: F[3][0], signPublicKey: F[3][1], retiredAt: T + 99 * MIN },
  { publicKey: F[4][0], signPublicKey: F[4][1], retiredAt: -1 },
  { publicKey: F[5][0], signPublicKey: F[5][1], retiredAt: 'soon' },
  ...F.slice(6, 12).map(([e, s], i) => ({ publicKey: e, signPublicKey: s, retiredAt: T - i })),
] };
await step('listed past keys, filtered', 'listedPastKeys', { user: lst, at: T - 3 }, () => E.listedPastKeys(lst, T - 3), T + MIN);
await step('listed past keys, undated', 'listedPastKeys', { user: lst, at: 0 }, () => E.listedPastKeys(lst, 0), T + MIN);

// frank changes keys twelve times; each is accepted: at most 10 old keys, oldest dropped.
for (let i = 0; i < 12; i++) {
  const u = { id: 'frank', publicKey: F[i][0], signPublicKey: F[i][1] };
  if (i === 0) await checkPin('frank first sight', u, T + i * 60 * MIN);
  else {
    await checkPin(`frank change ${i}`, u, T + i * 60 * MIN);
    await step(`frank accepted ${i}`, 'acceptPin', { user: u }, () => E.acceptPin(ME, u), T + i * 60 * MIN + 5 * MIN);
  }
}
await pinnedKeys('frank\'s old keys at a time', { id: 'frank', publicKey: F[11][0] }, T + 5 * 60 * MIN + MIN);
await checkPin('frank back to an old key', { id: 'frank', publicKey: F[5][0], signPublicKey: F[5][1] }, T + 13 * 60 * MIN);
await step('accept frank\'s old key again: it leaves the old list', 'acceptPin', { user: { id: 'frank', publicKey: F[5][0], signPublicKey: F[5][1] } }, () => E.acceptPin(ME, { id: 'frank', publicKey: F[5][0], signPublicKey: F[5][1] }), T + 14 * 60 * MIN);

const out = { e2eeSha256: createHash('sha256').update(fs.readFileSync(HEARTH + 'public/js/e2ee.js')).digest('hex'), secureSha256: createHash('sha256').update(fs.readFileSync(HEARTH + 'public/js/secure.js')).digest('hex'), me: ME, steps };
if (!check) {
  fs.writeFileSync(OUT, JSON.stringify(out, null, 1) + '\n');
  console.log('wrote', OUT.pathname, `(${steps.length} steps)`);
  process.exit(0);
}
const saved = JSON.parse(fs.readFileSync(OUT, 'utf8'));
// (pqSig: WebCrypto's ECDSA signatures are randomised; every other byte is fixed.)
const norm = (x) => JSON.stringify(x, (k, v) => (k === 'pqSig' ? undefined : v));
if (norm(saved.steps) !== norm(out.steps)) {
  const i = saved.steps.findIndex((s, j) => norm(s) !== norm(out.steps[j]));
  console.log(`FAIL  trust rules changed at step ${i}: ${saved.steps[i] && saved.steps[i].name}`);
  console.log('::error title=Protocol changed::e2ee.js or secure.js changed a trust rule. Update hearth/apps/core (cindrly-keys pins.rs) in the same PR, then run `node gen-trust.mjs`.');
  process.exit(1);
}
console.log('PASS  trust vectors match e2ee.js and secure.js');
