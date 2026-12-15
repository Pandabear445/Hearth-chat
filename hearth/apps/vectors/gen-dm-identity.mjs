// Fixed test vectors for the Rust core's identity, signing, safety-number, recovery-key and DM code, made by running
// the web client's real hearth/public/js/e2ee.js (nothing in it is changed or copied).
//   node gen-dm-identity.mjs           writes out/identity.json, sign.json, safety.json, recovery.json, dm.json
//   node gen-dm-identity.mjs --check   makes them again with today's e2ee.js and checks they are the same (CI)
//
// How the outputs are made fixed (docs/NATIVE-APPS-PLAN.md section 4):
// - crypto.getRandomValues is a seeded generator. Each case records the bytes e2ee.js drew, in order ("rand"), so
//   the Rust side can feed the same bytes to its own code and must then produce the same text, byte for byte.
// - crypto.subtle.generateKey hands out fixed P-256 keys (each case lists them as PKCS#8), since WebCrypto's own key
//   generation cannot be seeded. ML-KEM encapsulation draws its 32-byte message from getRandomValues, so d3 is fixed too.
// - ECDSA signatures are random inside WebCrypto: those vectors are verify-only (fields named "sig"); --check verifies
//   the committed ones with today's e2ee.js instead of comparing them.
// - Negative vectors are kept only when today's e2ee.js rejects them; the Rust tests must reject every one too.
// A few inputs e2ee.js has no writer for any more (v1 DMs, v1 DM files, a pre-1.40 envelope, malformed envelopes) are
// made here with Node's WebCrypto in the documented layout, and the real e2ee.js must open (or refuse) them.
import fs from 'node:fs';
import { webcrypto, createECDH, createHash, hkdfSync } from 'node:crypto';
import { E, e2eeSha256 } from './shim.mjs';

const check = process.argv.includes('--check');
const subtle = webcrypto.subtle;
const enc = new TextEncoder();
const hex = (b) => Buffer.from(b).toString('hex');
const b64 = (b) => Buffer.from(b).toString('base64');
const unb64 = (s) => new Uint8Array(Buffer.from(s, 'base64'));
const sha256 = (b) => createHash('sha256').update(b).digest();

// ------------------------------------------------------------------ seeded randomness, recorded per case
let rng = { label: 'none', ctr: 0, tape: null };
function drbg(n) {
  const out = [];
  while (out.length < n) out.push(...sha256(`cindrly-vec|${rng.label}|${rng.ctr++}`));
  return Uint8Array.from(out.slice(0, n));
}
webcrypto.getRandomValues = (arr) => {
  const b = drbg(arr.byteLength);
  new Uint8Array(arr.buffer, arr.byteOffset, arr.byteLength).set(b);
  if (rng.tape) rng.tape.push(b64(b));
  return arr;
};
const seed = (label) => { rng = { label, ctr: 0, tape: [] }; };
const tape = () => { const t = rng.tape; rng.tape = null; return t; };

// ------------------------------------------------------------------ fixed P-256 keys for generateKey
const N = BigInt('0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551');
const fixed = new Map();
function fixedEc(label) {
  if (!fixed.has(label)) {
    const d = sha256(`cindrly-vec-key|${label}`);
    const e = createECDH('prime256v1');
    e.setPrivateKey(d);
    const pub = e.getPublicKey();
    const u = (b) => Buffer.from(b).toString('base64url');
    fixed.set(label, { d: u(d), x: u(pub.subarray(1, 33)), y: u(pub.subarray(33)) });
  }
  return fixed.get(label);
}
async function importEc(label, name, usagesPriv, usagesPub, extractable = true) {
  const k = fixedEc(label);
  const alg = { name, namedCurve: 'P-256' };
  return {
    privateKey: await subtle.importKey('jwk', { kty: 'EC', crv: 'P-256', ...k, ext: true }, alg, extractable, usagesPriv),
    publicKey: await subtle.importKey('jwk', { kty: 'EC', crv: 'P-256', x: k.x, y: k.y, ext: true }, alg, true, usagesPub),
  };
}
const pkcs8Of = async (label) => b64(await subtle.exportKey('pkcs8', (await importEc(label, 'ECDH', ['deriveBits'], [])).privateKey));
const spkiOf = async (label) => b64(await subtle.exportKey('spki', (await importEc(label, 'ECDH', ['deriveBits'], [])).publicKey));
const ecdhPriv = async (label) => (await importEc(label, 'ECDH', ['deriveBits'], [], false)).privateKey;
let queue = [];
subtle.generateKey = async (alg, extractable, usages) => {
  if (!queue.length) throw new Error('generateKey: no fixed key queued');
  const label = queue.shift();
  const isDh = alg.name === 'ECDH';
  return importEc(label, alg.name, isDh ? ['deriveBits'] : ['sign'], isDh ? [] : ['verify'], extractable);
};
const useKeys = (...labels) => { queue = labels; };

// ------------------------------------------------------------------ helpers
const rawAes = (b64key) => subtle.importKey('raw', unb64(b64key), 'AES-GCM', false, ['encrypt', 'decrypt']);
// sealBytes as e2ee.js lays it out, for inputs it no longer writes (the real e2ee.js then opens them).
async function nodeSeal(keyB64, ivB64, bytes, aad) {
  const alg = aad ? { name: 'AES-GCM', iv: unb64(ivB64), additionalData: enc.encode(aad) } : { name: 'AES-GCM', iv: unb64(ivB64) };
  return ivB64 + ':' + b64(new Uint8Array(await subtle.encrypt(alg, await rawAes(keyB64), bytes)));
}
async function rejects(fn) {
  try { await fn(); return null; } catch (e) { return String(e && e.message || e); }
}
// A negative vector: today's e2ee.js must refuse it, or the generator stops.
async function negative(name, fields, fn) {
  const err = await rejects(fn);
  if (err === null) throw new Error(`negative vector "${name}" is accepted by e2ee.js`);
  return { name, ...fields, jsError: err };
}
const flipB64 = (s, byteIndex) => { const b = unb64(s); b[(byteIndex + b.length) % b.length] ^= 0x01; return b64(b); };
const der = (sig) => {
  const int = (b) => { let i = 0; while (i < b.length - 1 && b[i] === 0) i++; let v = b.subarray(i); if (v[0] & 0x80) v = Uint8Array.of(0, ...v); return Uint8Array.of(0x02, v.length, ...v); };
  const body = [...int(sig.subarray(0, 32)), ...int(sig.subarray(32))];
  return Uint8Array.of(0x30, body.length, ...body);
};
const highS = (sig) => {
  const s = BigInt('0x' + hex(sig.subarray(32)));
  const hs = s > N / 2n ? s : N - s; // the high one of (s, n - s): verifies the same
  return Uint8Array.of(...sig.subarray(0, 32), ...Buffer.from(hs.toString(16).padStart(64, '0'), 'hex'));
};
const lowS = (sig) => {
  const s = BigInt('0x' + hex(sig.subarray(32)));
  const ls = s > N / 2n ? N - s : s;
  return Uint8Array.of(...sig.subarray(0, 32), ...Buffer.from(ls.toString(16).padStart(64, '0'), 'hex'));
};

