// LISTS's web side of the app flow (M4 spec §7.3): once the app says it joined "Flow" and sent a friend request,
// the server must have the app's account as a member of Flow and a pending request to the web user.
import { check } from '../lib.mjs';

const waitLine = async (lines, prefix, ms = 15 * 60 * 1000) => {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    const l = lines.find((x) => x.includes(prefix));
    if (l) return l;
    if (lines.some((x) => /^FLOW done:|Some tests failed/.test(x))) return null;
    await new Promise((r) => setTimeout(r, 500));
  }
  return null;
};

// The checks run while the app is still going: the promise is marked handled here so an early failure doesn't end
// node before app-flow.mjs awaits it (it still rejects there).
export function run(ctx) {
  const p = checks(ctx);
  p.catch(() => {});
  return p;
}

async function checks({ srv, lines }) {
  const join = await waitLine(lines, 'FLOW join:');
  if (!join || join.includes('skipped')) return;
  const serverId = join.split(': ').pop().trim();
  const user = (lines.find((l) => l.includes('FLOW sign up:')) || '').split(': ').pop().trim();
  const [flow] = srv.sql('SELECT name FROM servers WHERE id = ?', serverId);
  check(flow && flow.name === 'Flow', `the app joined the web user's server (${serverId})`);
  const member = srv.sql(
    'SELECT 1 FROM members m JOIN users u ON u.id = m.user_id WHERE m.server_id = ? AND u.username = ?',
    serverId,
    user,
  );
  check(member.length === 1, `the server lists ${user} as a member of Flow`);

  if (!(await waitLine(lines, 'FLOW friend request:'))) return;
  const req = srv.sql(
    `SELECT f.status FROM friendships f JOIN users a ON a.id = f.requester_id JOIN users b ON b.id = f.addressee_id
     WHERE a.username = ? AND b.username = 'webuser'`,
    user,
  );
  check(req.length === 1 && req[0].status === 'pending', `${user} has a pending friend request to webuser`);
}
