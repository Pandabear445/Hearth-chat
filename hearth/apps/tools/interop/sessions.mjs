// Session rules every native client must follow, against the real server (run by interop.mjs after the messages):
//   - a PBKDF2 account (from before Argon2id) signs in and is upgraded in place (POST /me/password, keepSessions)
//   - two-factor: turned on with a code, sign-in refused without one (need_2fa) and accepted with one, step-up
//     (POST /me/keys/wrapped) refused without a code and accepted with a fresh one
//   - the realtime connection comes back after the server drops it (Socket.IO reconnect), and stops for good when the
//     session is signed out elsewhere (session:revoked), as public/js/conn.js does
import { check, newPassword, startClient } from './lib.mjs';
import { clientCommand } from './clients.mjs';

export async function sessionChecks({ srv, clients }) {
  // The clients run side by side (their own accounts and networks): the revoked-session check waits for the server's
  // once-a-minute sweep, so this way it is waited for once.
  await Promise.all(clients.map((kind, i) => one(srv, kind, 21 + i)));
}

async function one(srv, kind, n) {
  {
    const [cmd, cargs, cwd] = clientCommand(kind);
    const ip = `198.18.${n}.1`;
    const c = startClient(kind, cmd, [...cargs, '--server', srv.base, '--forwarded-for', ip], { cwd });
    try {
      console.log(`\n[${kind}] sessions`);
      // An account from before Argon2id: made with PBKDF2 keys, then marked as the old format in the database.
      const legacy = `old${kind}`;
      const lpw = newPassword();
      const made = await c.call('register_legacy', { username: legacy, password: lpw });
      srv.sql("UPDATE users SET kdf = 'pbkdf2', kdf_salt = NULL WHERE id = ?", made.userId);
      const li = await c.call('login', { username: legacy, password: lpw }, { timeoutMs: 120000 });
      check(li.kdf === 'pbkdf2' && li.upgraded, `${kind}: PBKDF2 account signs in and upgrades`);
      const after = srv.sql('SELECT kdf, kdf_salt FROM users WHERE id = ?', made.userId)[0];
      check(after.kdf === 'argon2id' && !!after.kdf_salt, `${kind}: the server now has it as Argon2id`);
      await c.call('logout');
      const li2 = await c.call('login', { username: legacy, password: lpw });
      check(li2.kdf === 'argon2id' && !li2.upgraded, `${kind}: and it signs in with Argon2id afterwards, same keys`);

      // Two-factor and step-up.
      const tf = await c.call('enable_2fa');
      check(!!tf.secret && tf.backupCodes === 10, `${kind}: two-factor on`);
      const noCode = await c.call('step_up', { password: lpw }, { allowFail: true });
      check(!noCode.ok && noCode.code === 'need_2fa', `${kind}: step-up without a code: need_2fa`);
      const su = await c.call('step_up', { password: lpw, totp: 'auto' });
      check(su.opened && su.ticket, `${kind}: step-up with a fresh code opens the account's envelope (and gets a ticket)`);
      await c.call('logout');
      const need = await c.call('login', { username: legacy, password: lpw }, { allowFail: true });
      check(!need.ok && need.code === 'need_2fa', `${kind}: sign-in without the code: need_2fa`);
      await c.call('login', { username: legacy, password: lpw, totp: 'auto' });
      check(true, `${kind}: sign-in with the code`);

      // Realtime: reconnect after a server-side drop, then a revoked session.
      await c.call('connect');
      const sid = srv.sql('SELECT id FROM users WHERE username = ?', legacy)[0].id;
      // A flood makes the server drop the connection ('flood' then disconnect): the rules say come back.
      const before = await c.call('wait_connects', { count: 1 });
      await c.call('flood', { count: 400 }, { allowFail: true });
      const back = await c.call('wait_connects', { count: before.connects + 1, timeoutMs: 30000 });
      check(back.connects > before.connects, `${kind}: comes back by itself after the server dropped it (${back.drops.join(', ')})`);
      // Signed out from another device: session:revoked, and no reconnect.
      srv.sql("UPDATE sessions SET revoked_at = ?, revoke_reason = 'signed_out' WHERE user_id = ?", Date.now(), sid);
      const out = await c.call('wait_signed_out', { timeoutMs: 90000 });
      check(['signed_out', 'expired', 'unauthorized'].includes(out.reason), `${kind}: a revoked session signs this device out (${out.reason})`);
    } finally {
      await c.quit();
    }
  }
}
