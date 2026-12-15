// Fixed test vectors for group keys (keyCheck, w1, w2), channel messages (c2) and the key checks they rest on
// (canonicalKey, ML-KEM public keys, padding), made by RUNNING the web client's real e2ee.js.
//   node gen-group.mjs           writes out/group.json (commit it)
//   node gen-group.mjs --check   CI: (1) everything e2ee.js makes is made again and must be the same bytes, and
//                                (2) e2ee.js opens or refuses every committed case exactly as recorded.
//
// How the outputs are fixed: every random number e2ee.js asks for (crypto.getRandomValues: IVs, salts, ML-KEM's m) is
// scripted here, case by case, and the ephemeral P-256 key (subtle.generateKey) is a scripted key too. An unexpected
// request for randomness fails the run, so every byte that goes into a vector is known. The people's identity,
// signing and ML-KEM keys are fixed (made from labels), imported into WebCrypto and exported again as WebCrypto
// writes them. The only thing that is not fixed is ECDSA: WebCrypto's signatures are randomised, so the Rust tests
// compare everything up to the signature and verify e2ee.js's signature (and e2ee.js verifies Rust's: group-verify.mjs).
import fs from 'node:fs';
import { webcrypto, createHash, createECDH } from 'node:crypto';
import { E, e2eeSha256 } from './shim.mjs';

const OUT = new URL('./out/group.json', import.meta.url);
const check = process.argv.includes('--check');
const subtle = webcrypto.subtle;

// ---------------------------------------------------------------- scripted randomness
const sha256 = (b) => new Uint8Array(createHash('sha256').update(b).digest());
// n bytes made from a label: SHA-256(label | counter) ...
export function det(label, n) {
  const out = new Uint8Array(n);
  for (let i = 0, c = 0; i < n; c++) {
    const block = sha256(Buffer.from(`${label}|${c}`));
    out.set(block.subarray(0, Math.min(32, n - i)), i);
    i += 32;
  }
  return out;
}
const realRandom = webcrypto.getRandomValues.bind(webcrypto);
let script = null; // null: real randomness (only outside a case); else the queue of byte strings to hand out
Object.defineProperty(webcrypto, 'getRandomValues', {
  configurable: true, writable: true,
  value: (arr) => {
    if (!script) return realRandom(arr);
    const next = script.shift();
    if (!next || next.length !== arr.length) throw new Error(`unscripted randomness: ${arr.length} bytes asked, ${next ? next.length : 'none'} scripted`);
    arr.set(next);
    return arr;
  },
});
const realGenerate = subtle.generateKey.bind(subtle);
let ephs = null; // queue of { privateKey, publicKey } CryptoKeyPairs for ECDH generateKey
Object.defineProperty(subtle, 'generateKey', {
  configurable: true, writable: true,
  value: async (alg, ...rest) => {
    if (!ephs) return realGenerate(alg, ...rest);
    if (alg.name !== 'ECDH' || !ephs.length) throw new Error('unscripted generateKey');
    return ephs.shift();
  },
});
async function scripted(bytes, ephPairs, fn) {
  script = [...bytes];
  ephs = [...ephPairs];
  try {
    const r = await fn();
    if (script.length || ephs.length) throw new Error('scripted randomness left over');
    return r;
  } finally { script = null; ephs = null; }
}

// ---------------------------------------------------------------- fixed P-256 keys
const b64u = (b) => Buffer.from(b).toString('base64url');
const N = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551n;
function jwkFor(label) {
  const d = det(`p256|${label}`, 32);
  const v = BigInt('0x' + Buffer.from(d).toString('hex'));
  if (v === 0n || v >= N) throw new Error('scalar out of range: pick another label');
  const ecdh = createECDH('prime256v1');
  ecdh.setPrivateKey(Buffer.from(d));
  const pub = ecdh.getPublicKey(); // 0x04 | x | y
  return { kty: 'EC', crv: 'P-256', d: b64u(d), x: b64u(pub.subarray(1, 33)), y: b64u(pub.subarray(33)), ext: true };
}
const ECDH = { name: 'ECDH', namedCurve: 'P-256' };
const ECDSA = { name: 'ECDSA', namedCurve: 'P-256' };
async function ecdhPair(label) {
  const jwk = jwkFor(label);
  const privateKey = await subtle.importKey('jwk', jwk, ECDH, true, ['deriveBits']);
  const { d, ...pub } = jwk;
  const publicKey = await subtle.importKey('jwk', pub, ECDH, true, []);
  return { privateKey, publicKey };
}
const spkiB64 = async (k) => E.b64(new Uint8Array(await subtle.exportKey('spki', k)));
const pkcs8B64 = async (k) => E.b64(new Uint8Array(await subtle.exportKey('pkcs8', k)));