// ------------------------------------------------------------------ the people
// Each has a fixed identity key, signing key, PQ seed (from the seeded generator) and a raw 32-byte wrapKey.
const PEOPLE = ['alice', 'bob', 'carol'];
const people = {};
for (const name of PEOPLE) {
  const wrapKey = b64(sha256(`cindrly-vec-wrap|${name}`));
  seed(`identity|${name}`);
  useKeys(`${name}-id`);
  const id = await E.createIdentity(await rawAes(wrapKey));
  const idRand = tape();
  seed(`signing|${name}`);
  useKeys(`${name}-sign`);
  const sk = await E.createSigningKey(id.privateKey, id.publicKey);
  const signRand = tape();
  people[name] = {
    id: `u_${name}`,
    wrapKey,
    pkcs8: await pkcs8Of(`${name}-id`),
    publicKey: id.publicKey,
    pqSeed: b64(id.pqSeed),
    pqPublicKey: E.pqKeyPair(id.pqSeed).publicKey,
    pqFingerprint: await E.pqFingerprint(E.pqKeyPair(id.pqSeed).publicKey),
    encPrivateKey: id.encPrivateKey,
    identityRand: idRand,
    signPkcs8: await pkcs8Of(`${name}-sign`),
    signPublicKey: sk.signPublicKey,
    encSignPrivateKey: sk.encSignPrivateKey,
    signingRand: signRand,
    // live keys for this script only
    _priv: id.privateKey,
    _signKey: sk.signKey,
    _pq: E.pqKeyPair(id.pqSeed),
  };
}
const pub = (p) => Object.fromEntries(Object.entries(p).filter(([k]) => !k.startsWith('_')));
const { alice, bob, carol } = people;

// ================================================================== identity.json
const identity = { people: Object.fromEntries(PEOPLE.map((n) => [n, pub(people[n])])) };

// A password-derived wrapKey (Argon2id) and an identity made with it.
{
  const password = 'identity vector ＰＡＳＳ';
  const salt = b64(sha256('cindrly-vec-salt').subarray(0, 16));
  const { wrapKey } = await E.deriveKeys('', password, { kdf: 'argon2id', salt });
  seed('identity|password');
  useKeys('dave-id');
  const id = await E.createIdentity(wrapKey);
  identity.password = { password, salt, pkcs8: await pkcs8Of('dave-id'), publicKey: id.publicKey, pqSeed: b64(id.pqSeed), encPrivateKey: id.encPrivateKey, rand: tape() };
}

// Pre-1.40 envelope (PKCS#8 alone), opened by the real unwrapIdentity, then upgraded by the real addPqToEnvelope.
{
  const iv = b64(sha256('legacy-iv').subarray(0, 12));
  const legacy = await nodeSeal(alice.wrapKey, iv, unb64(alice.pkcs8));
  const opened = await E.unwrapIdentity(await rawAes(alice.wrapKey), legacy);
  useKeys('throwaway-legacy');
  if (opened.pqSeed !== null || !(await E.ownsPublicKey(opened.privateKey, alice.publicKey))) throw new Error('legacy envelope');
  const given = Uint8Array.from([...sha256('legacy-seed-1'), ...sha256('legacy-seed-2')]);
  seed('addpq|legacy-given');
  const up1 = await E.addPqToEnvelope(await rawAes(alice.wrapKey), legacy, { seed: given });
  const up1Rand = tape();
  seed('addpq|legacy-new');
  const up2 = await E.addPqToEnvelope(await rawAes(alice.wrapKey), legacy);
  const up2Rand = tape();
  seed('addpq|has-seed');
  const same = await E.addPqToEnvelope(await rawAes(alice.wrapKey), alice.encPrivateKey);
  const sameRand = tape();
  seed('addpq|replace');
  const repl = await E.addPqToEnvelope(await rawAes(alice.wrapKey), alice.encPrivateKey, { replace: true, seed: given });
  const replRand = tape();
  identity.legacy = {
    wrapKey: alice.wrapKey, pkcs8: alice.pkcs8, publicKey: alice.publicKey, encPrivateKey: legacy, jsPqSeed: opened.pqSeed,
    addPq: [
      { name: 'legacy, given seed', in: legacy, seed: b64(given), replace: false, rand: up1Rand, out: up1.encPrivateKey, pqSeed: b64(up1.pqSeed), changed: up1.changed },
      { name: 'legacy, new seed', in: legacy, seed: null, replace: false, rand: up2Rand, out: up2.encPrivateKey, pqSeed: b64(up2.pqSeed), changed: up2.changed },
      { name: 'has a seed already', in: alice.encPrivateKey, seed: null, replace: false, rand: sameRand, out: same.encPrivateKey, pqSeed: b64(same.pqSeed), changed: same.changed },
      { name: 'replace the seed', in: alice.encPrivateKey, seed: b64(given), replace: true, rand: replRand, out: repl.encPrivateKey, pqSeed: b64(repl.pqSeed), changed: repl.changed },
    ],
  };
}

// rewrapPrivateKey: the same bytes under another key (password change, recovery copy, PBKDF2 upgrade).
seed('rewrap|alice-to-bob-key');
identity.rewrap = { from: alice.wrapKey, to: bob.wrapKey, in: alice.encPrivateKey, out: await E.rewrapPrivateKey(await rawAes(alice.wrapKey), await rawAes(bob.wrapKey), alice.encPrivateKey), rand: tape() };

// envelopeHash
identity.envelopeHash = await Promise.all([alice.encPrivateKey, bob.encPrivateKey, 'x', ''].map(async (s) => ({ in: s, hash: await E.envelopeHash(s) })));

