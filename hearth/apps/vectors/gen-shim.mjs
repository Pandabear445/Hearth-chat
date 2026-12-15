// Vectors for the vector framework itself (lib/vec.mjs, shim.mjs): in seeded mode, e2ee.js createSigningKey and
// sign() give RFC 6979 signatures, which Rust's p256 signer must reproduce byte for byte (tests/shim.rs). This is
// what lets every other area compare signed formats (w1, w2, c2, tc1, lkc1, voice) as whole strings.
import { E, seeded, emit } from './lib/vec.mjs';

const SEED = 'shim v1';
const rng = seeded(SEED);
const wrapKey = await crypto.subtle.importKey('raw', new Uint8Array(32).fill(1), 'AES-GCM', false, ['encrypt', 'decrypt']);
const id = await E.createIdentity(wrapKey);
const signing = [];
for (let i = 0; i < 4; i++) {
  rng.mark();
  const sk = await E.createSigningKey(id.privateKey, id.publicKey);
  const draws = rng.take();
  const key = draws.find((d) => d.p256);
  const messages = ['', 'hearth-own-key|u_1|AAAA', `hearth-c2|c_1|${i}|u_1|body ✓ ${'x'.repeat(i * 300)}`];
  const sigs = [];
  for (const text of messages) sigs.push({ text, sig: await E.sign(sk.signKey, text), verifies: await E.verify(sk.signPublicKey, text, await E.sign(sk.signKey, text)) });
  signing.push({ d: key.p256.d, signPublicKey: sk.signPublicKey, spkiFromDraw: key.p256.spki, sigs });
}
await emit('shim', { signing }, import.meta.url, { seed: SEED, sources: ['public/js/e2ee.js'] });
