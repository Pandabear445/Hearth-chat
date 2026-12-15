// Runs every generator: gen.mjs (M0, out/kdf.json) and each gen-<area>.mjs, then the drift check.
//   node run-gens.mjs            regenerate out/*.json
//   node run-gens.mjs --check    CI: every generator compares instead of writing; any difference fails
// Each generator runs in its own process, so one area's seeded stream never depends on another's.
import fs from 'node:fs';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const here = fileURLToPath(new URL('./', import.meta.url));
const check = process.argv.includes('--check');
const gens = ['gen.mjs', ...fs.readdirSync(here).filter((f) => /^gen-[a-z0-9-]+\.mjs$/.test(f)).sort()];
const node = [process.execPath, '--disable-warning=MODULE_TYPELESS_PACKAGE_JSON'];
const failed = [];
for (const g of gens) {
  const t0 = Date.now();
  const r = spawnSync(node[0], [...node.slice(1), g, ...(check ? ['--check'] : [])], { cwd: here, stdio: 'inherit' });
  console.log(`  (${g}: ${((Date.now() - t0) / 1000).toFixed(1)} s)`);
  if (r.status !== 0) failed.push(g);
}
if (check) {
  const r = spawnSync(node[0], [...node.slice(1), 'drift.mjs'], { cwd: here, stdio: 'inherit' });
  if (r.status !== 0) failed.push('drift.mjs');
}
if (failed.length) {
  console.log(`\nProtocol changed: ${failed.join(', ')} failed. The Rust core must change in the same PR as the web client.`);
  process.exit(1);
}
console.log(`\n${gens.length} generators ${check ? 'match the committed vectors' : 'ran'}`);
