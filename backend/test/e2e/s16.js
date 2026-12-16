// Sign-in security: Argon2id, refresh tokens, sessions, codes, lock-out.
const net = require('net');
const mails = [];
const smtp = net.createServer((sock) => {
  let data = false, buf = '', cur = '';
  sock.write('220 test ESMTP\r\n');
  sock.on('data', (chunk) => {
    buf += chunk.toString();
    let i;
    while ((i = buf.indexOf('\r\n')) >= 0) {
      const line = buf.slice(0, i); buf = buf.slice(i + 2);
      if (data) { if (line === '.') { data = false; mails.push(cur.replace(/=\n/g, '').replace(/=([0-9A-F]{2})/g, (m, h) => String.fromCharCode(parseInt(h, 16)))); cur = ''; sock.write('250 ok\r\n'); } else cur += line + '\n'; continue; }
      const cmd = line.slice(0, 4).toUpperCase();
      if (cmd === 'EHLO') sock.write('250-test\r\n250 AUTH PLAIN\r\n');
      else if (cmd === 'AUTH') sock.write('235 ok\r\n');
      else if (cmd === 'DATA') { data = true; sock.write('354 go\r\n'); }
      else if (cmd === 'QUIT') { sock.write('221 bye\r\n'); sock.end(); }
      else sock.write('250 ok\r\n');
    }
  });
});
process.env.SMTP_HOST = 'localhost'; process.env.SMTP_PORT = '2527'; process.env.SMTP_USER = 'u'; process.env.SMTP_PASS = 'p'; process.env.SMTP_FROM = 'noreply@example.test';
process.env.JWT_ACCESS_EXPIRES_IN = '2s'; process.env.NODE_ENV = 'test';