async function person(id) {
  const id_ = await ecdhPair(`${id}|identity`);
  const sjwk = jwkFor(`${id}|signing`);
  const signKey = await subtle.importKey('jwk', sjwk, ECDSA, true, ['sign']);
  const { d, ...spub } = sjwk;
  const signPub = await subtle.importKey('jwk', { ...spub, key_ops: ['verify'] }, ECDSA, true, ['verify']);
  const pqSeed = det(`${id}|ml-kem seed`, 64);
  const pq = E.pqKeyPair(pqSeed);
  return {
    out: {
      id, pkcs8: await pkcs8B64(id_.privateKey), publicKey: await spkiB64(id_.publicKey),
      signPkcs8: await pkcs8B64(signKey), signPublicKey: await spkiB64(signPub),
      pqSeed: E.b64(pqSeed), pqPublicKey: pq.publicKey,
    },
    priv: id_.privateKey, signKey, pq,
  };
}

// ---------------------------------------------------------------- signature games (for negative and high-S cases)
function sigBytes(b64) { return Buffer.from(b64, 'base64'); }
function highS(sigB64) {
  const b = sigBytes(sigB64);
  const s = BigInt('0x' + b.subarray(32).toString('hex'));
  const s2 = N - s;
  return Buffer.concat([b.subarray(0, 32), Buffer.from(s2.toString(16).padStart(64, '0'), 'hex')]).toString('base64');
}
function der(sigB64) {
  const b = sigBytes(sigB64);
  const int = (x) => { let i = 0; while (i < 31 && x[i] === 0) i++; let v = x.subarray(i); if (v[0] & 0x80) v = Buffer.concat([Buffer.of(0), v]); return Buffer.concat([Buffer.of(2, v.length), v]); };
  const body = Buffer.concat([int(b.subarray(0, 32)), int(b.subarray(32))]);
  return Buffer.concat([Buffer.of(0x30, body.length), body]).toString('base64');
}
// The same bytes in another spelling atob reads: the last character changed only in the bits atob drops.
const B64ABC = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const respell = (b64) => { const body = b64.replace(/=+$/, ''); const i = body.length - 1; return body.slice(0, i) + B64ABC[B64ABC.indexOf(body[i]) ^ 1] + b64.slice(body.length); };
const flip = (b64, at = 5) => { const b = Buffer.from(b64, 'base64'); b[at % b.length] ^= 1; return b.toString('base64'); };

