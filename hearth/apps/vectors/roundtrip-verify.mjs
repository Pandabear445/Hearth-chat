// Round trip, step 3: the real e2ee.js (as Alice) opens what the Rust side made in step 2, with Rust's random keys,
// IVs and signatures. Usage: node roundtrip-verify.mjs <from-gen.json> <from-rust.json>
import fs from 'node:fs';
import assert from 'node:assert/strict';
import { E } from './shim.mjs';

const v = JSON.parse(fs.readFileSync(process.argv[2]));
const r = JSON.parse(fs.readFileSync(process.argv[3]));
const { wrapKey } = await E.deriveKeys(v.kdf.username, v.kdf.password, { kdf: 'argon2id', salt: v.kdf.salt });
const { privateKey, pqSeed } = await E.unwrapIdentity(wrapKey, v.kdf.encPrivateKey);
const myPq = E.pqKeyPair(pqSeed);
let pass = 0;
const ok = (name) => { pass++; console.log('PASS  JS opens Rust', name); };
const d3 = await E.decryptDm3({ text: r.d3.text, dmId: 'dm_1', authorId: 'u_bob', myId: 'u_alice', myPriv: privateKey, myPub: v.alice.publicKey, myPq, authorPub: v.bob.publicKey });
assert.deepEqual(d3.payload, r.payload); ok('d3 DM (ML-KEM-768 hybrid)');
const raw = await E.unwrapGroupKey({ wrapped: r.group.w2, serverId: 's_1', epoch: 4, myId: 'u_alice', myPriv: privateKey, myPub: v.alice.publicKey, myPq, wrapperId: 'u_bob', wrapperSignPub: r.bobSignPublicKey });
assert.equal(E.b64(raw), r.group.rawB64); ok('w2 group key (ECDSA signature from Rust verified by WebCrypto)');
const c2 = await E.decryptGroup({ raw, serverId: 's_1', channelId: 'c_1', authorId: 'u_bob', authorSignPub: r.bobSignPublicKey, text: r.group.c2.text });
assert.deepEqual(c2.payload, r.payload); assert.equal(c2.verified, true); ok('c2 channel message, signature verified');
console.log(`JS SUMMARY: ${pass} passed, 0 failed`);
