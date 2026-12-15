// Checks the seeded mode of shim.mjs itself: the same label gives the same bytes (keys, IVs, ML-KEM, signatures),
// a different label different ones, seeded signatures verify with the real WebCrypto, and unseeded is random again.
import { E, seeded, unseeded } from './lib/vec.mjs';

let failed = 0;
const ok = (what, cond) => {
  console.log(`${cond ? 'PASS' : 'FAIL'}  ${what}`);
  if (!cond) failed++;
};

async function sample(label) {
  const rng = label ? seeded(label) : (unseeded(), null);
  const wrapKey = await crypto.subtle.importKey('raw', new Uint8Array(32).fill(7), 'AES-GCM', false, ['encrypt', 'decrypt']);
  rng?.mark();
  const alice = await E.createIdentity(wrapKey);
  const bob = await E.createIdentity(wrapKey);
  const draws = rng?.take();
  const sk = await E.createSigningKey(alice.privateKey, alice.publicKey);
  const pq = E.pqKeyPair(bob.pqSeed);
  const raw = E.newGroupKey();
  const w2 = await E.wrapGroupKey({ raw, serverId: 's1', epoch: 3, recipientId: 'u_bob', recipientPub: bob.publicKey,
    recipientPq: pq.publicKey, wrapperId: 'u_alice', signKey: sk.signKey });
  const c2 = await E.encryptGroup({ raw, serverId: 's1', channelId: 'c1', epoch: 3, authorId: 'u_alice', signKey: sk.signKey, payload: { t: 'hi' } });
  const back = await E.unwrapGroupKey({ wrapped: w2, serverId: 's1', epoch: 3, myId: 'u_bob', myPriv: bob.privateKey,
    myPub: bob.publicKey, myPq: pq, wrapperId: 'u_alice', wrapperSignPub: sk.signPublicKey });
  const dec = await E.decryptGroup({ raw, serverId: 's1', channelId: 'c1', authorId: 'u_alice', authorSignPub: sk.signPublicKey, text: c2 });
  return { out: [alice.publicKey, alice.encPrivateKey, bob.publicKey, sk.signPublicKey, sk.encSignPrivateKey, pq.publicKey, w2, c2].join('\n'),
    roundTrip: Buffer.from(back).equals(Buffer.from(raw)) && dec.verified && dec.payload.t === 'hi', draws };
}

const a = await sample('selftest');
const b = await sample('selftest');
const c = await sample('selftest other');
const r1 = await sample(null);
const r2 = await sample(null);
ok('seeded: same label, same bytes (identity, envelope, signing key, ML-KEM, w2, c2 with signatures)', a.out === b.out);
ok('seeded: different label, different bytes', a.out !== c.out);
ok('seeded: w2 and c2 open, and the deterministic signatures verify with WebCrypto', a.roundTrip && c.roundTrip);
ok('seeded: draws are recorded (two P-256 keys, two seeds, IVs)', a.draws.filter((d) => d.p256).length === 2 && a.draws.length >= 6);
ok('unseeded: random again', r1.out !== r2.out && r1.roundTrip && r2.roundTrip);
if (failed) process.exit(1);
console.log('shim selftest ok');
