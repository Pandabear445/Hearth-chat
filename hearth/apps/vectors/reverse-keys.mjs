// Reverse harness, secure.js side: the M2 exit criterion. Each case is a rotation the Rust key manager (cindrly-keys)
// decided on and made after a member was kicked (cindrly-vec reverse keys, see reverse/keys.rs). The web client's real
// secure.js runs as each remaining member (bob himself included: his own copy) and must take the new epoch as the key
// to write with, keep its own copy, and open and verify bob's channel message written with it. It must also refuse the
// same copy offered as another member's, or with a wrong key check, and the kicked member must have got nothing.
// Usage: node reverse-keys.mjs <from-rust.json>
import fs from 'node:fs';
import assert from 'node:assert/strict';

const store = new Map();
globalThis.localStorage = { getItem: (k) => (store.has(k) ? store.get(k) : null), setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) };
globalThis.indexedDB = { open() { const r = { error: new Error('no IndexedDB here') }; setImmediate(() => r.onerror && r.onerror()); return r; } };
console.warn = () => {};
const { E, HEARTH } = await import('./shim.mjs');
const { createSecure } = await import(HEARTH + 'public/js/secure.js');

const r = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const ECDH = { name: 'ECDH', namedCurve: 'P-256' };
const ECDSA = { name: 'ECDSA', namedCurve: 'P-256' };
const unb64 = (s) => new Uint8Array(Buffer.from(s, 'base64'));
const settle = async () => { for (let i = 0; i < 20; i++) await new Promise((res) => setTimeout(res, 0)); };

async function person(p) {
  const seed = p.pqSeed ? unb64(p.pqSeed) : null;
  const pq = seed ? E.pqKeyPair(seed).publicKey : null;
  const sign = await crypto.subtle.importKey('pkcs8', unb64(p.signPkcs8), ECDSA, false, ['sign']);
  const record = { id: p.id, username: p.id, publicKey: p.publicKey, signPublicKey: p.signPublicKey, ...(pq ? { pq: await E.pqFingerprint(pq) } : {}) };
  const pqRecord = pq ? { publicKey: p.publicKey, pqPublicKey: pq, pqSig: await E.signPqKey(sign, p.id, p.publicKey, pq) } : null;
  return { id: p.id, seed, sign, record, pqRecord, me: { ...record, ...(pq ? { pqPublicKey: pq, pqSig: pqRecord.pqSig } : {}) },
    priv: await crypto.subtle.importKey('pkcs8', unb64(p.pkcs8), ECDH, false, ['deriveBits']) };
}

// The web client as `me`, in a server with these members, its server answering from these records.
function client(me, people, sid, members) {
  store.clear();
  E.clearCaches();
  const posted = [];
  const byId = Object.fromEntries(people.map((p) => [p.id, p]));
  globalThis.fetch = async (url, opts = {}) => {
    const path = String(url).replace(/^\/api/, '');
    const method = opts.method || 'GET';
    const body = opts.body ? JSON.parse(opts.body) : null;
    let m;
    let out = {};
    if (method === 'GET' && (m = path.match(/^\/users\/([^/]+)$/))) out = byId[m[1]] ? byId[m[1]].record : null;
    else if (method === 'GET' && (m = path.match(/^\/users\/([^/]+)\/pq-key$/))) out = byId[m[1]] ? byId[m[1]].pqRecord : null;
    else if (path === '/users/pq-keys') out = { keys: Object.fromEntries(body.ids.filter((id) => byId[id] && byId[id].pqRecord).map((id) => [id, byId[id].pqRecord])) };
    else posted.push({ method, path, body });
    if (out === null) return new Response(JSON.stringify({ error: 'no', code: 'not_found' }), { status: 404 });
    return new Response(JSON.stringify(out), { status: 200, headers: { 'content-type': 'application/json' } });
  };
  const S = { me: me.me, users: Object.fromEntries(people.filter((p) => p.id !== me.id).map((p) => [p.id, p.record])), servers: [{ id: sid, memberIds: members }], dms: [], privateKey: me.priv, signKey: me.sign, pqSeed: me.seed };
  return { sec: createSecure({ S }), posted };
}

