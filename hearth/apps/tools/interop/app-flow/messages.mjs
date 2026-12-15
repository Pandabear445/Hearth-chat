// MESSAGES's web side of the M4 flow test (hearth/docs/native-design/m4-ui-spec.md §7.3; the app side is
// apps/app/integration_test/steps/messages.dart). Started by app-flow.mjs before the app, with { srv, web, lines }:
// web is the web user (Playwright, signed in, owner of the server Flow), lines the app's output so far.
//
// In #general: waits for the app's message, answers it, then checks the app's reaction, edit and delete arrive in the
// web client. Ends quietly when the app says the step was skipped (no web side, or no key to write with) or when
// the app run ends first.
// The app's whole run (a cold Linux build, sign-up with the robot check, waiting for the server key) can take a long
// time, so the web side waits on the app's own lines and its end, not on a clock; the cap only stops a hung run.
const CAP_MS = 40 * 60 * 1000;
const ENDED = /FLOW done:|All tests passed|Some tests failed|\[E\]/;
const t0 = Date.now();
const log = (m) => console.log(`  messages (+${Math.round((Date.now() - t0) / 1000)} s): ${m}`);

// Resolves with the detail of the first `FLOW messages <stage>: <detail>` line (null when the app skipped the step),
// polling the app's output.
async function flow(lines, stage) {
  const end = Date.now() + CAP_MS;
  const want = `FLOW messages ${stage}: `;
  for (;;) {
    const hit = lines.find((l) => l.includes(want));
    if (hit) return hit.slice(hit.indexOf(want) + want.length).trim();
    const skipped = lines.find((l) => l.includes('FLOW messages: skipped'));
    if (skipped) return null;
    if (lines.some((l) => ENDED.test(l)) || Date.now() > end) throw new Error(`the app never reported "messages ${stage}"`);
    await new Promise((r) => setTimeout(r, 250));
  }
}

// A failure is held until the app run has ended, so the driver reports it after the app's own output (a rejection
// it hasn't awaited yet would end node at once).
export async function run({ web, lines }) {
  if (!web) return;
  try {
    await steps(web, lines);
  } catch (e) {
    const end = Date.now() + CAP_MS;
    while (!lines.some((l) => ENDED.test(l)) && Date.now() < end) {
      await new Promise((r) => setTimeout(r, 500));
    }
    throw new Error(`messages (web side): ${e.message}`);
  }
}

async function steps(web, lines) {
  const token = await flow(lines, 'send');
  if (token == null) {
    log('the app skipped its step');
    return;
  }
  await web.openChannel('general');
  const mine = web.message(`hello from the app ${token}`).first();
  await mine.waitFor({ timeout: 60000 });
  log('the web user read the app\'s message');

  await web.send(`web says hi ${token}`);
  const answer = web.message(`web says hi ${token}`).first();

  if ((await flow(lines, 'react')) == null) return;
  await answer.locator('.reaction[aria-label="👍 1"]').waitFor({ timeout: 60000 });
  log('the app\'s reaction arrived');

  if ((await flow(lines, 'edit')) == null) return;
  const edited = web.message(`edited by the app ${token}`).first();
  await edited.waitFor({ timeout: 60000 });
  await edited.locator('.edited').waitFor();
  log('the app\'s edit arrived');

  if ((await flow(lines, 'delete')) == null) return;
  await edited.waitFor({ state: 'detached', timeout: 60000 });
  log('the app\'s delete arrived');
}
