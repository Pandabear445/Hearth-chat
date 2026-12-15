// Reverse harness, e2ee.js side: the real e2ee.js opens every group-key wrap (w1, w2), key check, c2 message and tc1 tag the
// Rust core made (group-reverse), checks Rust's ECDSA signatures and padding, and must refuse each wrap under another
// epoch or for another recipient, and each message in another channel or by another author.
// Usage: node group-verify.mjs <out/group.json> <from-rust.json>
import fs from 'node:fs';
import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';
import { E } from './shim.mjs';

const v = JSON.parse(fs.readFileSync(process.argv[2]));
const r = JSON.parse(fs.readFileSync(process.argv[3]));
const ECDH = { name: 'ECDH', namedCurve: 'P-256' };
const who = async (p) => ({ ...p, priv: await webcrypto.subtle.importKey('pkcs8', Buffer.from(p.pkcs8, 'base64'), ECDH, false, ['deriveBits']), pq: E.pqKeyPair(new Uint8Array(Buffer.from(p.pqSeed, 'base64'))) });
const bob = await who(v.people.bob);
const carol = await who(v.people.carol);
const alice = v.people.alice;
const unwrap = (w, me, over = {}) => E.unwrapGroupKey({ wrapped: w.wrapped, serverId: w.serverId, epoch: w.epoch, myId: me.id, myPriv: me.priv, myPub: me.publicKey, myPq: me.pq, wrapperId: 'alice', wrapperSignPub: alice.signPublicKey, ...over });
const refused = async (f) => { try { await f(); return false; } catch { return true; } };

let n = { w1: 0, w2: 0, c2: 0, refused: 0 };
for (const w of r.wraps) {
  const raw = await unwrap(w, bob);
  assert.equal(E.b64(raw), w.raw, 'opens to the same key');
  assert.equal(await E.keyCheck(raw, w.serverId, w.epoch), w.check, 'Rust keyCheck == e2ee.js keyCheck');
  n[E.wrapFormat(w.wrapped)]++;
  const wrong = [() => unwrap(w, bob, { epoch: w.epoch === 0 ? 1 : w.epoch - 1 }), () => unwrap(w, bob, { epoch: w.epoch + 1 }), () => unwrap(w, carol), () => unwrap(w, bob, { serverId: w.serverId + 'x' }), () => unwrap(w, bob, { wrapperId: 'carol' })];
  for (const p of wrong) { assert.ok(await refused(p), 'refused under another epoch, server, recipient or wrapper'); n.refused++; }
}
for (const c of r.c2) {
  const raw = new Uint8Array(Buffer.from(c.raw, 'base64'));
  const open = (over = {}) => E.decryptGroup({ raw, serverId: 's', channelId: c.channelId, authorId: 'alice', authorSignPub: alice.signPublicKey, text: c.text, ...over });
  const got = await open();
  assert.deepEqual(got.payload, c.payload);
  assert.equal(got.verified, true, 'Rust signature verified by WebCrypto');
  assert.equal(E.groupEpoch(c.text), c.epoch);
  const ct = Buffer.from(c.text.split(':')[4], 'base64');
  assert.equal(ct.length - 16, E.padded(c.payload).length, 'padded as e2ee.js pads');
  n.c2++;
  for (const p of [() => open({ channelId: c.channelId + 'x' }), () => open({ authorId: 'bob' })]) { assert.ok(await refused(p)); n.refused++; }
}
n.tc1 = 0;
for (const c of r.tc1) {
  const raw = new Uint8Array(Buffer.from(c.raw, 'base64'));
  const place = { channelId: c.channelId, messageId: c.messageId, fileIndex: c.fileIndex, tagId: c.tagId, authorId: 'alice' };
  const open = (over = {}) => E.decryptGroupTag({ raw, serverId: 's', ...place, authorSignPub: alice.signPublicKey, text: c.text, ...over });
  const got = await open();
  assert.deepEqual(got.payload, c.payload);
  assert.equal(got.verified, true, 'Rust tag signature verified by WebCrypto');
  assert.equal(E.tagEpoch(c.text), c.epoch);
  assert.equal(Buffer.from(c.text.split(':')[4], 'base64').length, 256 + 16, 'padded to exactly 256 bytes');
  n.tc1++;
  for (const p of [() => open({ messageId: c.messageId + 'x' }), () => open({ fileIndex: c.fileIndex + 1 }), () => open({ tagId: c.tagId + 'x' }), () => open({ authorId: 'bob' }), () => open({ channelId: c.channelId + 'x' })]) { assert.ok(await refused(p)); n.refused++; }
}
console.log(`JS: opened ${n.w1} w1, ${n.w2} w2, ${n.c2} c2 and ${n.tc1} tc1 made by Rust (signatures, key checks, padding all match); refused ${n.refused} moved copies`);