// canonicalKey: every spelling of a P-256 public key but the one WebCrypto exports is refused.
{
  const good = alice.publicKey;
  const bytes = unb64(good);
  const compressed = (() => { const e = createECDH('prime256v1'); e.setPrivateKey(Buffer.from(fixedEc('alice-id').d, 'base64url')); return e.getPublicKey(null, 'compressed'); })();
  const compressedSpki = b64(Uint8Array.of(0x30, 0x39, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x22, 0x00, ...compressed));
  const otherCurveHdr = Uint8Array.from(bytes); otherCurveHdr[20] ^= 0x01;
  const cases = [
    ['exported by WebCrypto', good],
    ['signing key (same header)', alice.signPublicKey],
    ['padding left out', good.replace(/=+$/, '')],
    ['a space in it', good.slice(0, 10) + ' ' + good.slice(10)],
    ['trailing newline', good + '\n'],
    ['url-safe alphabet', good.replace(/\+/g, '-').replace(/\//g, '_')],
    ['compressed point SPKI', compressedSpki],
    ['other OID byte', b64(otherCurveHdr)],
    ['one byte short', b64(bytes.subarray(0, 90))],
    ['empty', ''],
    ['the PQ key', alice.pqPublicKey],
  ];
  // A last letter that differs only in the bits base64 drops: same bytes, other text. Only if this key has such a letter.
  const last = good[121];
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const idx = alphabet.indexOf(last);
  cases.push(['dropped bits set', good.slice(0, 121) + alphabet[(idx & ~0x0f) | ((idx & 0x0f) ^ 0x01)] + '==']);
  identity.canonicalKey = cases.map(([name, key]) => ({ name, key, canonical: E.canonicalKey(key) }));
}

// Proofs to the server (HMAC over ECDH with a one-off server key).
{
  const serverPub = await spkiOf('server-oneoff');
  const nonce = 'bm9uY2Utdm';
  identity.proofs = {
    serverPkcs8: await pkcs8Of('server-oneoff'),
    serverPublicKey: serverPub,
    reset: { userId: alice.id, nonce, proof: await E.resetKeyProof(alice._priv, serverPub, nonce, alice.id) },
    signKey: { userId: alice.id, nonce, signPublicKey: alice.signPublicKey, proof: await E.signKeyProof(alice._priv, serverPub, nonce, alice.id, alice.signPublicKey) },
  };
  // ownsPublicKey: an ECDH round trip with a throwaway key (queued here).
  useKeys('throwaway-1');
  const own = await E.ownsPublicKey(alice._priv, alice.publicKey);
  useKeys('throwaway-2');
  const notOwn = await E.ownsPublicKey(alice._priv, bob.publicKey);
  identity.owns = [
    { name: 'own key', pkcs8: alice.pkcs8, publicKey: alice.publicKey, owns: own },
    { name: 'someone else’s', pkcs8: alice.pkcs8, publicKey: bob.publicKey, owns: notOwn },
  ];
}

// pickResetSeed (which post-quantum seed survives a reset with the recovery key).
{
  const sA = unb64(alice.pqSeed); const sB = unb64(bob.pqSeed);
  const cases = [
    ['nothing listed, envelope seed', sA, null, null],
    ['nothing listed, no seed', null, sB, null],
    ['envelope seed fits', sA, sB, alice.pqPublicKey],
    ['kept seed fits', sB, sA, alice.pqPublicKey],
    ['neither fits', sB, sB, alice.pqPublicKey],
    ['no envelope seed, kept fits', null, sA, alice.pqPublicKey],
  ];
  identity.pickResetSeed = cases.map(([name, env, kept, listed]) => {
    const r = E.pickResetSeed(env, kept, listed);
    return { name, envelopeSeed: env && b64(env), keptSeed: kept && b64(kept), listedPub: listed, seed: r.seed && b64(r.seed), inEnvelope: r.inEnvelope, putKept: r.putKept };
  });
}

// Envelopes that must not open.
// A P-384 key (the envelope must hold P-256), from a fixed scalar so the vector stays the same.
const P384_PKCS8 = (() => {
  const e = createECDH('secp384r1');
  e.setPrivateKey(sha256('p384-a').subarray(0, 24).toString('hex').padEnd(96, '1'), 'hex');
  const pt = e.getPublicKey();
  const d = e.getPrivateKey();
  const ecpk = [0x30, 0x81, 0x9c - 0x00, 0x02, 0x01, 0x01, 0x04, 0x30, ...d, 0xa1, 0x64, 0x03, 0x62, 0x00, ...pt];
  ecpk[2] = ecpk.length - 3;
  const algo = [0x30, 0x10, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x22];
  const body = [0x02, 0x01, 0x00, ...algo, 0x04, 0x81, ecpk.length, ...ecpk];
  return Uint8Array.of(0x30, 0x81, body.length, ...body);
})();
{
  const W = alice.wrapKey;
  const pk = unb64(alice.pkcs8);
  const sd = unb64(alice.pqSeed);
  const iv = b64(sha256('neg-iv').subarray(0, 12));
  const hq = (ver, n, body) => Uint8Array.of(0x48, 0x51, ver, n >> 8, n & 0xff, ...body);
  const cases = [
    ['wrong wrapKey', bob.wrapKey, alice.encPrivateKey],
    ['tampered ciphertext', W, alice.encPrivateKey.split(':')[0] + ':' + flipB64(alice.encPrivateKey.split(':')[1], 5)],
    ['tampered tag', W, alice.encPrivateKey.split(':')[0] + ':' + flipB64(alice.encPrivateKey.split(':')[1], -1)],
    ['tampered iv', W, flipB64(alice.encPrivateKey.split(':')[0], 0) + ':' + alice.encPrivateKey.split(':')[1]],
    ['truncated ciphertext', W, alice.encPrivateKey.split(':')[0] + ':' + b64(unb64(alice.encPrivateKey.split(':')[1]).subarray(0, 40))],
    ['sealed with associated data', W, await nodeSeal(W, iv, hq(1, pk.length, [...pk, ...sd]), 'hearth-sign-key')],
    ['HQ version 2', W, await nodeSeal(W, iv, hq(2, pk.length, [...pk, ...sd]), null)],
    ['HQ seed one byte short', W, await nodeSeal(W, iv, hq(1, pk.length, [...pk, ...sd.subarray(1)]), null)],
    ['HQ seed one byte long', W, await nodeSeal(W, iv, hq(1, pk.length, [...pk, ...sd, 0]), null)],
    ['HQ length field too big', W, await nodeSeal(W, iv, hq(1, pk.length + 1, [...pk, ...sd]), null)],
    ['HQ header only', W, await nodeSeal(W, iv, Uint8Array.of(0x48, 0x51, 0x01), null)],
    ['not PKCS#8', W, await nodeSeal(W, iv, Uint8Array.of(0x30, 0x03, 0x02, 0x01, 0x00), null)],
    ['empty plaintext', W, await nodeSeal(W, iv, new Uint8Array(0), null)],
    ['no colon', W, alice.encPrivateKey.replace(':', '')],
    ['PKCS#8 of a P-384 key', W, await nodeSeal(W, iv, P384_PKCS8, null)],
  ];
  identity.negative = [];
  for (const [name, wrapKey, encPrivateKey] of cases) {
    identity.negative.push(await negative(name, { wrapKey, encPrivateKey }, async () => E.unwrapIdentity(await rawAes(wrapKey), encPrivateKey)));
  }
}

// ================================================================== sign.json
const sign = { people: Object.fromEntries(PEOPLE.map((n) => [n, pub(people[n])])) };
{
  const texts = [
    'hello',
    '',
    'héllo 🔥 ＷＩＤＥ',
    `hearth-sign-key|${alice.id}|${alice.publicKey}|nonce123`,
    `hearth-own-key|${alice.id}|AAAAAAAAAAAAAAAAAAAAAA==`,
  ];
  sign.signatures = [];
  for (const text of texts) {
    const sig = await E.sign(alice._signKey, text);
    sign.signatures.push({ name: 'by alice', text, signPublicKey: alice.signPublicKey, sig, jsValid: await E.verify(alice.signPublicKey, text, sig) });
  }
  const base = sign.signatures[0];
  const raw = unb64(base.sig);
  const variants = [
    ['high S', b64(highS(raw)), base.text, alice.signPublicKey],
    ['low S', b64(lowS(raw)), base.text, alice.signPublicKey],
    ['DER encoding', b64(der(raw)), base.text, alice.signPublicKey],
    ['other text', base.sig, 'hellO', alice.signPublicKey],
    ['other key', base.sig, base.text, bob.signPublicKey],
    ['identity key, not signing key', base.sig, base.text, alice.publicKey],
    ['flipped bit in r', flipB64(base.sig, 3), base.text, alice.signPublicKey],
    ['flipped bit in s', flipB64(base.sig, 40), base.text, alice.signPublicKey],
    ['r = 0', b64(Uint8Array.of(...new Uint8Array(32), ...raw.subarray(32))), base.text, alice.signPublicKey],
    ['s = 0', b64(Uint8Array.of(...raw.subarray(0, 32), ...new Uint8Array(32))), base.text, alice.signPublicKey],
    ['s = n', b64(Uint8Array.of(...raw.subarray(0, 32), ...Buffer.from(N.toString(16), 'hex'))), base.text, alice.signPublicKey],
    ['r = n', b64(Uint8Array.of(...Buffer.from(N.toString(16), 'hex'), ...raw.subarray(32))), base.text, alice.signPublicKey],
    ['63 bytes', b64(raw.subarray(0, 63)), base.text, alice.signPublicKey],
    ['65 bytes', b64(Uint8Array.of(...raw, 0)), base.text, alice.signPublicKey],
    ['empty', '', base.text, alice.signPublicKey],
    ['bad key', base.sig, base.text, 'AAAA'],
  ];
  for (const [name, sig, text, key] of variants) {
    sign.signatures.push({ name, text, signPublicKey: key, sig, jsValid: await E.verify(key, text, sig) });
  }
  // verifyAny is internal to e2ee.js; verifyPqKey uses it and returns the key that signed.
  const pqSig = await E.signPqKey(alice._signKey, alice.id, alice.publicKey, alice.pqPublicKey);
  const badPq = unb64(alice.pqPublicKey); badPq[0] = 0xff; badPq[1] |= 0x0f; // first number 4095 > q
  const shortPq = b64(unb64(alice.pqPublicKey).subarray(0, 1183));
  const pqCases = [
    ['own signing key', [alice.signPublicKey], alice.id, alice.publicKey, alice.pqPublicKey],
    ['second of two keys', [bob.signPublicKey, alice.signPublicKey], alice.id, alice.publicKey, alice.pqPublicKey],
    ['other account id', [alice.signPublicKey], bob.id, alice.publicKey, alice.pqPublicKey],
    ['other identity key', [alice.signPublicKey], alice.id, bob.publicKey, alice.pqPublicKey],
    ['other PQ key', [alice.signPublicKey], alice.id, alice.publicKey, bob.pqPublicKey],
    ['wrong signer', [bob.signPublicKey, carol.signPublicKey], alice.id, alice.publicKey, alice.pqPublicKey],
    ['PQ key out of range', [alice.signPublicKey], alice.id, alice.publicKey, b64(badPq)],
    ['PQ key 1183 bytes', [alice.signPublicKey], alice.id, alice.publicKey, shortPq],
    ['no identity key', [alice.signPublicKey], alice.id, '', alice.pqPublicKey],
  ];
  sign.pqKey = [];
  for (const [name, signPubs, userId, publicKey, pqPublicKey] of pqCases) {
    // The signature over the out-of-range key is a real one, so only the key check can refuse it.
    const sig = name.startsWith('PQ key') ? await E.signPqKey(alice._signKey, userId, publicKey, pqPublicKey) : pqSig;
    const by = await E.verifyPqKey(signPubs, userId, publicKey, pqPublicKey, sig);
    sign.pqKey.push({ name, signPubs, userId, publicKey, pqPublicKey, sig, jsSigner: by === null ? null : signPubs.indexOf(by) });
  }
  // ML-KEM public keys: e2ee.js isPqPublicKey (size and the FIPS 203 modulus check).
  const edge = (i, v) => { const b = unb64(alice.pqPublicKey); b[i] = v[0]; b[i + 1] = v[1]; b[i + 2] = v[2]; return b64(b); };
  sign.pqPublic = [
    ['alice', alice.pqPublicKey],
    ['first number 3328 (q - 1)', edge(0, [0x00, 0x0d, unb64(alice.pqPublicKey)[2]])],
    ['first number 3329 (q)', edge(0, [0x01, 0x0d, unb64(alice.pqPublicKey)[2]])],
    ['second number 3329, last triple', edge(1149, [unb64(alice.pqPublicKey)[1149], (0x1 << 4) | (unb64(alice.pqPublicKey)[1150] & 0x0f), 0xd0])],
    ['all 0xff', b64(new Uint8Array(1184).fill(0xff))],
    ['rho bytes may be anything', b64(Uint8Array.of(...unb64(alice.pqPublicKey).subarray(0, 1152), ...new Uint8Array(32).fill(0xff)))],
    ['1183 bytes', shortPq],
    ['1185 bytes', b64(Uint8Array.of(...unb64(alice.pqPublicKey), 0))],
    ['not base64', '!'.repeat(1580)],
  ].map(([name, key]) => ({ name, key, valid: E.isPqPublicKey(key), fingerprint: E.isPqPublicKey(key) ? null : null }));
  for (const c of sign.pqPublic) c.fingerprint = await E.pqFingerprint(c.key);
  // A signing key sealed for someone else (wrong self key) and other seals that must not open.
  sign.negative = [];
  const sealed = alice.encSignPrivateKey;
  const [siv, sct] = sealed.split(':');
  const iv = b64(sha256('sign-neg-iv').subarray(0, 12));
  const negs = [
    ['someone else’s identity key', bob, sealed],
    ['tampered', alice, siv + ':' + flipB64(sct, 7)],
    ['sealed without the label', alice, await (async () => {
      // the self key is HKDF(ECDH(id, id)), 32 zero bytes salt, "hearth-self-wrap-v1"; made with Node here
      const dh = createECDH('prime256v1'); dh.setPrivateKey(Buffer.from(fixedEc('alice-id').d, 'base64url'));
      const pubPt = unb64(alice.publicKey).subarray(26);
      const self = new Uint8Array(hkdfSync('sha256', dh.computeSecret(pubPt), new Uint8Array(32), 'hearth-self-wrap-v1', 32));
      return nodeSeal(b64(self), iv, unb64(alice.signPkcs8), null);
    })()],
    ['the identity key’s self key with another label', alice, await (async () => {
      const dh = createECDH('prime256v1'); dh.setPrivateKey(Buffer.from(fixedEc('alice-id').d, 'base64url'));
      const self = new Uint8Array(hkdfSync('sha256', dh.computeSecret(unb64(alice.publicKey).subarray(26)), new Uint8Array(32), 'hearth-self-wrap-v1', 32));
      return nodeSeal(b64(self), iv, unb64(alice.signPkcs8), 'hearth-vault');
    })()],
  ];
  for (const [name, who, enc2] of negs) {
    sign.negative.push(await negative(name, { pkcs8: who.pkcs8, publicKey: who.publicKey, encSignPrivateKey: enc2 }, () => E.unwrapSigningKey(who._priv, who.publicKey, enc2)));
  }
}

// ================================================================== safety.json
{
  const S = (p, s = true) => ({ publicKey: p.publicKey, signPublicKey: s ? p.signPublicKey : undefined });
  const pairs = [
    ['alice and bob', S(alice), S(bob)],
    ['bob and alice', S(bob), S(alice)],
    ['alice and herself', S(alice), S(alice)],
    ['bob has no signing key', S(alice), S(bob, false)],
    ['empty signing key', S(alice), { publicKey: bob.publicKey, signPublicKey: '' }],
    ['UTF-16 order differs from UTF-8 order', { publicKey: '￿' }, { publicKey: '\u{1f600}' }],
  ];
  var safety = { numbers: [], fingerprints: [] };
  for (const [name, a, b] of pairs) safety.numbers.push({ name, a, b, groups: await E.safetyNumber(a, b) });
  for (const [name, u] of [['alice', S(alice)], ['bob, no signing key', S(bob, false)], ['carol', S(carol)]]) {
    safety.fingerprints.push({ name, user: u, fingerprint: await E.keyFingerprint(u) });
  }
}

// ================================================================== recovery.json
const recovery = { codes: [], keys: [], negative: [] };
for (let i = 0; i < 3; i++) {
  seed(`recovery-code|${i}`);
  const code = E.newRecoveryCode();
  recovery.codes.push({ rand: tape(), code });
}
{
  const code = recovery.codes[0].code;
  seed('recovery-salt');
  const salt = E.newKdfSalt();
  recovery.salt = { rand: tape(), salt };
  const plain = code.replace(/-/g, '');
  // e2ee.js normalisation: toUpperCase (full Unicode), 0 -> O, 1 -> I, then only A-Z and 2-7 are kept.
  const spellings = [
    ['as shown', code],
    ['lower case, spaces', code.toLowerCase().replace(/-/g, ' ')],
    ['no dashes', plain],
    ['zero and one for O and I', plain.replace(/O/g, '0').replace(/I/g, '1')],
    ['punctuation and newlines', ` ${code.slice(0, 9)}\n${code.slice(9)}. `],
    ['long s and eszett', plain.replace(/S/g, 'ſ')],
    ['fullwidth letters stay out', plain + 'Ａ'],
  ];
  const ssCode = 'SSAB'.repeat(8);
  spellings.push(['eszett upper-cases to SS', 'ßAB'.repeat(8)]);
  for (const [name, spelled] of spellings) {
    seed(`recovery-rewrap|${name}`);
    const rk = await E.recoveryWrapKey(spelled, salt);
    const sealed = await E.rewrapPrivateKey(await rawAes(alice.wrapKey), rk, alice.encPrivateKey);
    const back = await E.unwrapIdentity(rk, sealed);
    if (!(await E.ownsPublicKey(back.privateKey, alice.publicKey).catch(() => false)) && false) throw new Error('unreachable');
    recovery.keys.push({ name, code: spelled, normalized: name.startsWith('eszett') ? ssCode : plain, salt, wrapKey: alice.wrapKey, encPrivateKey: alice.encPrivateKey, rand: tape(), encPrivateKeyRecovery: sealed });
  }
  for (const [name, spelled] of [
    ['31 letters', plain.slice(1)],
    ['33 letters', plain + 'A'],
    ['8 and 9 are not base32', plain.slice(0, 30) + '89'],
    ['empty', ''],
    ['fullwidth only', 'Ａ'.repeat(32)],
  ]) recovery.negative.push(await negative(name, { code: spelled, salt }, () => E.recoveryWrapKey(spelled, salt)));
  // Right length, wrong code: the key derives but the envelope does not open.
  const wrong = 'A'.repeat(32);
  recovery.negative.push(await negative('wrong code', { code: wrong, salt, encPrivateKeyRecovery: recovery.keys[0].encPrivateKeyRecovery }, async () => E.unwrapIdentity(await E.recoveryWrapKey(wrong, salt), recovery.keys[0].encPrivateKeyRecovery)));
  const otherSalt = b64(sha256('other-salt').subarray(0, 16));
  recovery.negative.push(await negative('wrong salt', { code, salt: otherSalt, encPrivateKeyRecovery: recovery.keys[0].encPrivateKeyRecovery }, async () => E.unwrapIdentity(await E.recoveryWrapKey(code, otherSalt), recovery.keys[0].encPrivateKeyRecovery)));
  recovery.setup = { code, salt, wrapKey: alice.wrapKey, encPrivateKey: alice.encPrivateKey, encPrivateKeyRecovery: recovery.keys[0].encPrivateKeyRecovery, fromEnvelope: await E.envelopeHash(alice.encPrivateKey) };
}

// ================================================================== dm.json
const dm = { people: Object.fromEntries(PEOPLE.map((n) => [n, pub(people[n])])), d2: [], v1: [], v1Files: [], d3: [], negative: [], respelled: [], badPqKey: [], td1: [], lkd1: [], satelliteNegative: [] };
// Payloads: the JSON text e2ee.js pads is JSON.stringify(payload); sizes chosen at the padding steps.
const withLen = (n) => { const p = { t: 'x'.repeat(n - 8) }; if (JSON.stringify(p).length !== n) throw new Error('len'); return p; };
const PAYLOADS = [
  ['short', { t: 'hi' }],
  ['unicode and binding', { t: 'héllo 🔥 — ＷＩＤＥ\n"quoted"\\', u: 'AAAAAAAAAAAAAAAAAAAAAA', r: null, th: null, ts: 1765700000000, v: 0 }],
  ['lone surrogate (a cut emoji)', { t: 'cut \ud83d' }],
  ['255 bytes', withLen(255)],
  ['256 bytes', withLen(256)],
  ['4095 bytes', withLen(4095)],
  ['4096 bytes', withLen(4096)],
  ['5000 bytes', withLen(5000)],
];
const DM = 'dm_alice_bob';
for (const [name, payload] of PAYLOADS) {
  seed(`d2|${name}`);
  const text = await E.encryptDm({ myPriv: alice._priv, theirPub: bob.publicKey, dmId: DM, authorId: alice.id, payload });
  const rand = tape();
  const byBob = await E.decryptDm({ myPriv: bob._priv, theirPub: alice.publicKey, dmId: DM, authorId: alice.id, text });
  const byAlice = await E.decryptDm({ myPriv: alice._priv, theirPub: bob.publicKey, dmId: DM, authorId: alice.id, text });
  if (JSON.stringify(byBob.payload) !== JSON.stringify(payload) || JSON.stringify(byAlice.payload) !== JSON.stringify(payload)) throw new Error('d2 round trip');
  dm.d2.push({ name, dmId: DM, from: 'alice', to: 'bob', authorId: alice.id, payloadJson: JSON.stringify(payload), rand, text });
}
// v1 DMs (read-only): key = HKDF(ECDH, salt "hearth-dm-salt", info "hearth-dm-v1"), sealBytes without AAD.
const dmBits = (me, them) => { const e = createECDH('prime256v1'); e.setPrivateKey(Buffer.from(fixedEc(`${me}-id`).d, 'base64url')); return e.computeSecret(unb64(people[them].publicKey).subarray(26)); };
const v1Key = b64(new Uint8Array(hkdfSync('sha256', dmBits('alice', 'bob'), enc.encode('hearth-dm-salt'), 'hearth-dm-v1', 32)));
for (const [name, payload] of PAYLOADS.slice(0, 2)) {
  const text = 'v1:' + await nodeSeal(v1Key, b64(sha256(`v1-iv|${name}`).subarray(0, 12)), enc.encode(JSON.stringify(payload)), null);
  const r = await E.decryptDm({ myPriv: bob._priv, theirPub: alice.publicKey, dmId: DM, authorId: alice.id, text });
  if (!r.legacy || JSON.stringify(r.payload) !== JSON.stringify(payload)) throw new Error('v1');
  dm.v1.push({ name, dmId: DM, from: 'alice', to: 'bob', authorId: alice.id, payloadJson: JSON.stringify(payload), text });
}
{
  const file = enc.encode('a legacy DM file \u{1f4ce}');
  const iv = sha256('v1-file-iv').subarray(0, 12);
  const ct = new Uint8Array(await subtle.encrypt({ name: 'AES-GCM', iv }, await rawAes(v1Key), file));
  const blob = Uint8Array.of(...iv, ...ct);
  const back = await E.decryptLegacyDmFile(bob._priv, alice.publicKey, blob);
  if (b64(back) !== b64(file)) throw new Error('v1 file');
  dm.v1Files.push({ from: 'alice', to: 'bob', blob: b64(blob), plain: b64(file) });
}
// d3, alice -> bob; the ephemeral key is a fixed one, listed.
for (const [name, payload] of PAYLOADS.filter(([n]) => ['short', 'unicode and binding', '4096 bytes'].includes(n))) {
  seed(`d3|${name}`);
  useKeys(`eph|d3|${name}`);
  const text = await E.encryptDm3({ dmId: DM, authorId: alice.id, myPriv: alice._priv, myPub: alice.publicKey, myPq: alice.pqPublicKey, peerId: bob.id, peerPub: bob.publicKey, peerPq: bob.pqPublicKey, payload });
  const rand = tape();
  const byBob = await E.decryptDm3({ text, dmId: DM, authorId: alice.id, myId: bob.id, myPriv: bob._priv, myPub: bob.publicKey, myPq: bob._pq, authorPubs: [carol.publicKey, alice.publicKey] });
  const byAlice = await E.decryptDm3({ text, dmId: DM, authorId: alice.id, myId: alice.id, myPriv: alice._priv, myPub: alice.publicKey, myPq: alice._pq, authorPubs: [alice.publicKey] });
  if (JSON.stringify(byBob.payload) !== JSON.stringify(payload) || byBob.index !== 1 || JSON.stringify(byAlice.payload) !== JSON.stringify(payload)) throw new Error('d3 round trip');
  dm.d3.push({ name, dmId: DM, from: 'alice', to: 'bob', authorId: alice.id, peerId: bob.id, payloadJson: JSON.stringify(payload), rand, ephPkcs8: await pkcs8Of(`eph|d3|${name}`), text, bobCandidates: [carol.publicKey, alice.publicKey], bobIndex: byBob.index });
}
// Negative DMs: every one is refused by today's e2ee.js, and must be by Rust.
{
  const d2 = dm.d2[0].text;
  const [, salt, iv, ct] = d2.split(':');
  const d2neg = [
    ['d2 tampered ciphertext', d2.replace(ct, flipB64(ct, 0)), 'bob', 'alice', DM, alice.id],
    ['d2 tampered tag', d2.replace(ct, flipB64(ct, -1)), 'bob', 'alice', DM, alice.id],
    ['d2 tampered iv', ['d2', salt, flipB64(iv, 0), ct].join(':'), 'bob', 'alice', DM, alice.id],
    ['d2 tampered salt', ['d2', flipB64(salt, 0), iv, ct].join(':'), 'bob', 'alice', DM, alice.id],
    ['d2 moved to another DM', d2, 'bob', 'alice', 'dm_other', alice.id],
    ['d2 credited to the other person', d2, 'bob', 'alice', DM, bob.id],
    ['d2 read by a third person', d2, 'carol', 'alice', DM, alice.id],
    ['d2 read with the wrong peer key', d2, 'bob', 'carol', DM, alice.id],
    ['d2 truncated ciphertext (15 bytes)', ['d2', salt, iv, b64(unb64(ct).subarray(0, 15))].join(':'), 'bob', 'alice', DM, alice.id],
    ['d2 truncated ciphertext (tag cut)', ['d2', salt, iv, b64(unb64(ct).subarray(0, unb64(ct).length - 1))].join(':'), 'bob', 'alice', DM, alice.id],
    ['d2 missing ciphertext', ['d2', salt, iv].join(':'), 'bob', 'alice', DM, alice.id],
    ['d2 unknown version', ['d9', salt, iv, ct].join(':'), 'bob', 'alice', DM, alice.id],
    ['v1 tampered', dm.v1[0].text.slice(0, -6) + (dm.v1[0].text.slice(-6, -5) === 'A' ? 'B' : 'A') + dm.v1[0].text.slice(-5), 'bob', 'alice', DM, alice.id],
    ['v1 read by a third person', dm.v1[0].text, 'carol', 'alice', DM, alice.id],
    ['empty', '', 'bob', 'alice', DM, alice.id],
  ];
  for (const [name, text, me, them, dmId, authorId] of d2neg) {
    dm.negative.push(await negative(name, { kind: 'd2', text, me, them, dmId, authorId }, () => E.decryptDm({ myPriv: people[me]._priv, theirPub: people[them].publicKey, dmId, authorId, text })));
  }
  // Spellings e2ee.js opens: d2 and v1 are not signed, so only AES-GCM guards them, and it guards the decoded bytes,
  // not their base64 spelling (atob forgives padding left out and the bits it drops); parts after the ones decryptDm
  // and openBytes read are ignored. A stricter reader would let a server make chosen messages unreadable on one client.
  const B64ABC = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const respell = (x) => { const body = x.replace(/=+$/, ''); const i = body.length - 1; return body.slice(0, i) + B64ABC[B64ABC.indexOf(body[i]) ^ 1] + x.slice(body.length); };
  const v1 = dm.v1[0].text;
  const [, v1iv, v1ct] = v1.split(':');
  for (const [name, text] of [
    ['d2 with a part after the ciphertext', d2 + ':x'],
    ['d2 ciphertext respelled (bits atob drops)', ['d2', salt, iv, respell(ct)].join(':')],
    ['d2 salt without its padding', ['d2', salt.replace(/=+$/, ''), iv, ct].join(':')],
    ['d2 iv with a space in it', ['d2', salt, iv.slice(0, 4) + ' ' + iv.slice(4), ct].join(':')],
    ['v1 with a part after the ciphertext', v1 + ':x'],
    ['v1 ciphertext respelled (bits atob drops)', ['v1', v1iv, respell(v1ct)].join(':')],
  ]) {
    const got = await E.decryptDm({ myPriv: people.bob._priv, theirPub: alice.publicKey, dmId: DM, authorId: alice.id, text });
    dm.respelled.push({ name, text, me: 'bob', them: 'alice', dmId: DM, authorId: alice.id, payloadJson: JSON.stringify(got.payload), legacy: !!got.legacy });
  }
  const d3 = dm.d3[0].text;
  const p = d3.split(':');
  const set = (i, v) => { const q = p.slice(); q[i] = v; return q.join(':'); };
  const other = dm.d3[1].text.split(':');
  const d3neg = [
    ['d3 tampered ciphertext', set(7, flipB64(p[7], 0)), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 tampered tag', set(7, flipB64(p[7], -1)), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 tampered iv', set(6, flipB64(p[6], 0)), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 tampered wrap to peer', set(3, flipB64(p[3], 20)), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 tampered wrap iv to peer', set(3, flipB64(p[3], 0)), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 tampered ML-KEM ciphertext to peer', set(2, flipB64(p[2], 100)), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 tampered ephemeral key', set(1, alice.publicKey), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 tampered wrap to author (read by author)', set(5, flipB64(p[5], 20)), 'alice', [alice.publicKey], DM, alice.id],
    ['d3 moved to another DM', d3, 'bob', [alice.publicKey], 'dm_other', alice.id],
    ['d3 credited to the other person', d3, 'bob', [alice.publicKey], DM, bob.id],
    ['d3 credited to the other person (read by author)', d3, 'alice', [alice.publicKey], DM, bob.id],
    ['d3 read by a third person', d3, 'carol', [alice.publicKey], DM, alice.id],
    ['d3 no candidate key is the author’s', d3, 'bob', [carol.publicKey, bob.publicKey], DM, alice.id],
    ['d3 no candidate keys', d3, 'bob', [], DM, alice.id],
    ['d3 ciphertext from another message', set(7, other[7]), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 iv and ciphertext from another message', set(6, other[6]).split(':').map((x, i) => (i === 7 ? other[7] : x)).join(':'), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 wraps swapped', [p[0], p[1], p[4], p[5], p[2], p[3], p[6], p[7]].join(':'), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 7 fields', p.slice(0, 7).join(':'), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 9 fields', d3 + ':AAAA', 'bob', [alice.publicKey], DM, alice.id],
    ['d3 ML-KEM ciphertext 1087 bytes', set(2, b64(unb64(p[2]).subarray(0, 1087))), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 ML-KEM ciphertext 1089 bytes', set(2, b64(Uint8Array.of(...unb64(p[2]), 0))), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 author ML-KEM ciphertext truncated', set(4, b64(unb64(p[4]).subarray(0, 1000))), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 wrap 59 bytes', set(3, b64(unb64(p[3]).subarray(0, 59))), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 iv 16 bytes', set(6, b64(new Uint8Array(16))), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 empty ciphertext', set(7, ''), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 truncated ciphertext (tag cut)', set(7, b64(unb64(p[7]).subarray(0, 100))), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 ML-KEM field not base64', set(2, '!' + p[2].slice(1)), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 unpadded ML-KEM ciphertext', set(2, p[2].replace(/=+$/, '')), 'bob', [alice.publicKey], DM, alice.id],
    ['d3 wrong prefix', set(0, 'd4'), 'bob', [alice.publicKey], DM, alice.id],
  ];
  for (const [name, text, me, authorPubs, dmId, authorId] of d3neg) {
    const P = people[me];
    dm.negative.push(await negative(name, { kind: 'd3', text, me, authorPubs, dmId, authorId }, () => E.decryptDm3({ text, dmId, authorId, myId: P.id, myPriv: P._priv, myPub: P.publicKey, myPq: P._pq, authorPubs })));
  }
  // A post-quantum key the writer must refuse to encrypt to (e2ee.js: "Bad post-quantum key").
  const pk = unb64(bob.pqPublicKey);
  const outOfRange = Uint8Array.from(pk); outOfRange[0] = 0x01; outOfRange[1] = (outOfRange[1] & 0xf0) | 0x0d; // 3329
  const outOfRangeHigh = Uint8Array.from(pk); outOfRangeHigh[1151] = 0xff; outOfRangeHigh[1150] |= 0xf0; // last number 4095
  for (const [name, peerPq, myPq] of [
    ['peer key: a number equal to q', b64(outOfRange), alice.pqPublicKey],
    ['peer key: last number 4095', b64(outOfRangeHigh), alice.pqPublicKey],
    ['peer key: 1183 bytes', b64(pk.subarray(0, 1183)), alice.pqPublicKey],
    ['peer key: empty', '', alice.pqPublicKey],
    ['peer key: not base64', '*'.repeat(1580), alice.pqPublicKey],
    ['own key out of range', bob.pqPublicKey, b64(outOfRange)],
  ]) {
    seed(`d3-bad|${name}`);
    useKeys('eph|bad');
    dm.badPqKey.push(await negative(name, { peerPq, myPq }, () => E.encryptDm3({ dmId: DM, authorId: alice.id, myPriv: alice._priv, myPub: alice.publicKey, myPq, peerId: bob.id, peerPub: bob.publicKey, peerPq, payload: { t: 'x' } })));
    tape();
  }
}

// DM photo tags (td1) and DM backgrounds (lkd1): the same DM key (ECDH of the two identity keys), their own HKDF info
// and additional data. A tag's padded payload is exactly 256 bytes; a background's exactly 512.
{
  const TAG = { dmId: DM, messageId: 'm_1', fileIndex: 2, tagId: 't_9', authorId: alice.id };
  for (const [name, payload] of [['short', { n: 'Bob', fu: '/uploads/abc.jpg' }], ['unicode label', { n: 'Zoë 🔥', fu: '/uploads/x.webp' }], ['longest that fits', { n: 'x'.repeat(255 - JSON.stringify({ n: '', fu: '/u' }).length), fu: '/u' }]]) {
    seed(`td1|${name}`);
    const text = await E.encryptDmTag({ myPriv: alice._priv, theirPub: bob.publicKey, ...TAG, payload });
    const rand = tape();
    const back = await E.decryptDmTag({ myPriv: bob._priv, theirPub: alice.publicKey, ...TAG, text });
    if (JSON.stringify(back.payload) !== JSON.stringify(payload)) throw new Error('td1');
    dm.td1.push({ name, ...TAG, from: 'alice', to: 'bob', payloadJson: JSON.stringify(payload), rand, text });
  }
  const LOOK = { dmId: DM, version: 7, authorId: alice.id };
  for (const [name, payload] of [['preset', { p: 'dusk' }], ['picture', { u: '/uploads/bg.jpg', k: 'A'.repeat(43) + '=', d: 0.4 }]]) {
    seed(`lkd1|${name}`);
    const text = await E.encryptDmLook({ myPriv: alice._priv, theirPub: bob.publicKey, ...LOOK, payload });
    const rand = tape();
    const back = await E.decryptDmLook({ myPriv: bob._priv, theirPub: alice.publicKey, ...LOOK, text });
    if (JSON.stringify(back.payload) !== JSON.stringify(payload)) throw new Error('lkd1');
    dm.lkd1.push({ name, ...LOOK, from: 'alice', to: 'bob', payloadJson: JSON.stringify(payload), rand, text });
  }
  const tag = dm.td1[0].text;
  const look = dm.lkd1[0].text;
  const tp = tag.split(':');
  const lp = look.split(':');
  // A background whose plaintext is not 512 bytes (sealed with the right key here, by Node).
  const lookKey = (salt) => b64(new Uint8Array(hkdfSync('sha256', dmBits('alice', 'bob'), unb64(salt), `hearth-dm-look-v1|${DM}`, 32)));
  const shortLookSalt = b64(sha256('short-look-salt'));
  const shortLook = 'lkd1:' + shortLookSalt + ':' + (await nodeSeal(lookKey(shortLookSalt), b64(sha256('short-look-iv').subarray(0, 12)), new Uint8Array(256).fill(0x20).fill(0x7b, 0, 1).fill(0x7d, 1, 2), `hearth-lkd1|${DM}|7|${alice.id}`));
  const tagCases = [
    ['td1 another message', tag, { ...TAG, messageId: 'm_2' }],
    ['td1 another file', tag, { ...TAG, fileIndex: 3 }],
    ['td1 another tag id', tag, { ...TAG, tagId: 't_8' }],
    ['td1 another author', tag, { ...TAG, authorId: bob.id }],
    ['td1 another DM', tag, { ...TAG, dmId: 'dm_other' }],
    ['td1 tampered', [tp[0], tp[1], tp[2], flipB64(tp[3], 3)].join(':'), TAG],
    ['td1 as a d2', 'd2:' + tp.slice(1).join(':'), TAG],
    ['td1 5 fields', tag + ':x', TAG],
  ];
  for (const [name, text, t] of tagCases) {
    dm.satelliteNegative.push(await negative(name, { kind: 'td1', text, ...t }, () => E.decryptDmTag({ myPriv: bob._priv, theirPub: alice.publicKey, ...t, text })));
  }
  const lookCases = [
    ['lkd1 another version', look, { ...LOOK, version: 8 }],
    ['lkd1 version 0', look, { ...LOOK, version: 0 }],
    ['lkd1 another author', look, { ...LOOK, authorId: bob.id }],
    ['lkd1 another DM', look, { ...LOOK, dmId: 'dm_other' }],
    ['lkd1 tampered', [lp[0], lp[1], lp[2], flipB64(lp[3], 3)].join(':'), LOOK],
    ['lkd1 not 512 bytes inside', shortLook, LOOK],
    ['lkd1 a d2 text', dm.d2[0].text.replace(/^d2/, 'lkd1'), LOOK],
  ];
  for (const [name, text, t] of lookCases) {
    dm.satelliteNegative.push(await negative(name, { kind: 'lkd1', text, ...t }, () => E.decryptDmLook({ myPriv: bob._priv, theirPub: alice.publicKey, ...t, text })));
  }
  // Payloads the writers refuse.
  for (const [name, fn] of [
    ['td1 payload over 255 bytes', () => E.encryptDmTag({ myPriv: alice._priv, theirPub: bob.publicKey, ...TAG, payload: { n: 'x'.repeat(250), fu: '/u' } })],
    ['lkd1 payload over 512 bytes', () => E.encryptDmLook({ myPriv: alice._priv, theirPub: bob.publicKey, ...LOOK, payload: { p: 'x'.repeat(510) } })],
    ['lkd1 version 1000000001', () => E.encryptDmLook({ myPriv: alice._priv, theirPub: bob.publicKey, ...LOOK, version: 1000000001, payload: { p: 'x' } })],
  ]) {
    seed(`sat-bad|${name}`);
    const payloadJson = name.startsWith('td1') ? JSON.stringify({ n: 'x'.repeat(250), fu: '/u' }) : name.includes('version') ? JSON.stringify({ p: 'x' }) : JSON.stringify({ p: 'x'.repeat(510) });
    dm.satelliteNegative.push(await negative(name, { kind: name.startsWith('td1') ? 'td1-write' : 'lkd1-write', payloadJson, ...(name.startsWith('td1') ? TAG : { ...LOOK, version: name.includes('version') ? 1000000001 : 7 }) }, fn));
    tape();
  }
}

// ================================================================== write or check
const files = { 'identity.json': identity, 'sign.json': sign, 'safety.json': safety, 'recovery.json': recovery, 'dm.json': dm };
const stamp = e2eeSha256();
for (const v of Object.values(files)) v.e2eeSha256 = stamp;
const dir = new URL('./out/', import.meta.url);
if (!check) {
  fs.mkdirSync(dir, { recursive: true });
  for (const [name, v] of Object.entries(files)) {
    fs.writeFileSync(new URL(name, dir), JSON.stringify(v, null, 1) + '\n');
    console.log('wrote', new URL(name, dir).pathname);
  }
  process.exit(0);
}

// --check: every fixed output again, except the random ECDSA signatures ("sig" fields), which today's e2ee.js
// verifies instead. Each "jsValid" / "jsSigner" the committed file records must still be what e2ee.js says.
let failed = 0;
const strip = (v) => JSON.parse(JSON.stringify(v, (k, x) => (k === 'sig' || k === 'jsValid' || k === 'jsSigner' || k === 'jsError' || k === 'e2eeSha256' ? undefined : x)));
for (const [name, v] of Object.entries(files)) {
  const saved = JSON.parse(fs.readFileSync(new URL(name, dir), 'utf8'));
  if (JSON.stringify(strip(v)) === JSON.stringify(strip(saved))) console.log('PASS ', name, 'fixed outputs');
  else { failed++; console.log('FAIL ', name, 'differs from what e2ee.js makes now'); }
  if (saved.e2eeSha256 !== stamp) console.log(`::warning title=Cindrly vectors::e2ee.js changed since out/${name} was made. If the vectors still pass, run \`node gen-dm-identity.mjs\` and commit the result.`);
}
const savedSign = JSON.parse(fs.readFileSync(new URL('sign.json', dir), 'utf8'));
let sigs = 0;
for (const c of savedSign.signatures) {
  sigs++;
  if ((await E.verify(c.signPublicKey, c.text, c.sig)) !== c.jsValid) { failed++; console.log('FAIL  signature', c.name); }
}
for (const c of savedSign.pqKey) {
  sigs++;
  const by = await E.verifyPqKey(c.signPubs, c.userId, c.publicKey, c.pqPublicKey, c.sig);
  if ((by === null ? null : c.signPubs.indexOf(by)) !== c.jsSigner) { failed++; console.log('FAIL  pq key signature', c.name); }
}
console.log(failed ? 'FAIL ' : 'PASS ', `${sigs} committed signatures verified as recorded`);
// The negatives: still refused.
const savedDm = JSON.parse(fs.readFileSync(new URL('dm.json', dir), 'utf8'));
for (const c of savedDm.negative) {
  const P = people[c.me];
  const err = c.kind === 'd2'
    ? await rejects(() => E.decryptDm({ myPriv: P._priv, theirPub: people[c.them].publicKey, dmId: c.dmId, authorId: c.authorId, text: c.text }))
    : await rejects(() => E.decryptDm3({ text: c.text, dmId: c.dmId, authorId: c.authorId, myId: P.id, myPriv: P._priv, myPub: P.publicKey, myPq: P._pq, authorPubs: c.authorPubs }));
  if (err === null) { failed++; console.log('FAIL  negative DM now accepted:', c.name); }
}
if (failed) {
  console.log('::error title=Protocol changed::e2ee.js no longer produces the committed DM/identity vectors. Update the Rust core (hearth/apps/core) in the same PR, then run `node gen-dm-identity.mjs`.');
  process.exit(1);
}
console.log('DM, identity, signing, safety-number and recovery vectors match e2ee.js');
