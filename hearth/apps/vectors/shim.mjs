// Loads the web client's real hearth/public/js/e2ee.js under Node, with the two browser things it needs:
// window.crypto (Node's WebCrypto) and window.hashwasm (the same Argon2 library the server serves as /vendor/argon2.js).
// Nothing in e2ee.js is changed or copied.
import { webcrypto, createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const hashwasm = require('hash-wasm');

// hearth/, two folders up from apps/vectors.
export const HEARTH = fileURLToPath(new URL('../../', import.meta.url));
export const E2EE_PATH = HEARTH + 'public/js/e2ee.js';

globalThis.window = { crypto: webcrypto, hashwasm: { argon2id: hashwasm.argon2id } };

export const E = await import(E2EE_PATH);

// Which e2ee.js made a vector file (the drift alarm compares it).
export const e2eeSha256 = () => createHash('sha256').update(fs.readFileSync(E2EE_PATH)).digest('hex');
