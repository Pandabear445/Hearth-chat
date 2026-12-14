// Fixed test vectors for the Rust core, made by the real e2ee.js.
//   node gen.mjs           writes out/kdf.json (commit it)
//   node gen.mjs --check   recomputes everything that is fixed and checks out/kdf.json still matches (CI)
// Argon2id and PBKDF2 outputs are fixed for a given password and salt, so they must match byte for byte. The identity
// envelope has random keys and a random IV, so --check opens the committed one with today's e2ee.js instead.
// Seeded random numbers, so every format can be fixed, come with milestone M1 (docs/NATIVE-APPS-PLAN.md section 4).
import fs from 'node:fs';
import { E, e2eeSha256 } from './shim.mjs';

const OUT = new URL('./out/kdf.json', import.meta.url);
const check = process.argv.includes('--check');

// The salt the app's hello screen uses: base64 of "cindrly-m0-salt!" (16 bytes, as e2ee.js newKdfSalt makes).
const SMOKE_SALT = Buffer.from('cindrly-m0-salt!').toString('base64');
const salt = (n) => Buffer.from(Array.from({ length: 16 }, (_, i) => (i * 7 + n) & 0xff)).toString('base64');

const ARGON2_CASES = [
  { name: 'app smoke test', password: 'cindrly-m0-smoke', salt: SMOKE_SALT },
  { name: 'fullwidth letters (NFKC)', password: 'correct horse ＢＡＴＴＥＲＹ staple', salt: salt(1) },
  { name: 'accents and emoji', password: 'pässwörd 🔥 ﬁ', salt: salt(2) },
  { name: 'short ascii', password: 'hunter2', salt: salt(3) },
];
// PBKDF2 (accounts from before Argon2id): the username is lower-cased, the password is not normalised.
const PBKDF2_CASES = [
  { name: 'mixed-case username', username: 'Alice', password: 'hunter2' },
  { name: 'non-ascii, not normalised', username: 'ÉVE', password: 'ＢＡＴ' },
];

const argon2id = async (c) => ({ ...c, authKey: (await E.deriveKeys('', c.password, { kdf: 'argon2id', salt: c.salt })).authKey });
const pbkdf2 = async (c) => ({ ...c, authKey: (await E.deriveKeys(c.username, c.password, { kdf: 'pbkdf2' })).authKey });

const fresh = {
  e2eeSha256: e2eeSha256(),
  argon2id: await Promise.all(ARGON2_CASES.map(argon2id)),
  pbkdf2: await Promise.all(PBKDF2_CASES.map(pbkdf2)),
};

if (!check) {
  const env = { password: 'envelope test', salt: salt(9) };
  const { wrapKey } = await E.deriveKeys('', env.password, { kdf: 'argon2id', salt: env.salt });
  const id = await E.createIdentity(wrapKey);
  fresh.envelope = { ...env, encPrivateKey: id.encPrivateKey, publicKey: id.publicKey };
  fs.mkdirSync(new URL('./out/', import.meta.url), { recursive: true });
  fs.writeFileSync(OUT, JSON.stringify(fresh, null, 2) + '\n');
  console.log('wrote', OUT.pathname);
  process.exit(0);
}

const saved = JSON.parse(fs.readFileSync(OUT, 'utf8'));
let failed = 0;
const same = (what, a, b) => {
  if (JSON.stringify(a) === JSON.stringify(b)) return console.log('PASS ', what);
  failed++;
  console.log('FAIL ', what, '\n  committed:', JSON.stringify(b), '\n  e2ee.js now:', JSON.stringify(a));
};
same('argon2id authKey vectors', fresh.argon2id, saved.argon2id);
same('pbkdf2 authKey vectors', fresh.pbkdf2, saved.pbkdf2);
const { wrapKey } = await E.deriveKeys('', saved.envelope.password, { kdf: 'argon2id', salt: saved.envelope.salt });
const { privateKey } = await E.unwrapIdentity(wrapKey, saved.envelope.encPrivateKey);
same('identity envelope opens, same public key', await E.ownsPublicKey(privateKey, saved.envelope.publicKey), true);
if (fresh.e2eeSha256 !== saved.e2eeSha256) {
  // e2ee.js changed. If the outputs above still match, the change didn't touch these formats; regenerate to record it.
  console.log('::warning title=Cindrly vectors::hearth/public/js/e2ee.js changed since apps/vectors/out/kdf.json was made. ' +
    'If the vectors still pass, run `node gen.mjs` in hearth/apps/vectors and commit the result.');
}
if (failed) {
  console.log('::error title=Protocol changed::e2ee.js no longer produces the committed vectors. Update the Rust core (hearth/apps/core) in the same PR, then run `node gen.mjs`.');
  process.exit(1);
}
console.log('vectors match e2ee.js');
