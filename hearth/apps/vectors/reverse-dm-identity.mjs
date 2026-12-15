// Reverse harness, JS side: the real e2ee.js opens and checks everything the Rust core made (cindrly-vec dm-identity)
// with its own fresh random keys, IVs and signatures. Usage: node reverse-dm-identity.mjs <from-rust.json>
import fs from 'node:fs';
import { webcrypto } from 'node:crypto';
import { E } from './shim.mjs';

const { cases } = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const subtle = webcrypto.subtle;
const raw = (b64key) => subtle.importKey('raw', E.unb64(b64key), 'AES-GCM', false, ['encrypt', 'decrypt']);
const count = {};
let failed = 0;
async function check(format, i, fn) {
  count[format] ??= { ok: 0, all: 0 };
  count[format].all++;
  try {
    if (!(await fn())) throw new Error('wrong result');
    count[format].ok++;
  } catch (e) {
    failed++;
    console.log(`FAIL  case ${i}: ${format}: ${e.message}`);
  }
}
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

for (const [i, c] of cases.entries()) {
  const people = {};
  for (const who of ['alice', 'bob']) {
    const p = c[who];
    await check('identity envelope (HQ01, PQ seed)', i, async () => {
      const id = await E.unwrapIdentity(await raw(p.wrapKey), p.encPrivateKey);
      people[who] = { ...p, priv: id.privateKey, pq: E.pqKeyPair(id.pqSeed) };
      return E.b64(id.pqSeed) === p.pqSeed && E.pqKeyPair(id.pqSeed).publicKey === p.pqPublicKey && E.canonicalKey(p.publicKey)
        && await E.ownsPublicKey(id.privateKey, p.publicKey);
    });
    await check('signing key (sealed with the self key)', i, async () => {
      const sk = await E.unwrapSigningKey(people[who].priv, p.publicKey, p.encSignPrivateKey);
      const t = `check|${i}`;
      return E.canonicalKey(p.signPublicKey) && await E.verify(p.signPublicKey, t, await E.sign(sk, t));
    });
  }
  const A = people.alice; const B = people.bob;
  if (!A || !B) continue;
  await check('legacy envelope (PKCS#8 only)', i, async () => {
    const id = await E.unwrapIdentity(await raw(A.wrapKey), c.legacy.encPrivateKey);
    return id.pqSeed === null && await E.ownsPublicKey(id.privateKey, A.publicKey);
  });
  await check('addPqToEnvelope', i, async () => {
    const id = await E.unwrapIdentity(await raw(A.wrapKey), c.legacy.upgraded);
    return E.b64(id.pqSeed) === c.legacy.pqSeed && await E.ownsPublicKey(id.privateKey, A.publicKey);
  });
  await check('rewrapPrivateKey', i, async () => {
    const id = await E.unwrapIdentity(await raw(c.rewrap.wrapKey), c.rewrap.encPrivateKey);
    return E.b64(id.pqSeed) === A.pqSeed && await E.ownsPublicKey(id.privateKey, A.publicKey);
  });
  await check('recovery key and envelope', i, async () => {
    const r = c.recovery;
    if (!/^([A-Z2-7]{4}-){7}[A-Z2-7]{4}$/.test(r.code) || !/^[A-Za-z0-9+/]{22}==$/.test(r.salt)) return false;
    // typed the way a person might: lower case, spaces for dashes
    const id = await E.unwrapIdentity(await E.recoveryWrapKey(r.code.toLowerCase().replace(/-/g, ' '), r.salt), r.encPrivateKeyRecovery);
    return E.b64(id.pqSeed) === A.pqSeed && await E.ownsPublicKey(id.privateKey, A.publicKey)
      && r.fromEnvelope === await E.envelopeHash(A.encPrivateKey);
  });
  await check('ECDSA signature (r||s)', i, async () => E.verify(A.signPublicKey, c.signature.text, c.signature.sig)
    && !(await E.verify(B.signPublicKey, c.signature.text, c.signature.sig)) && !(await E.verify(A.signPublicKey, c.signature.text + 'x', c.signature.sig)));
  await check('signed ML-KEM key (verifyPqKey)', i, async () => (await E.verifyPqKey([B.signPublicKey, A.signPublicKey], A.id, A.publicKey, A.pqPublicKey, c.signature.pqSig)) === A.signPublicKey
    && (await E.verifyPqKey([A.signPublicKey], B.id, A.publicKey, A.pqPublicKey, c.signature.pqSig)) === null);
  await check('reset and signing-key proofs', i, async () => {
    const pr = c.proofs;
    return pr.reset === await E.resetKeyProof(A.priv, pr.serverPublicKey, pr.nonce, A.id)
      && pr.signKey === await E.signKeyProof(A.priv, pr.serverPublicKey, pr.nonce, A.id, A.signPublicKey);
  });
  await check('safety number and fingerprint', i, async () => same(await E.safetyNumber(B, A), c.safety.groups)
    && same(await E.safetyNumber(A, B), c.safety.groups) && (await E.keyFingerprint(A)) === c.safety.fingerprint);
  await check('d2 DM, read by the peer and by the author', i, async () => {
    const want = JSON.parse(c.d2.payloadJson);
    const byBob = await E.decryptDm({ myPriv: B.priv, theirPub: A.publicKey, dmId: c.d2.dmId, authorId: A.id, text: c.d2.text });
    const byAlice = await E.decryptDm({ myPriv: A.priv, theirPub: B.publicKey, dmId: c.d2.dmId, authorId: A.id, text: c.d2.text });
    const len = E.unb64(c.d2.text.split(':')[3]).length - 16;
    const n = new TextEncoder().encode(c.d2.payloadJson).length;
    return same(byBob.payload, want) && same(byAlice.payload, want) && len === Math.ceil((n + 1) / (n < 4096 ? 256 : 1024)) * (n < 4096 ? 256 : 1024);
  });
  await check('d3 DM (ML-KEM-768 hybrid), read by the peer and by the author', i, async () => {
    const want = JSON.parse(c.d3.payloadJson);
    const byBob = await E.decryptDm3({ text: c.d3.text, dmId: c.d3.dmId, authorId: A.id, myId: B.id, myPriv: B.priv, myPub: B.publicKey, myPq: B.pq, authorPubs: [B.publicKey, A.publicKey] });
    const byAlice = await E.decryptDm3({ text: c.d3.text, dmId: c.d3.dmId, authorId: A.id, myId: A.id, myPriv: A.priv, myPub: A.publicKey, myPq: A.pq, authorPubs: [A.publicKey] });
    // and moved to another DM it opens for no one
    const moved = await E.decryptDm3({ text: c.d3.text, dmId: c.d3.dmId + 'x', authorId: A.id, myId: B.id, myPriv: B.priv, myPub: B.publicKey, myPq: B.pq, authorPubs: [A.publicKey] }).then(() => true, () => false);
    return same(byBob.payload, want) && byBob.index === 1 && same(byAlice.payload, want) && !moved;
  });
  await check('td1 DM photo tag', i, async () => {
    const t = { dmId: c.d2.dmId, messageId: 'm_1', fileIndex: c.td1.fileIndex, tagId: 't_1', authorId: A.id, text: c.td1.text };
    const r = await E.decryptDmTag({ myPriv: B.priv, theirPub: A.publicKey, ...t });
    const moved = await E.decryptDmTag({ myPriv: B.priv, theirPub: A.publicKey, ...t, fileIndex: t.fileIndex + 1 }).then(() => true, () => false);
    return same(r.payload, JSON.parse(c.td1.payloadJson)) && !moved;
  });
  await check('lkd1 DM background', i, async () => {
    const l = { dmId: c.d2.dmId, version: c.lkd1.version, authorId: A.id, text: c.lkd1.text };
    const r = await E.decryptDmLook({ myPriv: A.priv, theirPub: B.publicKey, ...l });
    const older = await E.decryptDmLook({ myPriv: B.priv, theirPub: A.publicKey, ...l, version: l.version + 1 }).then(() => true, () => false);
    return same(r.payload, JSON.parse(c.lkd1.payloadJson)) && !older;
  });
}
for (const [format, n] of Object.entries(count)) console.log(`${n.ok === n.all ? 'PASS' : 'FAIL'}  ${n.ok}/${n.all}  e2ee.js opens Rust's ${format}`);
console.log(`JS SUMMARY: ${Object.values(count).reduce((a, n) => a + n.ok, 0)} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
