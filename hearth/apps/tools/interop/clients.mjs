// How to start each native client: [command, args, cwd]. Override with CINDRLY_BOT / CINDRLY_HEADLESS.
import path from 'node:path';
import { APPS } from './lib.mjs';

export function clientCommand(kind) {
  if (kind === 'bot') return [process.env.CINDRLY_BOT || path.join(APPS, 'core/target/release/cindrly-bot'), [], APPS];
  if (kind === 'headless') {
    // An AOT-compiled headless client if one was built (tools/headless/build.sh), else `dart run`.
    if (process.env.CINDRLY_HEADLESS) return [process.env.CINDRLY_HEADLESS, [], path.join(APPS, 'tools/headless')];
    return ['dart', ['run', 'bin/headless.dart'], path.join(APPS, 'tools/headless')];
  }
  throw new Error(`unknown client ${kind}`);
}
