// What every vectors/gen-<area>.mjs uses: the real e2ee.js (shim.mjs), the seeded mode, and emit(), which writes
// out/<area>.json or, with --check, compares with the committed file and fails with "Protocol changed".
// See ../README.md for the convention.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { E, seeded, unseeded, fileSha256, HEARTH, cryptoShim } from '../shim.mjs';
import { sourceSha256 } from './snippets.mjs';

export { E, seeded, unseeded, fileSha256, HEARTH, cryptoShim };

export const VECTORS = fileURLToPath(new URL('../', import.meta.url));
export const OUT = path.join(VECTORS, 'out');
export const CHECK = process.argv.includes('--check');

/** The web-client files a vector file depends on by default (plan section 4, drift alarm). */
export const DEFAULT_SOURCES = ['public/js/e2ee.js', 'public/vendor/ml-kem.js', 'public/js/binding.js', 'public/js/secure.js'];

// ("file#piece": the SHA-256 of one piece of the file, lib/snippets.mjs.)
export const sourceHashes = (list = DEFAULT_SOURCES) => Object.fromEntries(list.map((p) => [p, p.includes('#') ? sourceSha256(HEARTH, p) : fileSha256(p)]));

export const hex = (b) => Buffer.from(b).toString('hex');
export const unhex = (s) => new Uint8Array(Buffer.from(s, 'hex'));
export const b64 = (b) => Buffer.from(b).toString('base64');
export const unb64 = (s) => new Uint8Array(Buffer.from(s, 'base64'));

/** Runs fn and returns 'ok:<result>' or 'rejected' (what the real JS did with a negative vector). */
export async function verdict(fn) {
  try {
    const r = await fn();
    if (r === null || r === undefined || r === false) return 'rejected';
    return 'accepted';
  } catch {
    return 'rejected';
  }
}

const render = (obj) => JSON.stringify(obj, null, 2) + '\n';

// First path where two JSON values differ, for a readable failure.
function firstDiff(a, b, at = '') {
  if (typeof a !== typeof b || Array.isArray(a) !== Array.isArray(b) || a === null || b === null || typeof a !== 'object') {
    return JSON.stringify(a) === JSON.stringify(b) ? null : at || '(root)';
  }
  const keys = new Set([...Object.keys(a), ...Object.keys(b)]);
  for (const k of keys) {
    const d = firstDiff(a[k], b[k], `${at}${Array.isArray(a) ? `[${k}]` : `.${k}`}`);
    if (d) return d;
  }
  return null;
}

/**
 * Writes out/<area>.json, or with --check compares it. `generatorUrl` is the generator's import.meta.url.
 * options.sources: hearth-relative files to record (default DEFAULT_SOURCES); options.seed: the seeded() label.
 */
export async function emit(area, vectors, generatorUrl, { sources = DEFAULT_SOURCES, seed = null } = {}) {
  unseeded();
  const file = path.join(OUT, `${area}.json`);
  const doc = {
    area,
    generator: path.basename(fileURLToPath(generatorUrl)),
    seed,
    sources: sourceHashes(sources),
    vectors,
  };
  if (!CHECK) {
    fs.mkdirSync(OUT, { recursive: true });
    fs.writeFileSync(file, render(doc));
    console.log(`wrote out/${area}.json`);
    return;
  }
  let saved;
  try {
    saved = JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch (e) {
    fail(area, `out/${area}.json is missing or unreadable (${e.message}). Run \`npm run gen\` and commit it.`);
  }
  const changedSources = Object.keys(doc.sources).filter((k) => saved.sources?.[k] !== doc.sources[k]);
  const diff = firstDiff(doc.vectors, saved.vectors);
  if (diff) {
    fail(area, `the web client no longer produces out/${area}.json (first difference at vectors${diff}). ` +
      'Update the Rust core (hearth/apps/core) in the same PR, then run `npm run gen` in hearth/apps/vectors.');
  }
  if (changedSources.length) {
    fail(area, `${changedSources.join(', ')} changed since out/${area}.json was made (outputs still match). ` +
      'Run `npm run gen` in hearth/apps/vectors and commit the vector files.');
  }
  if (render(doc) !== fs.readFileSync(file, 'utf8')) {
    fail(area, `out/${area}.json is not in the generator's exact form. Run \`npm run gen\`.`);
  }
  console.log(`PASS  ${area}: byte for byte what the web client produces`);
}

function fail(area, why) {
  console.log(`::error title=Protocol changed (${area})::${why}`);
  console.log(`FAIL  ${area}: Protocol changed: ${why}`);
  process.exit(1);
}
