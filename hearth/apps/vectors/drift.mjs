// Drift alarm, the fast part: every committed vector file names the web-client files that made it and their SHA-256.
// If one of those files changed and the vectors were not regenerated, fail with "Protocol changed".
// (npm run check also reruns every generator and compares the outputs byte for byte.)
import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const VECTORS = fileURLToPath(new URL('./', import.meta.url));
const HEARTH = path.join(VECTORS, '../../');
const sha = (rel) => {
  try {
    return createHash('sha256').update(fs.readFileSync(path.join(HEARTH, rel))).digest('hex');
  } catch {
    return 'missing';
  }
};

const files = fs.readdirSync(path.join(VECTORS, 'out')).filter((f) => f.endsWith('.json')).sort();
let failed = 0;
for (const f of files) {
  const doc = JSON.parse(fs.readFileSync(path.join(VECTORS, 'out', f), 'utf8'));
  // Files made before lib/vec.mjs record each source in its own field instead.
  const legacy = { e2eeSha256: 'public/js/e2ee.js', bindingSha256: 'public/js/binding.js', secureSha256: 'public/js/secure.js' };
  const sources = { ...doc.sources };
  for (const [field, rel] of Object.entries(legacy)) if (typeof doc[field] === 'string') sources[rel] = doc[field];
  if (!Object.keys(sources).length) {
    failed++;
    console.log(`::error title=Protocol changed::out/${f} records no source hashes; make it with lib/vec.mjs emit().`);
    continue;
  }
  const changed = Object.entries(sources).filter(([p, h]) => sha(p) !== h).map(([p]) => p);
  if (changed.length) {
    failed++;
    console.log(`::error title=Protocol changed::${changed.join(', ')} changed since out/${f} was made. ` +
      'If the format changed, update the Rust core (hearth/apps/core) in the same PR; then run `npm run gen` in ' +
      'hearth/apps/vectors and commit out/.');
    console.log(`FAIL  ${f}: Protocol changed (${changed.join(', ')})`);
  } else {
    console.log(`PASS  ${f}: sources unchanged (${Object.keys(sources).length} files)`);
  }
}
if (failed) process.exit(1);
console.log(`drift: ${files.length} vector files, all made by today's web client`);