let n = { cases: 0, accepted: 0, opened: 0, refused: 0 };
for (const c of r.cases) {
  const people = await Promise.all(c.people.map(person));
  const byId = Object.fromEntries(people.map((p) => [p.id, p]));
  // What the rotation holds: a copy for every remaining member and nobody else, each for the key the server lists for
  // them (w2 with their post-quantum key when they have one, w1 otherwise), nobody deferred.
  assert.deepEqual(Object.keys(c.wraps).sort(), [...c.remaining].sort(), 'a copy for exactly the remaining members');
  assert.ok(!(c.kicked in c.wraps) && !(c.kicked in c.pubs) && !(c.kicked in c.pqs), 'nothing for the kicked member');
  assert.deepEqual(c.deferred, []);
  assert.equal(c.epoch, 2, 'the next epoch');
  for (const id of c.remaining) {
    const p = byId[id];
    assert.equal(E.wrapFormat(c.wraps[id]), p.seed ? 'w2' : 'w1', `${id}: w2 exactly for a post-quantum key`);
    assert.equal(c.pubs[id], p.record.publicKey);
    if (id !== 'bob') assert.equal(c.pqs[id], p.record.pq || null);
  }
  const offer = (wrapped, over = {}) => ({ serverId: c.serverId, keyEpoch: c.epoch, needsRotation: false, keys: [{ epoch: c.epoch, wrapped, wrapperId: 'bob', check: c.check, createdAt: c.now, ...over }], keyLead: null, keyBackups: [], missing: [] });
  for (const id of c.remaining) {
    const { sec, posted } = client(byId[id], people, c.serverId, c.remaining);
    await sec.applyState(offer(c.wraps[id]));
    await sec.keysSaved(c.serverId);
    await settle();
    assert.deepEqual(sec.heldEpochs(c.serverId), [c.epoch], `${id} takes bob's key`);
    assert.equal((sec.currentKey(c.serverId) || {}).epoch, c.epoch, `${id} writes with it`);
    assert.ok(!posted.some((x) => x.path.endsWith('/keys/bad')), `${id} reports nothing bad`);
    if (id !== 'bob') assert.ok(posted.some((x) => x.path.endsWith('/keys/self') && x.body.wraps[c.epoch]), `${id} keeps a copy of their own`);
    n.accepted++;
    const msg = { serverId: c.serverId, channelId: c.channelId, authorId: 'bob', ciphertext: c.c2, createdAt: c.now };
    await sec.decryptChannelMessage(msg);
    assert.ok(msg.dec && !msg.dec.error && !msg.dec.pending, `${id} opens bob's message`);
    assert.equal(msg.dec.t, c.text);
    assert.equal(msg.dec.verified, true, `${id}: signed by bob`);
    n.opened++;
    const forged = { serverId: c.serverId, channelId: c.channelId, authorId: id === 'alice' ? 'carol' : 'alice', ciphertext: c.c2, createdAt: c.now };
    await sec.decryptChannelMessage(forged);
    assert.ok(forged.dec.error || forged.dec.verified === false, `${id}: not as written by anyone else`);
    n.refused++;
  }
  // The same copy as another member's, or with a key check that doesn't match: never taken.
  const to = c.remaining.find((id) => id !== 'bob');
  const other = c.remaining.find((id) => id !== 'bob' && id !== to);
  for (const over of [{ wrapperId: other }, { check: c.check.slice(0, -4) + (c.check.endsWith('AAA=') ? 'BBB=' : 'AAA=') }, { epoch: c.epoch + 1 }]) {
    const { sec } = client(byId[to], people, c.serverId, c.remaining);
    await sec.applyState(offer(c.wraps[to], over));
    await settle();
    assert.equal(sec.currentKey(c.serverId), null, `${to} refuses ${JSON.stringify(Object.keys(over))}`);
    n.refused++;
  }
  // The kicked member's app, still listing itself as a member, can open nothing of it: no copy is theirs.
  const k = byId[c.kicked];
  for (const id of c.remaining.filter((x) => x !== 'bob')) {
    const { sec } = client(k, people, c.serverId, [...c.remaining, k.id]);
    await sec.applyState({ ...offer(c.wraps[id]), keys: [{ epoch: c.epoch, wrapped: c.wraps[id], wrapperId: 'bob', check: c.check, createdAt: c.now }] });
    await settle();
    assert.equal(sec.currentKey(c.serverId), null, `${c.kicked} can't use ${id}'s copy`);
    n.refused++;
  }
  n.cases++;
}
console.log(`reverse-keys: ${n.cases} Rust rotations after a kick: taken ${n.accepted} times by the real secure.js, ${n.opened} messages opened and verified, ${n.refused} forgeries and misuses refused`);
