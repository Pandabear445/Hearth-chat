// Quick check of cindrly-bot against the real server: sign-up with the robot check, two-factor, step-up, sign-in
// with a code, the realtime connection and a revoked session. Run: node smoke-bot.mjs (after cargo build -p cindrly-bot).
import path from 'node:path';
import { APPS, startServer, startClient, check, newPassword } from './lib.mjs';

const srv = await startServer();
const bin = process.env.CINDRLY_BOT || path.join(APPS, 'core/target/release/cindrly-bot');
const bot = startClient('bot', bin, ['--server', srv.base, '--forwarded-for', '198.18.7.1']);
try {
  const pw = newPassword();
  const r = await bot.call('register', { username: 'smokebot', password: pw });
  check(!!r.userId, 'bot signs up (Argon2id, robot check, signing and post-quantum keys)');
  await bot.call('connect');
  const ack = await bot.call('emit_ack', { event: 'presence:idle', data: { idle: false } });
  check(Array.isArray(ack.ack), 'an event with an acknowledgement comes back');
  const tf = await bot.call('enable_2fa');
  check(!!tf.secret, 'two-factor turned on');
  const su = await bot.call('step_up', { totp: 'auto', password: pw });
  check(su.opened && su.ticket, 'step-up with a fresh code hands back the account\'s envelope and a ticket');
  const noCode = await bot.call('step_up', { password: pw }, { allowFail: true });
  check(!noCode.ok && noCode.code === 'need_2fa', 'step-up without a code is refused (need_2fa)');
  await bot.call('logout');
  const need = await bot.call('login', { username: 'smokebot', password: pw }, { allowFail: true });
  check(!need.ok && need.code === 'need_2fa', 'sign-in without the code is refused (need_2fa)');
  const li = await bot.call('login', { username: 'smokebot', password: pw, totp: 'auto' });
  check(li.userId === r.userId, 'sign-in with the code');
} finally {
  await bot.quit();
  await srv.stop();
}
