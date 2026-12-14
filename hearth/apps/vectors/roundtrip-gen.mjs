// Round trip, step 1: fresh random keys and messages made by the real e2ee.js, for the Rust side (cindrly-vec) to
// open. Usage: node roundtrip-gen.mjs <out.json>
// Covers the account keys, the identity envelope, ML-KEM-768 from the envelope seed, d2, d3, w1, w2, keyCheck and c2.
import fs from 'node:fs';
import { E } from './shim.mjs';
const out = {};
// (1) account keys
const salt = E.newKdfSalt();
const username = 'alice', password = 'correct horse ＢＡＴＴＥＲＹ staple'; // fullwidth -> exercises NFKC
const t0 = Date.now();
const { authKey, wrapKey } = await E.deriveKeys(username, password, { kdf: 'argon2id', salt });
out.kdf = { username, password, salt, authKey, ms: Date.now() - t0 };
// identity envelope for alice (sealed with wrapKey) -> lets Rust test wrapKey + envelope format
const alice = await E.createIdentity(wrapKey);
out.kdf.encPrivateKey = alice.encPrivateKey;
out.alice = { id: 'u_alice', publicKey: alice.publicKey, pqPublicKey: E.pqKeyPair(alice.pqSeed).publicKey };
// bob: another account; we give Rust bob's raw secrets via his own envelope + wrap key
const bobSalt = E.newKdfSalt();
const bobK = await E.deriveKeys('bob', 'hunter2', { kdf: 'argon2id', salt: bobSalt });
const bob = await E.createIdentity(bobK.wrapKey);
out.bob = { id: 'u_bob', password: 'hunter2', salt: bobSalt, authKey: bobK.authKey, encPrivateKey: bob.encPrivateKey, publicKey: bob.publicKey, pqPublicKey: E.pqKeyPair(bob.pqSeed).publicKey };
// alice signing key
const sk = await E.createSigningKey(alice.privateKey, alice.publicKey);
out.alice.signPublicKey = sk.signPublicKey;
const payload = { t: 'hello from JS — héllo 🔥', ts: 1765700000000 };
out.payload = payload;
// (2) DM: d2 and d3 from alice to bob
out.d2 = { dmId: 'dm_1', authorId: 'u_alice', text: await E.encryptDm({ myPriv: alice.privateKey, theirPub: bob.publicKey, dmId: 'dm_1', authorId: 'u_alice', payload }) };
out.d3 = { dmId: 'dm_1', authorId: 'u_alice', text: await E.encryptDm3({ dmId: 'dm_1', authorId: 'u_alice', myPriv: alice.privateKey, myPub: alice.publicKey, myPq: out.alice.pqPublicKey, peerId: 'u_bob', peerPub: bob.publicKey, peerPq: out.bob.pqPublicKey, payload }) };
// (3) group key w2 (ML-KEM-768 hybrid) wrapped by alice for bob, plus w1, plus a c2 channel message
const raw = E.newGroupKey();
out.group = { serverId: 's_1', epoch: 3, rawB64: E.b64(raw), keyCheck: await E.keyCheck(raw, 's_1', 3) };
out.group.w2 = await E.wrapGroupKey({ raw, serverId: 's_1', epoch: 3, recipientId: 'u_bob', recipientPub: bob.publicKey, recipientPq: out.bob.pqPublicKey, wrapperId: 'u_alice', signKey: sk.signKey });
out.group.w1 = await E.wrapGroupKey({ raw, serverId: 's_1', epoch: 3, recipientId: 'u_bob', recipientPub: bob.publicKey, recipientPq: null, wrapperId: 'u_alice', signKey: sk.signKey });
out.group.c2 = { channelId: 'c_1', authorId: 'u_alice', text: await E.encryptGroup({ raw, serverId: 's_1', channelId: 'c_1', epoch: 3, authorId: 'u_alice', signKey: sk.signKey, payload }) };
fs.writeFileSync(process.argv[2], JSON.stringify(out, null, 1));
console.log('wrote', process.argv[2], 'argon2 ms', out.kdf.ms);
