process.env.LICENSE_ENFORCEMENT = 'on';
const { generateKeyPairSync } = require('crypto');
process.env.LICENSE_PRIVATE_KEY = Buffer.from(generateKeyPairSync('ed25519').privateKey.export({ type: 'pkcs8', format: 'pem' })).toString('base64');
process.env.NODE_ENV = 'test';
// A pretend mail server that keeps what it is sent.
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
process.env.SMTP_HOST = 'localhost'; process.env.SMTP_PORT = '2526'; process.env.SMTP_USER = 'u'; process.env.SMTP_PASS = 'p'; process.env.SMTP_FROM = 'noreply@example.test';

smtp.listen(2526, () => require('./harness')('s15', async (t, assert) => {
  const { ok, fails } = t;
  const sec = require('../../dist/admin/security');
  const secret = sec.newTotpSecret();
  await t.db.adminUser.create({ data: { email: 'boss@example.test', name: 'Boss', role: 'SUPER_ADMIN', passwordHash: sec.hashPassword('Correct-horse-1'), mfaSecret: secret } });
  const admin = (await ok('POST', '/admin/login', { email: 'boss@example.test', password: 'Correct-horse-1', code: sec.totp(secret) })).token;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  const owner = t.owner;
  await new Promise((r) => setTimeout(r, 500));
  const base = mails.length; // the sign-up mail of the test owner
  t.token = admin;
  await ok('PUT', '/admin/plans', { code: 'small', name: 'Small', amount: 100, maxDevices: 3, maxUsers: 3, maxBranches: 2 });
  t.token = owner;
  const order = (await ok('POST', '/license/orders', { planCode: 'small' })).order;
  const send = (amount, ref) => ok('POST', `/license/orders/${order.id}/payment`, { transferDate: new Date().toISOString(), amount, bankReference: ref });
  await send(100, 'R1');
  t.token = admin;
  let sub = (await ok('GET', '/admin/payments?status=SUBMITTED'))[0];
  await ok('POST', `/admin/payments/${sub.id}/reject`, { reason: 'Slip unreadable' });
  assert.strictEqual(mails.length, base + 1);
  assert(/Slip unreadable/.test(mails[base]) && /order SP-/.test(mails[base]), mails[base]);
  assert(/^To: o@example.test/m.test(mails[base]), mails[base]);

  t.token = owner;
  await send(100, 'R2');
  t.token = admin;
  sub = (await ok('GET', '/admin/payments?status=SUBMITTED'))[0];
  await ok('POST', `/admin/payments/${sub.id}/approve`);
  await ok('POST', `/admin/payments/${sub.id}/approve`); // repeating sends nothing more
  assert.strictEqual(mails.length, base + 2);
  assert(/is now active/.test(mails[base + 1]) && /R2/.test(mails[base + 1]) && /LKR 100.00/.test(mails[base + 1]), mails[base + 1]);
  // The key itself is never emailed.
  assert(!/SP1\./.test(mails[base + 1]));

  // Three users allowed (owner, the test cashier, one more); a fourth is refused until someone is deactivated.
  t.token = owner;
  const invite = (n) => t.call('POST', '/staff/invite', { name: n, email: `${n}@example.test`, role: 'CASHIER' });
  let r = await invite('anna');
  assert(r.status < 300, JSON.stringify(r.body));
  r = await invite('ben');
  assert.deepStrictEqual([r.status, r.body.code], [403, 'PLAN_LIMIT']);
  assert(/allows 3 user/.test(r.body.message), r.body.message);
  const anna = (await ok('GET', '/staff')).find((s) => s.email === 'anna@example.test');
  await ok('PATCH', `/staff/${anna.id}/deactivate`);
  assert((await invite('ben')).status < 300);
  // Restoring anna would make three.
  const back = await t.call('PATCH', `/staff/${anna.id}/activate`);
  assert.strictEqual(back.body.code, 'PLAN_LIMIT', JSON.stringify(back.body));

  // The main shop counts as a branch: two allowed means one extra.
  assert((await t.call('POST', '/branches', { name: 'Kandy' })).status < 300);
  r = await t.call('POST', '/branches', { name: 'Galle' });
  assert.deepStrictEqual([r.status, r.body.code], [403, 'PLAN_LIMIT']);
  smtp.close();
}));
