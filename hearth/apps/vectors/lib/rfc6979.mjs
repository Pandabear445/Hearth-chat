// Deterministic ECDSA P-256 with SHA-256 (RFC 6979 section 3.2), signature as raw r||s (IEEE P1363, what WebCrypto
// and e2ee.js use). Only for the seeded mode of the vector shim: it makes signatures reproducible so vector files can
// be compared byte for byte. Rust's p256 signer uses the same RFC 6979 nonces. Verification stays the real WebCrypto.
import { createECDH, createHash, createHmac } from 'node:crypto';

export const N = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551n;

const toBig = (buf) => BigInt('0x' + (Buffer.from(buf).toString('hex') || '0'));
const to32 = (n) => Buffer.from(n.toString(16).padStart(64, '0'), 'hex');
const mod = (a, m) => ((a % m) + m) % m;
function inv(a, m) {
  let [r0, r1, s0, s1] = [mod(a, m), m, 1n, 0n];
  while (r1 !== 0n) {
    const q = r0 / r1;
    [r0, r1] = [r1, r0 - q * r1];
    [s0, s1] = [s1, s0 - q * s1];
  }
  if (r0 !== 1n) throw new Error('not invertible');
  return mod(s0, m);
}
// x coordinate of k*G, by letting OpenSSL compute the public key of the "private key" k.
const kGx = (k) => {
  const e = createECDH('prime256v1');
  e.setPrivateKey(to32(k));
  return toBig(e.getPublicKey().subarray(1, 33));
};

/** Public key (65-byte uncompressed point) of a private scalar given as 32 bytes. */
export function publicPoint(d32) {
  const e = createECDH('prime256v1');
  e.setPrivateKey(Buffer.from(d32));
  return e.getPublicKey();
}

/** RFC 6979 signature (64 bytes r||s) of message bytes with the private scalar d (32 bytes). */
export function sign(d32, message) {
  const d = toBig(d32);
  if (d <= 0n || d >= N) throw new Error('bad private key');
  const h1 = createHash('sha256').update(Buffer.from(message)).digest();
  const z = toBig(h1);
  const x = to32(d);
  const h = to32(mod(z, N));
  const hmac = (k, ...parts) => createHmac('sha256', k).update(Buffer.concat(parts)).digest();
  let V = Buffer.alloc(32, 1);
  let K = Buffer.alloc(32, 0);
  K = hmac(K, V, Buffer.of(0), x, h);
  V = hmac(K, V);
  K = hmac(K, V, Buffer.of(1), x, h);
  V = hmac(K, V);
  for (;;) {
    V = hmac(K, V);
    const k = toBig(V);
    if (k >= 1n && k < N) {
      const r = mod(kGx(k), N);
      if (r !== 0n) {
        const s = mod(inv(k, N) * (z + r * d), N);
        if (s !== 0n) return new Uint8Array(Buffer.concat([to32(r), to32(s)]));
      }
    }
    K = hmac(K, V, Buffer.of(0));
    V = hmac(K, V);
  }
}

// RFC 6979 A.2.5 (P-256, SHA-256, message "sample"): checked every time this module loads.
{
  const d = Buffer.from('c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721', 'hex');
  const sig = Buffer.from(sign(d, Buffer.from('sample'))).toString('hex');
  const want = 'efd48b2aacb6a8fd1140dd9cd45e81d69d2c877b56aaf991c34d0ea84eaf3716' +
    'f7cb1c942d657c41d436c7a1b6e29f65f3e900dbb9aff4064dc4ab2f843acda8';
  if (sig !== want) throw new Error('rfc6979 self-test failed: ' + sig);
}
