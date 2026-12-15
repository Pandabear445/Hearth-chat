// Session rules every native client must follow, against the real server (run by interop.mjs after the messages):
//   - an account from before Argon2id and before the post-quantum key (PBKDF2 keys, an envelope with no ML-KEM seed),
//     with two-factor on: sign-in refused without a code (need_2fa), and with one it is upgraded in place (POST
//     /me/password, keepSessions) and gets its post-quantum key (ensurePqKey's password branch: the seed put into the
//     envelope, the key published), then signs in with Argon2id and the same keys
//   - signing out leaves nothing behind (headless: no rows, no secret but the database key)
//   - step-up (POST /me/keys/wrapped) is refused without a code and accepted with a fresh one, keys from the password
//   - two-factor turned on (with the password) on a new account: need_2fa without a code, accepted with one
//   - the realtime connection comes back after the server drops it (Socket.IO reconnect) and reloads what it missed
//     (/bootstrap again, as app.js does on every connect), and stops for good when the session is signed out from
//     another device (DELETE /me/sessions/:id: session:revoked 'revoked'), as public/js/conn.js does
import { check, newPassword, sleep, startClient } from './lib.mjs';
import { clientCommand } from './clients.mjs';

export async function sessionChecks({ srv, clients }) {
  // The clients run side by side (their own accounts and networks).
  await Promise.all(clients.map((kind, i) => one(srv, kind, 21 + i)));
}

async function one(srv, kind, n) {
  {
    const [cmd, cargs, cwd] = clientCommand(kind);
    const ip = `198.18.${n}.1`;
    const c = startClient(kind, cmd, [...cargs, '--server', srv.base, '--forwarded-for', ip], { cwd });
    try {
      console.log(`\n[${kind}] sessions`);
      // An account from before Argon2id and the post-quantum key, with two-factor on: made with PBKDF2 keys and a
      // seedless envelope, then marked as the old format in the database.
      const legacy = `old${kind}`;
      const lpw = newPassword();
      const made = await c.call('register_legacy', { username: legacy, password: lpw, twoFactor: true });
      srv.sql("UPDATE users SET kdf = 'pbkdf2', kdf_salt = NULL WHERE id = ?", made.userId);
      const pqOf = () => srv.sql('SELECT pq_public_key FROM users WHERE id = ?', made.userId)[0].pq_public_key;
      check(!pqOf(), `${kind}: the old account has no post-quantum key yet`);
      const need = await c.call('login', { username: legacy, password: lpw }, { allowFail: true });
      check(!need.ok && need.code === 'need_2fa', `${kind}: sign-in without the code: need_2fa`);
      const li = await c.call('login', { username: legacy, password: lpw, totp: 'auto', timeoutMs: 120000 });
      check(li.kdf === 'pbkdf2' && li.upgraded, `${kind}: PBKDF2 account signs in with the code and upgrades`);
      const after = srv.sql('SELECT kdf, kdf_salt FROM users WHERE id = ?', made.userId)[0];
      check(after.kdf === 'argon2id' && !!after.kdf_salt, `${kind}: the server now has it as Argon2id`);
      const pq = pqOf();
      check(!!pq, `${kind}: and the seedless account got its post-quantum key at sign-in`);
      const lo = await c.call('logout');
      if (kind === 'headless') {
        check(lo.rowsLeft === 0 && lo.secretsLeft.length === 0, `${kind}: signing out wipes the database and the secure store`);
      }
      const li2 = await c.call('login', { username: legacy, password: lpw, totp: 'auto' });
      check(li2.kdf === 'argon2id' && !li2.upgraded, `${kind}: and it signs in with Argon2id afterwards, same keys`);
      check(pqOf() === pq, `${kind}: the post-quantum key came out of the envelope (not made again)`);

      // Step-up, keys from the typed password.
      const noCode = await c.call('step_up', { password: lpw }, { allowFail: true });
      check(!noCode.ok && noCode.code === 'need_2fa', `${kind}: step-up without a code: need_2fa`);
      const su = await c.call('step_up', { password: lpw, totp: 'auto' });
      check(su.opened && su.ticket, `${kind}: step-up with a fresh code opens the account's envelope (and gets a ticket)`);

      // Two-factor turned on, on a new account.
      {
        const u = `tf${kind}`;
        const pw = newPassword();
        await c.call('logout');
        await c.call('register', { username: u, password: pw });
        const tf = await c.call('enable_2fa', { password: pw });
        check(!!tf.secret && tf.backupCodes === 10, `${kind}: two-factor on`);
        await c.call('logout');
        const n2 = await c.call('login', { username: u, password: pw }, { allowFail: true });
        check(!n2.ok && n2.code === 'need_2fa', `${kind}: then sign-in without the code: need_2fa`);
        await c.call('login', { username: u, password: pw, totp: 'auto' });
        check(true, `${kind}: sign-in with the code`);
        await c.call('logout');
        await c.call('login', { username: legacy, password: lpw, totp: 'auto' });
      }

      // Realtime: reconnect after a server-side drop (and reload what was missed), then a revoked session.
      await c.call('connect');
      const before = await c.call('wait_connects', { count: 1 });
      // Changed with no event (straight in the database): only a /bootstrap after the reconnect can show it.
      const newName = `Renamed ${kind}`;
      if (kind === 'headless') {
        const was = await c.call('db_user', { userId: made.userId });
        check(was.displayName && was.displayName !== newName, `${kind}: stored display name before (${was.displayName})`);
      }
      srv.sql("UPDATE users SET profile = json_set(profile, '$.displayName', ?) WHERE id = ?", newName, made.userId);
      // A flood makes the server drop the connection ('flood' then disconnect): the rules say come back.
      await c.call('flood', { count: 400 }, { allowFail: true });
      const back = await c.call('wait_connects', { count: before.connects + 1, timeoutMs: 30000 });
      check(back.connects > before.connects, `${kind}: comes back by itself after the server dropped it (${back.drops.join(', ')})`);
      if (kind === 'headless') {
        let got;
        for (let i = 0; i < 50; i++) {
          got = await c.call('db_user', { userId: made.userId });
          if (got.displayName === newName) break;
          await sleep(200);
        }
        check(got.displayName === newName, `${kind}: and reloads what it missed (/bootstrap after the reconnect)`);
      }
      // Signed out from another device (a second sign-in revokes this session through the API): session:revoked
      // with reason 'revoked', and no reconnect.
      const rv = await c.call('revoke_from_elsewhere', { username: legacy, password: lpw, totp: 'auto' });
      check(rv.revoked >= 1, `${kind}: another device revokes this session`);
      const out = await c.call('wait_signed_out', { timeoutMs: 30000 });
      check(out.reason === 'revoked', `${kind}: a session revoked elsewhere signs this device out (${out.reason})`);
    } finally {
      await c.quit();
    }
  }
}