smtp.listen(2527, () => require('./harness')('s16', async (t, assert) => {
  const { ok, fails } = t;
  const codeIn = (mail) => /code is (\d{6})/.exec(mail)[1];
  const bcrypt = require('bcryptjs');
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  await sleep(500);
  const base = mails.length; // the test owner's own sign-up mail

  // Registering starts a session and emails a code; the account is not yet checked.
  const reg = await ok('POST', '/auth/register', { businessName: 'Sec', name: 'Sam', email: 'sam@example.test', password: 'first-password-1', deviceId: 'dev-1', deviceName: 'Phone' });
  assert(reg.refreshToken && reg.accessToken);
  assert.strictEqual(reg.user.emailVerified, false);
  await sleep(300);
  assert.strictEqual(mails.length, base + 1);
  const hash = (await t.db.user.findUnique({ where: { email: 'sam@example.test' } })).password;
  assert(hash.startsWith('argon2id$'), hash);

  // Until the address is checked, sensitive actions are refused.
  t.token = reg.accessToken;
  const refused = await t.call('GET', '/business/export');
  assert.deepStrictEqual([refused.status, refused.body.code], [403, 'EMAIL_NOT_VERIFIED']);
  await fails(400, 'POST', '/auth/verify-email', { code: '000000' });
  await ok('POST', '/auth/verify-email', { code: codeIn(mails[base]) });
  await fails(400, 'POST', '/auth/verify-email', { code: codeIn(mails[base]) }); // a code works once
  await ok('GET', '/business/export');
  assert.strictEqual((await ok('GET', '/auth/me')).emailVerified, true);

  // Access tokens are short; the refresh token swaps for a new pair and the old one stops working.
  await sleep(2500);
  await fails(401, 'GET', '/auth/me');
  const r1 = await ok('POST', '/auth/refresh', { refreshToken: reg.refreshToken });
  assert.notStrictEqual(r1.refreshToken, reg.refreshToken);
  t.token = r1.accessToken;
  await ok('GET', '/auth/me');
  // Replaying the used token is taken as theft: the whole session ends.
  await fails(401, 'POST', '/auth/refresh', { refreshToken: reg.refreshToken });
  await fails(401, 'POST', '/auth/refresh', { refreshToken: r1.refreshToken });
  await fails(401, 'GET', '/auth/me');
  await fails(401, 'POST', '/auth/refresh', { refreshToken: 'nonsense' });

  // A second device: sessions are listed, and ending one stops it at once.
  t.token = undefined;
  const a = await ok('POST', '/auth/login', { email: 'sam@example.test', password: 'first-password-1', deviceId: 'dev-1', deviceName: 'Phone' });
  const b = await ok('POST', '/auth/login', { email: 'sam@example.test', password: 'first-password-1', deviceId: 'dev-2', deviceName: 'Laptop' });
  t.token = a.accessToken;
  const list = await ok('GET', '/auth/sessions');
  assert.deepStrictEqual(list.map((s) => s.deviceName).sort(), ['Laptop', 'Phone']);
  assert.strictEqual(list.filter((s) => s.current).length, 1);
  const laptop = list.find((s) => s.deviceName === 'Laptop');
  await ok('DELETE', `/auth/sessions/${laptop.id}`);
  t.token = b.accessToken;
  await fails(401, 'GET', '/auth/me');
  await fails(401, 'POST', '/auth/refresh', { refreshToken: b.refreshToken });

  // Logging out ends this session; changing the password ends the others.
  t.token = a.accessToken;
  const c = await ok('POST', '/auth/login', { email: 'sam@example.test', password: 'first-password-1' });
  await ok('PATCH', '/auth/change-password', { currentPassword: 'first-password-1', newPassword: 'second-password-2' });
  await fails(401, 'POST', '/auth/refresh', { refreshToken: c.refreshToken });
  await ok('GET', '/auth/me');
  await ok('POST', '/auth/logout');
  await fails(401, 'GET', '/auth/me');

  // Forgot password: the answer never reveals whether the email is known.
  t.token = undefined;
  const before = mails.length;
  assert.deepStrictEqual(await ok('POST', '/auth/forgot-password', { email: 'nobody@example.test' }), { sent: true });
  await sleep(300);
  assert.strictEqual(mails.length, before);
  await ok('POST', '/auth/forgot-password', { email: 'sam@example.test' });
  await sleep(300);
  assert.strictEqual(mails.length, before + 1);
  const reset = codeIn(mails[before]);
  await fails(400, 'POST', '/auth/reset-password', { email: 'sam@example.test', code: reset === '123456' ? '654321' : '123456', newPassword: 'third-password-3' });
  await fails(400, 'POST', '/auth/reset-password', { email: 'sam@example.test', code: reset, newPassword: 'short' });
  await ok('POST', '/auth/reset-password', { email: 'sam@example.test', code: reset, newPassword: 'third-password-3' });
  await fails(400, 'POST', '/auth/reset-password', { email: 'sam@example.test', code: reset, newPassword: 'fourth-password-4' });
  await fails(401, 'POST', '/auth/login', { email: 'sam@example.test', password: 'second-password-2' });
  await ok('POST', '/auth/login', { email: 'sam@example.test', password: 'third-password-3' });

  // Too many wrong tries locks the account for a few minutes, and the right password waits too.
  for (let i = 0; i < 5; i++) await fails(401, 'POST', '/auth/login', { email: 'sam@example.test', password: 'wrong-' + i });
  await fails(403, 'POST', '/auth/login', { email: 'sam@example.test', password: 'third-password-3' });

  // An older bcrypt account signs in and is moved to Argon2id.
  await t.db.user.update({ where: { email: 'o@example.test' }, data: { password: await bcrypt.hash('testpass123', 4) } });
  await ok('POST', '/auth/login', { email: 'o@example.test', password: 'testpass123' });
  assert((await t.db.user.findUnique({ where: { email: 'o@example.test' } })).password.startsWith('argon2id$'));

  // A deactivated person is signed out at once.
  t.token = t.owner;
  const cash = await ok('POST', '/auth/login', { email: 'c@example.test', password: 'testpass123' });
  t.token = cash.accessToken;
  await ok('GET', '/auth/me');
  t.token = (await ok('POST', '/auth/login', { email: 'o@example.test', password: 'testpass123' })).accessToken;
  const cashier = (await ok('GET', '/staff')).find((s) => s.email === 'c@example.test');
  await ok('PATCH', `/staff/${cashier.id}/deactivate`);
  t.token = cash.accessToken;
  await fails(401, 'GET', '/auth/me');
  smtp.close();
}));