// ---------------------------------------------------------------- the cases
async function build() {
  const P = {};
  for (const id of ['alice', 'bob', 'carol']) P[id] = await person(id);
  const out = { e2eeSha256: e2eeSha256(), people: Object.fromEntries(Object.entries(P).map(([k, v]) => [k, v.out])) };

  // keyCheck
  out.keyCheck = [];
  for (const [i, [serverId, epoch]] of [['s_1', 1], ['s_1', 2], ['srv-ünï|cødé', 0], ['g', 42], ['s_x', Number.MAX_SAFE_INTEGER]].entries()) {
    const raw = det(`keycheck|${i}`, 32);
    out.keyCheck.push({ serverId, epoch, raw: E.b64(raw), check: await E.keyCheck(raw, serverId, epoch) });
  }

  // canonicalKey: what counts as a key's one spelling
  const a = P.alice.out.publicKey;
  const aBytes = Buffer.from(a, 'base64');
  const compressed = Buffer.concat([Buffer.from('3039301306072a8648ce3d020106082a8648ce3d030107032200', 'hex'), Buffer.of(2 + (aBytes[90] & 1)), aBytes.subarray(27, 59)]).toString('base64');
  const lastBits = a.slice(0, 121) + String.fromCharCode(a.charCodeAt(121) ^ 1) + '=='; // only bits the decoder drops
  const wrongCurve = Buffer.from(aBytes); wrongCurve[25] = 0x01; // a byte of the header
  const cases = [
    ['alice identity key', a], ['alice signing key', P.alice.out.signPublicKey], ['no padding', a.slice(0, 122)],
    ['one = only', a.slice(0, 123)], ['compressed point', compressed], ['trailing bits differ', lastBits],
    ['a space inside', a.slice(0, 60) + ' ' + a.slice(61)], ['base64url', a.replace(/\+/g, '-').replace(/\//g, '_')],
    ['other header byte', wrongCurve.toString('base64')], ['empty', ''], ['ML-KEM key', P.alice.out.pqPublicKey],
  ];
  out.canonicalKey = cases.map(([name, key]) => ({ name, key, ok: E.canonicalKey(key) }));

  // ML-KEM public keys: the modulus check and the fingerprint
  const pk = Buffer.from(P.alice.out.pqPublicKey, 'base64');
  const withCoeff = (i, v) => { // set the i-th 12-bit number (i even: low half of a 3-byte group)
    const b = Buffer.from(pk); const o = (i >> 1) * 3;
    if (i % 2 === 0) { b[o] = v & 0xff; b[o + 1] = (b[o + 1] & 0xf0) | (v >> 8); } else { b[o + 1] = (b[o + 1] & 0x0f) | ((v & 0x0f) << 4); b[o + 2] = v >> 4; }
    return b.toString('base64');
  };
  const pqCases = [
    ['alice', P.alice.out.pqPublicKey], ['bob', P.bob.out.pqPublicKey],
    ['first number = q (3329)', withCoeff(0, 3329)], ['last number = 4095', withCoeff(767, 4095)],
    ['a number = q - 1 (3328, fine)', withCoeff(5, 3328)],
    ['1183 bytes', pk.subarray(0, 1183).toString('base64')], ['1185 bytes', Buffer.concat([pk, Buffer.of(0)]).toString('base64')],
    ['all 0xff', Buffer.alloc(1184, 0xff).toString('base64')], ['not base64', '!'.repeat(1580)], ['empty', ''],
  ];
  out.pqKeys = [];
  for (const [name, key] of pqCases) out.pqKeys.push({ name, key, ok: E.isPqPublicKey(key), fingerprint: await E.pqFingerprint(key) });

  // w1 and w2, every random input scripted
  out.wraps = [];
  const wrapCase = async (name, { by, to, serverId, epoch, pq }) => {
    const raw = det(`raw|${name}`, 32);
    const eph = await ecdhPair(`eph|${name}`);
    const m = det(`m|${name}`, 32);
    const iv = det(`iv|${name}`, 12);
    const wrapped = await scripted(pq ? [m, iv] : [iv], [eph], () => E.wrapGroupKey({
      raw, serverId, epoch, recipientId: P[to].out.id, recipientPub: P[to].out.publicKey,
      recipientPq: pq ? P[to].out.pqPublicKey : null, wrapperId: P[by].out.id, signKey: P[by].signKey,
    }));
    const c = { name, by, to, serverId, epoch, pq, raw: E.b64(raw), ephPkcs8: await pkcs8B64(eph.privateKey), ...(pq ? { m: E.b64(m) } : {}), iv: E.b64(iv), wrapped, check: await E.keyCheck(raw, serverId, epoch) };
    out.wraps.push(c);
    return c;
  };
  const w2 = await wrapCase('w2 alice to bob', { by: 'alice', to: 'bob', serverId: 's_1', epoch: 3, pq: true });
  const w1 = await wrapCase('w1 alice to bob', { by: 'alice', to: 'bob', serverId: 's_1', epoch: 3, pq: false });
  await wrapCase('w2 to self, epoch 0', { by: 'carol', to: 'carol', serverId: 'g_group', epoch: 0, pq: true });
  await wrapCase('w1 unicode server, big epoch', { by: 'bob', to: 'alice', serverId: 'sérvér|ü', epoch: Number.MAX_SAFE_INTEGER, pq: false });
  await wrapCase('w2 bob to carol, epoch 1000', { by: 'bob', to: 'carol', serverId: 's_2', epoch: 1000, pq: true });

  // Negative (and two positive) cases made from those: e2ee.js's answer is recorded by evaluate().
  const resign = async (by, ctx, body, v) => `${v}:${body}:${await E.sign(P[by].signKey, `${ctx}|${body}`)}`;
  const ctx2 = (c, epoch = c.epoch, server = c.serverId, rid = c.to, wid = c.by) => `hearth-gk2|${server}|${epoch}|${rid}|${wid}`;
  const ctx1 = (c) => `hearth-gk|${c.serverId}|${c.epoch}|${c.to}|${c.by}`;
  const body2 = w2.wrapped.split(':').slice(1, 5);
  const body1 = w1.wrapped.split(':').slice(1, 4);
  const sig2 = w2.wrapped.split(':')[5];
  const base = (c) => ({ wrapped: c.wrapped, as: c.to, serverId: c.serverId, epoch: c.epoch, wrapperId: c.by, signPubs: [P[c.by].out.signPublicKey], check: c.check });
  const neg = (name, c, over, expect) => ({ name, ...base(c), ...over, expect });
  // Opened by e2ee.js, raw 31 bytes long, sealed properly for bob.
  const shortSealed = async (c, n) => {
    const eph = await ecdhPair(`eph|short|${n}`);
    const { privateKey } = eph;
    const ephPub = await spkiB64(eph.publicKey);
    const pub = await subtle.importKey('spki', Buffer.from(P[c.to].out.publicKey, 'base64'), ECDH, false, []);
    const bits = await subtle.deriveBits({ name: 'ECDH', public: pub }, privateKey, 256);
    const ctx = ctx1(c);
    const hk = await subtle.importKey('raw', bits, 'HKDF', false, ['deriveKey']);
    const key = await subtle.deriveKey({ name: 'HKDF', hash: 'SHA-256', salt: Buffer.from(ephPub, 'base64').subarray(-32), info: Buffer.from(ctx) }, hk, { name: 'AES-GCM', length: 256 }, false, ['encrypt']);
    const iv = det(`iv|short|${n}`, 12);
    const ct = new Uint8Array(await subtle.encrypt({ name: 'AES-GCM', iv, additionalData: Buffer.from(ctx) }, key, det(`raw|short|${n}`, n)));
    return resign(c.by, ctx, `${ephPub}:${E.b64(iv)}:${E.b64(ct)}`, 'w1');
  };
  out.wrapChecks = [
    neg('w2 under a lower epoch', w2, { epoch: w2.epoch - 1 }, 'signature'),
    neg('w2 under a higher epoch', w2, { epoch: w2.epoch + 1 }, 'signature'),
    neg('w1 under another epoch', w1, { epoch: w1.epoch + 1 }, 'signature'),
    neg('w2 under another server', w2, { serverId: 's_2' }, 'signature'),
    neg('w2 opened by the wrong recipient', w2, { as: 'carol' }, 'signature'),
    neg('w1 opened by the wrong recipient', w1, { as: 'carol' }, 'signature'),
    neg('w2 said to be from someone else', w2, { wrapperId: 'carol', signPubs: [P.carol.out.signPublicKey] }, 'signature'),
    neg('w2 signed by a key not listed', w2, { signPubs: [P.carol.out.signPublicKey] }, 'signature'),
    neg('w2 with no signing key listed', w2, { signPubs: [] }, 'signature'),
    neg('w2 signature as DER', w2, { wrapped: `w2:${body2.join(':')}:${der(sig2)}` }, 'signature'),
    neg('w2 ciphertext flipped (signature then fails)', w2, { wrapped: `w2:${body2.slice(0, 3).join(':')}:${flip(body2[3])}:${sig2}` }, 'signature'),
    neg('w2 AES-GCM tag flipped, signed again by the wrapper', w2, { wrapped: await resign('alice', ctx2(w2), [...body2.slice(0, 3), flip(body2[3], 40)].join(':'), 'w2') }, 'error'),
    neg('w2 ML-KEM ciphertext flipped, signed again', w2, { wrapped: await resign('alice', ctx2(w2), [body2[0], flip(body2[1], 100), ...body2.slice(2)].join(':'), 'w2') }, 'error'),
    neg('w2 ML-KEM ciphertext 1087 bytes, signed again', w2, { wrapped: await resign('alice', ctx2(w2), [body2[0], Buffer.from(body2[1], 'base64').subarray(1).toString('base64'), ...body2.slice(2)].join(':'), 'w2') }, 'error'),
    neg('w2 ephemeral key changed, signed again', w2, { wrapped: await resign('alice', ctx2(w2), [P.carol.out.publicKey, ...body2.slice(1)].join(':'), 'w2') }, 'error'),
    neg('w2 ephemeral key not a point, signed again', w2, { wrapped: await resign('alice', ctx2(w2), [flip(body2[0], 60), ...body2.slice(1)].join(':'), 'w2') }, 'error'),
    neg('w2 with a part left out', w2, { wrapped: `w2:${body2.slice(0, 3).join(':')}:${sig2}` }, 'error'),
    neg('w2 cut short', w2, { wrapped: w2.wrapped.slice(0, 1000) }, 'error'),
    neg('w2 on a device without the ML-KEM seed yet', w2, { noPq: true }, 'no_pq'),
    neg('w1 AES-GCM tag flipped, signed again', w1, { wrapped: await resign('alice', ctx1(w1), [body1[0], body1[1], flip(body1[2], 40)].join(':'), 'w1') }, 'error'),
    neg('unknown version', w1, { wrapped: 'w3' + w1.wrapped.slice(2) }, 'error'),
    neg('w2 signature high-S (WebCrypto accepts it)', w2, { wrapped: `w2:${body2.join(':')}:${highS(sig2)}` }, 'opens'),
    neg('w2 signed by the second of two listed keys', w2, { signPubs: [P.carol.out.signPublicKey, P.alice.out.signPublicKey] }, 'opens'),
    neg('w1 sealing a 31-byte key (e2ee.js takes it; Rust wants 32)', w1, { wrapped: await shortSealed(w1, 31) }, 'strict'),
    neg('w1 with a part after the signature (e2ee.js ignores it)', w1, { wrapped: w1.wrapped + ':extra' }, 'strict'),
    // The signature is not part of the signed text: a server could respell it, and atob reads it the same.
    neg('w2 signature respelled (bits atob drops)', w2, { wrapped: `w2:${body2.join(':')}:${respell(sig2)}` }, 'opens'),
    neg('w2 signature without its padding', w2, { wrapped: `w2:${body2.join(':')}:${sig2.replace(/=+$/, '')}` }, 'opens'),
    neg('w1 signature respelled (bits atob drops)', w1, { wrapped: `w1:${body1.join(':')}:${respell(w1.wrapped.split(':')[4])}` }, 'opens'),
  ];

  // padding steps
  out.padding = [];
  for (const n of [2, 254, 255, 256, 257, 511, 4094, 4095, 4096, 4097, 5119, 5120]) {
    const json = JSON.stringify('x'.repeat(n - 2)); // a JSON string of n bytes
    out.padding.push({ json, padded: E.padded(JSON.parse(json)).length });
  }

  // c2, salt and IV scripted
  out.c2 = [];
  const payloads = [
    ['short', { t: 'hi', ts: 1765700000000 }],
    ['unicode and binding', { t: 'héllo 🔥 — ＢＡＴ', f: [], u: 'AAAAAAAAAAAAAAAAAAAAAA', r: null, th: null, ts: 1765700000000, v: 0 }],
    ['exactly 255 bytes of JSON', { t: 'y'.repeat(255 - 8) }],
    ['exactly 4096 bytes of JSON', { t: 'z'.repeat(4096 - 8) }],
    ['bigger than 4 KiB', { t: 'w'.repeat(6000), p: { q: 'q?', o: ['a', 'b'], m: false } }],
  ];
  for (const [i, [name, payload]] of payloads.entries()) {
    const raw = det(`c2 raw|${i}`, 32);
    const salt = det(`c2 salt|${i}`, 32);
    const iv = det(`c2 iv|${i}`, 12);
    const epoch = [3, 0, 1, Number.MAX_SAFE_INTEGER, 77][i];
    const channelId = i === 1 ? 'chän|nel' : 'c_1';
    const text = await scripted([salt, iv], [], () => E.encryptGroup({ raw, serverId: 's_1', channelId, epoch, authorId: 'alice', signKey: P.alice.signKey, payload }));
    out.c2.push({ name, channelId, epoch, raw: E.b64(raw), salt: E.b64(salt), iv: E.b64(iv), payloadJson: JSON.stringify(payload), payload, text });
  }
  const c = out.c2[0];
  const [, ep, salt, iv, ct, sig] = c.text.split(':');
  const cneg = (name, over) => ({ name, raw: c.raw, channelId: c.channelId, authorId: 'alice', text: c.text, ...over });
  const bobSig = await E.sign(P.bob.signKey, `hearth-c2|${c.channelId}|${ep}|alice|${ep}:${salt}:${iv}:${ct}`);
  // A message whose plaintext is not JSON, sealed properly with the c2 key (e2ee.js's JSON.parse throws).
  // A c2 sealed and signed the way e2ee.js does, around plaintext bytes chosen here (e2ee.js itself only seals JSON
  // it wrote: these are what another client, or a future one, could send).
  const sealC2 = async (rawB64, channelId, epoch, saltB64, ivB64, plain) => {
    const aad = `hearth-c2|${channelId}|${epoch}|alice`;
    const hk = await subtle.importKey('raw', Buffer.from(rawB64, 'base64'), 'HKDF', false, ['deriveKey']);
    const key = await subtle.deriveKey({ name: 'HKDF', hash: 'SHA-256', salt: Buffer.from(saltB64, 'base64'), info: Buffer.from(`hearth-msg-v2|${channelId}`) }, hk, { name: 'AES-GCM', length: 256 }, false, ['encrypt']);
    const body = `${epoch}:${saltB64}:${ivB64}:${E.b64(new Uint8Array(await subtle.encrypt({ name: 'AES-GCM', iv: Buffer.from(ivB64, 'base64'), additionalData: Buffer.from(aad) }, key, plain)))}`;
    return `c2:${body}:${await E.sign(P.alice.signKey, `${aad}|${body}`)}`;
  };
  const notJson = () => sealC2(c.raw, c.channelId, ep, salt, iv, Buffer.from('{"t":"no end'));
  out.c2Negatives = [
    cneg('ciphertext flipped', { text: ['c2', ep, salt, iv, flip(ct, 3), sig].join(':') }),
    cneg('tag flipped', { text: ['c2', ep, salt, iv, flip(ct, Buffer.from(ct, 'base64').length - 1), sig].join(':') }),
    cneg('salt flipped', { text: ['c2', ep, flip(salt), iv, ct, sig].join(':') }),
    cneg('moved to another channel', { channelId: 'c_2' }),
    cneg('said to be by someone else', { authorId: 'bob' }),
    cneg('epoch field changed (lower)', { text: ['c2', String(Number(ep) - 1), salt, iv, ct, sig].join(':') }),
    cneg('epoch field changed (higher)', { text: ['c2', String(Number(ep) + 1), salt, iv, ct, sig].join(':') }),
    cneg('opened with another epoch\'s key', { raw: out.c2[1].raw }),
    cneg('ciphertext cut short', { text: ['c2', ep, salt, iv, ct.slice(0, 40), sig].join(':') }),
    cneg('plaintext not JSON', { text: await notJson() }),
    cneg('not c2', { text: 'c1' + c.text.slice(2) }),
    cneg('signed by someone else', { text: ['c2', ep, salt, iv, ct, bobSig].join(':') }),
    cneg('signature flipped', { text: ['c2', ep, salt, iv, ct, flip(sig)].join(':') }),
    cneg('signature as DER', { text: ['c2', ep, salt, iv, ct, der(sig)].join(':') }),
    cneg('no signature (e2ee.js shows it unverified; Rust refuses it)', { text: ['c2', ep, salt, iv, ct].join(':'), rust: 'error' }),
    cneg('a part after the signature (e2ee.js ignores it)', { text: c.text + ':x' }),
    cneg('epoch written as 03', { text: ['c2', '0' + ep, salt, iv, ct, sig].join(':') }),
    // Spellings atob forgives. The signature is not signed, so a respelled one still verifies; any other part is
    // signed as text, so the message opens but is unverified.
    cneg('signature respelled (bits atob drops)', { text: ['c2', ep, salt, iv, ct, respell(sig)].join(':'), rust: 'opens' }),
    cneg('signature without its padding', { text: ['c2', ep, salt, iv, ct, sig.replace(/=+$/, '')].join(':'), rust: 'opens' }),
    cneg('ciphertext respelled (bits atob drops)', { text: ['c2', ep, salt, iv, respell(ct), sig].join(':') }),
    cneg('salt without its padding', { text: ['c2', ep, salt.replace(/=+$/, ''), iv, ct, sig].join(':') }),
  ];

  // c2 payloads JSON.parse reads and serde_json would not: a cut emoji (app.js slices file names and alt text in UTF-16
  // units, and JSON.stringify writes the lone half as \ud83d), a number beyond a double (Infinity), nesting deeper
  // than 128, and a leading byte-order mark (TextDecoder drops it).
  out.c2Odd = [];
  const cut = (s, n) => s.slice(0, n);
  const deep = (n) => { let x = 'end'; for (let i = 0; i < n; i++) x = i % 2 ? { d: x } : [x]; return x; };
  const odd = [
    ['cut emoji in a file name and its alt text', { t: '', f: [{ name: cut('n'.repeat(254) + '🔥.jpg', 255), alt: cut('a'.repeat(199) + '🔥', 200), k: 'AAAA' }], ts: 1765700000000 }],
    ['cut emoji in the text', { t: cut('🔥'.repeat(3), 5), ts: 1765700000000 }],
    ['nested 200 deep', { t: 'x', p: deep(200) }],
    ['a number beyond a double', Buffer.from('{"t":"x","n":1e400,"m":-1e400,"s":1e-400}')],
    ['a leading byte-order mark', Buffer.concat([Buffer.from([0xef, 0xbb, 0xbf]), Buffer.from('{"t":"bom"}' + ' '.repeat(200))])],
  ];
  for (const [i, [name, payload]] of odd.entries()) {
    const raw = E.b64(det(`c2 odd raw|${i}`, 32));
    const s2 = det(`c2 odd salt|${i}`, 32);
    const i2 = det(`c2 odd iv|${i}`, 12);
    const text = Buffer.isBuffer(payload)
      ? await sealC2(raw, 'c_1', 5, E.b64(s2), E.b64(i2), payload)
      : await scripted([s2, i2], [], () => E.encryptGroup({ raw: new Uint8Array(Buffer.from(raw, 'base64')), serverId: 's_1', channelId: 'c_1', epoch: 5, authorId: 'alice', signKey: P.alice.signKey, payload }));
    out.c2Odd.push({ name, channelId: 'c_1', epoch: 5, raw, text });
  }

  // tc1: channel and group-chat photo tags (salt and IV scripted).
  out.tc1 = [];
  const tagPlaces = [
    { channelId: 'c_1', messageId: 'm_1', fileIndex: 0, tagId: 't_1', authorId: 'alice' },
    { channelId: 'chän|nel', messageId: 'm_ü', fileIndex: 7, tagId: 't|2', authorId: 'alice' },
  ];
  const tagPayloads = [{ n: 'Grandma', fu: '/u/abc.jpg' }, { n: 'héllo 🔥 ' + 'x'.repeat(150), fu: '/u/' + 'z'.repeat(20) }];
  for (const [i, place] of tagPlaces.entries()) {
    const raw = det(`tc1 raw|${i}`, 32);
    const s2 = det(`tc1 salt|${i}`, 32);
    const i2 = det(`tc1 iv|${i}`, 12);
    const epoch = [1, 999999999][i];
    const payload = tagPayloads[i];
    const text = await scripted([s2, i2], [], () => E.encryptGroupTag({ raw, serverId: 's_1', epoch, ...place, signKey: P.alice.signKey, payload }));
    out.tc1.push({ name: `tag ${i}`, ...place, epoch, raw: E.b64(raw), salt: E.b64(s2), iv: E.b64(i2), payloadJson: JSON.stringify(payload), payload, text });
  }
  const t0 = out.tc1[0];
  const [, tep, tsalt, tiv, tct, tsig] = t0.text.split(':');
  const tneg = (name, over) => ({ name, raw: t0.raw, channelId: t0.channelId, messageId: t0.messageId, fileIndex: t0.fileIndex, tagId: t0.tagId, authorId: 'alice', text: t0.text, ...over });
  out.tc1Negatives = [
    tneg('another message', { messageId: 'm_2' }),
    tneg('another file', { fileIndex: 1 }),
    tneg('another tag id', { tagId: 't_2' }),
    tneg('another author', { authorId: 'bob' }),
    tneg('another channel', { channelId: 'c_2' }),
    tneg('another epoch\'s key', { raw: out.tc1[1].raw }),
    tneg('epoch field changed', { text: ['tc1', '2', tsalt, tiv, tct, tsig].join(':') }),
    tneg('epoch 0', { text: ['tc1', '0', tsalt, tiv, tct, tsig].join(':') }),
    tneg('epoch written as 01', { text: ['tc1', '01', tsalt, tiv, tct, tsig].join(':') }),
    tneg('epoch of 10 digits', { text: ['tc1', '1000000000', tsalt, tiv, tct, tsig].join(':') }),
    tneg('a c2 message is not a tag', { text: 'c2' + t0.text.slice(3) }),
    tneg('ciphertext flipped', { text: ['tc1', tep, tsalt, tiv, flip(tct, 3), tsig].join(':') }),
    tneg('a part after the signature', { text: t0.text + ':x' }),
    tneg('no signature', { text: ['tc1', tep, tsalt, tiv, tct].join(':') }),
    tneg('signature flipped', { text: ['tc1', tep, tsalt, tiv, tct, flip(tsig)].join(':') }),
    tneg('signature respelled (bits atob drops)', { text: ['tc1', tep, tsalt, tiv, tct, respell(tsig)].join(':') }),
  ];

  // Voice handshakes: the text secure.js signs (sdpText, read out of secure.js itself) and checks with the pinned key.
  const secure = fs.readFileSync(new URL('../../public/js/secure.js', import.meta.url), 'utf8');
  const sdpLine = secure.match(/const sdpText = (\(channelId, from, to, desc\) => `[^`]*`);/);
  if (!sdpLine) throw new Error('secure.js sdpText not found');
  const sdpText = (0, eval)(sdpLine[1]);
  out.voiceSdp = [];
  for (const [channelId, from, to, type, sdp] of [
    ['vc_1', 'alice', 'bob', 'offer', 'v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\ns=-\r\n'],
    ['dm:dm_1', 'alice', 'carol', 'answer', 'v=0\r\na=fingerprint:sha-256 AB:CD|x\r\n'],
  ]) {
    const text = sdpText(channelId, from, to, { type, sdp });
    out.voiceSdp.push({ channelId, from, to, type, sdp, text, sig: await E.sign(P.alice.signKey, text) });
  }
  return out;
}

// ---------------------------------------------------------------- what e2ee.js does with each case
async function evaluate(v) {
  const people = {};
  for (const [k, p] of Object.entries(v.people)) {
    people[k] = { ...p, priv: await subtle.importKey('pkcs8', Buffer.from(p.pkcs8, 'base64'), ECDH, false, ['deriveBits']), pq: E.pqKeyPair(new Uint8Array(Buffer.from(p.pqSeed, 'base64'))) };
    if (people[k].pq.publicKey !== p.pqPublicKey) throw new Error('ML-KEM key from seed changed');
  }
  const res = { keyCheck: [], canonicalKey: [], pqKeys: [], wraps: [], wrapChecks: [], padding: [], c2: [], c2Negatives: [], c2Odd: [], tc1: [], tc1Negatives: [], voiceSdp: [] };
  for (const c of v.keyCheck) res.keyCheck.push(await E.keyCheck(new Uint8Array(Buffer.from(c.raw, 'base64')), c.serverId, c.epoch));
  for (const c of v.canonicalKey) res.canonicalKey.push(E.canonicalKey(c.key));
  for (const c of v.pqKeys) res.pqKeys.push([E.isPqPublicKey(c.key), await E.pqFingerprint(c.key)]);
  const unwrap = (c, me, over = {}) => E.unwrapGroupKey({
    wrapped: c.wrapped, serverId: c.serverId, epoch: c.epoch, myId: me.id, myPriv: me.priv, myPub: me.publicKey,
    myPq: c.noPq ? null : me.pq, wrapperId: c.by ?? c.wrapperId, wrapperSignPub: c.signPubs ?? people[c.by].signPublicKey, ...over,
  });
  for (const c of v.wraps) res.wraps.push(E.b64(await unwrap(c, people[c.to])));
  for (const c of v.wrapChecks) {
    try {
      const raw = await unwrap(c, people[c.as]);
      res.wrapChecks.push({ opens: E.b64(raw), checkOk: (await E.keyCheck(raw, c.serverId, c.epoch)) === c.check });
    } catch (e) { res.wrapChecks.push({ error: e.code || e.message }); }
  }
  for (const c of v.padding) res.padding.push(E.padded(JSON.parse(c.json)).length);
  const open = (c) => E.decryptGroup({ raw: new Uint8Array(Buffer.from(c.raw, 'base64')), serverId: 's_1', channelId: c.channelId, authorId: c.authorId ?? 'alice', authorSignPub: [v.people.alice.signPublicKey], text: c.text });
  for (const c of v.c2) { const r = await open(c); res.c2.push({ payload: r.payload, verified: r.verified, epoch: E.groupEpoch(c.text) }); }
  for (const c of v.c2Negatives) {
    try { const r = await open(c); res.c2Negatives.push(r.verified ? 'opens' : 'unverified'); } catch { res.c2Negatives.push('error'); }
  }
  // What the page holds after JSON.parse, written as JSON.stringify would write it once made well formed (a lone
  // surrogate as U+FFFD; Infinity is written as null anyway).
  const wellFormed = (x) => JSON.stringify(x, function (k, y) {
    if (typeof y === 'string') return y.toWellFormed();
    if (y && typeof y === 'object' && !Array.isArray(y)) return Object.fromEntries(Object.entries(y).map(([a, b]) => [a.toWellFormed(), b]));
    return y;
  });
  for (const c of v.c2Odd) { const r = await open(c); res.c2Odd.push({ verified: r.verified, expect: wellFormed(r.payload) }); }
  const openTag = (c) => E.decryptGroupTag({ raw: new Uint8Array(Buffer.from(c.raw, 'base64')), serverId: 's_1', channelId: c.channelId, messageId: c.messageId, fileIndex: c.fileIndex, tagId: c.tagId, authorId: c.authorId, authorSignPub: [v.people.alice.signPublicKey], text: c.text });
  for (const c of v.tc1) { const r = await openTag(c); res.tc1.push({ payload: r.payload, verified: r.verified, epoch: E.tagEpoch(c.text) }); }
  for (const c of v.tc1Negatives) {
    try { const r = await openTag(c); res.tc1Negatives.push(r.verified ? 'opens' : 'unverified'); } catch { res.tc1Negatives.push('error'); }
  }
  for (const c of v.voiceSdp) res.voiceSdp.push(await E.verify(v.people.alice.signPublicKey, c.text, c.sig));
  return res;
}

// What the Rust tests read: each case with what e2ee.js did.
function record(v, r) {
  v.keyCheck.forEach((c, i) => { if (r.keyCheck[i] !== c.check) throw new Error('keyCheck'); });
  v.wraps.forEach((c, i) => { if (r.wraps[i] !== c.raw) throw new Error('wrap does not open'); });
  v.c2.forEach((c, i) => { if (!r.c2[i].verified || JSON.stringify(r.c2[i].payload) !== JSON.stringify(c.payload)) throw new Error('c2 does not open'); });
  v.padding.forEach((c, i) => { if (r.padding[i] !== c.padded) throw new Error('padding'); });
  v.wrapChecks.forEach((c, i) => {
    const x = r.wrapChecks[i];
    const want = c.expect;
    const ok = want === 'opens' || want === 'strict' ? x.opens && (want === 'strict' || x.checkOk) : !!x.error && (want !== 'no_pq' || x.error === 'no_pq') && (want !== 'signature' || /did not verify/.test(x.error));
    if (!ok) throw new Error(`e2ee.js did not do what "${c.name}" expects: ${JSON.stringify(x)}`);
    if (x.error) c.jsError = x.error; else delete c.jsError;
  });
  v.c2Negatives.forEach((c, i) => {
    const js = r.c2Negatives[i];
    // Where e2ee.js opens one, Rust must too if the case says rust: 'opens'; otherwise Rust is stricter on purpose.
    c.js = js === 'opens' && c.rust !== 'opens' ? 'strict' : js;
  });
  v.c2Odd.forEach((c, i) => {
    if (!r.c2Odd[i].verified) throw new Error(`c2 "${c.name}" does not open in e2ee.js`);
    c.expect = r.c2Odd[i].expect;
  });
  v.tc1.forEach((c, i) => { if (!r.tc1[i].verified || r.tc1[i].epoch !== c.epoch || JSON.stringify(r.tc1[i].payload) !== JSON.stringify(c.payload)) throw new Error('tc1 does not open'); });
  v.tc1Negatives.forEach((c, i) => { c.js = r.tc1Negatives[i]; });
  v.voiceSdp.forEach((c, i) => { if (r.voiceSdp[i] !== true) throw new Error('voice signature'); });
  return v;
}

// Signatures (64 bytes: 88 characters; DER: 96) are left out of the comparison: WebCrypto's ECDSA is randomised.
const noSigs = (x) => x.split(':').map((p, i) => (i > 0 && p.length >= 84 && p.length <= 96 && !/[|]/.test(p) ? '<sig>' : p)).join(':');
const normal = (v) => JSON.stringify(v, (k, x) => (typeof x === 'string' && /^(w[123]|c[12]|tc1):/.test(x) ? noSigs(x) : k === 'jsError' || k === 'e2eeSha256' || k === 'sig' ? undefined : x));

if (!check) {
  const v = await build();
  record(v, await evaluate(v));
  fs.mkdirSync(new URL('./out/', import.meta.url), { recursive: true });
  fs.writeFileSync(OUT, JSON.stringify(v, null, 1) + '\n');
  console.log('wrote', OUT.pathname, `(${v.wraps.length} wraps, ${v.wrapChecks.length} wrap checks, ${v.c2.length} c2, ${v.c2Negatives.length} c2 negatives, ${v.c2Odd.length} odd c2, ${v.tc1.length} tc1, ${v.tc1Negatives.length} tc1 negatives, ${v.voiceSdp.length} voice)`);
  process.exit(0);
}

const saved = JSON.parse(fs.readFileSync(OUT, 'utf8'));
let failed = 0;
const same = (what, a, b) => {
  if (a === b) return console.log('PASS ', what);
  failed++;
  console.log('FAIL ', what);
};
// (1) made again by today's e2ee.js: the same bytes up to the (randomised) signatures.
const fresh = await build();
same('group vectors made again by e2ee.js are the same bytes (signatures aside)', normal(record(fresh, await evaluate(fresh))), normal(saved));
// (2) today's e2ee.js opens and refuses the committed cases as recorded.
try {
  const again = JSON.parse(JSON.stringify(saved));
  same('e2ee.js opens and refuses every committed group case as recorded', JSON.stringify(record(again, await evaluate(again))), JSON.stringify(saved));
} catch (e) { failed++; console.log('FAIL ', e.message); }
if (fresh.e2eeSha256 !== saved.e2eeSha256) console.log('::warning title=Cindrly vectors::e2ee.js changed since out/group.json was made; if the checks pass, run `node gen-group.mjs` and commit.');
if (failed) {
  console.log('::error title=Protocol changed::e2ee.js no longer makes or reads the committed group vectors. Update hearth/apps/core in the same PR, then run `node gen-group.mjs`.');
  process.exit(1);
}
console.log('group vectors match e2ee.js');
