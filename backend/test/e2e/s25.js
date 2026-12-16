process.env.NODE_ENV = 'test';
process.env.LICENSE_ENFORCEMENT = 'on';
const { generateKeyPairSync } = require('crypto');
process.env.LICENSE_PRIVATE_KEY = Buffer.from(generateKeyPairSync('ed25519').privateKey.export({ type: 'pkcs8', format: 'pem' })).toString('base64');
require('./harness')('s25', async (t, assert) => {
  const { ok, fails } = t;
  const sec = require('../../dist/admin/security');

  // ---- owner two-step sign-in ----
  const start = await ok('POST', '/auth/mfa/setup');
  assert(/^[A-Z2-7]{32}$/.test(start.secret) && start.url.startsWith('otpauth://totp/ShopPilot:'));
  await fails(400, 'POST', '/auth/mfa/enable', { code: '000000' });
  // Until it is switched on, signing in works as before.
  await ok('POST', '/auth/login', { email: 'o@example.test', password: 'testpass123' });
  await ok('POST', '/auth/mfa/enable', { code: sec.totp(start.secret) });
  assert.strictEqual((await ok('GET', '/auth/me')).mfaEnabled, true);
  t.token = undefined;
  let r = await t.call('POST', '/auth/login', { email: 'o@example.test', password: 'testpass123' });
  assert.deepStrictEqual([r.status, r.body.code], [401, 'MFA_REQUIRED']);
  r = await t.call('POST', '/auth/login', { email: 'o@example.test', password: 'testpass123', code: '123456' });
  assert.deepStrictEqual([r.status, r.body.code], [401, 'MFA_REQUIRED']);
  r = await t.call('POST', '/auth/login', { email: 'o@example.test', password: 'wrong-password', code: sec.totp(start.secret) });
  assert.strictEqual(r.status, 401);
  r = await t.call('POST', '/auth/login', { email: 'o@example.test', password: 'testpass123', code: sec.totp(start.secret) });
  assert(r.status < 300, JSON.stringify(r.body));
  assert.strictEqual(r.body.user.mfaEnabled, true);
  t.token = r.body.accessToken;
  // Turning it off needs the password and a code.
  await fails(401, 'POST', '/auth/mfa/disable', { password: 'nope', code: sec.totp(start.secret) });
  await fails(400, 'POST', '/auth/mfa/disable', { password: 'testpass123', code: '000000' });
  await ok('POST', '/auth/mfa/disable', { password: 'testpass123', code: sec.totp(start.secret) });
  t.token = undefined;
  assert((await t.call('POST', '/auth/login', { email: 'o@example.test', password: 'testpass123' })).status < 300);

  // ---- support requests, from a shop whose licence is not live ----
  t.token = t.owner;
  const blocked = await t.call('GET', '/items');
  assert.strictEqual(blocked.body.code, 'LICENSE_REQUIRED');
  const req = await ok('POST', '/support', { category: 'PAYMENT', message: 'I paid but nothing happened' });
  await fails(400, 'POST', '/support', { category: 'NONSENSE', message: 'x' });
  await fails(400, 'POST', '/support', { category: 'OTHER', message: '' });

  const mk = async (email, role) => {
    const secret = sec.newTotpSecret();
    await t.db.adminUser.create({ data: { email, name: role, role, passwordHash: sec.hashPassword('Correct-horse-1'), mfaSecret: secret } });
    const l = await t.call('POST', '/admin/login', { email, password: 'Correct-horse-1', code: sec.totp(secret) });
    return l.body.token;
  };
  const boss = await mk('boss@example.test', 'SUPER_ADMIN');
  const support = await mk('help@example.test', 'SUPPORT');
  const money = await mk('money@example.test', 'FINANCE');

  t.token = support;
  const list = await ok('GET', '/admin/support?status=OPEN');
  assert.deepStrictEqual([list.length, list[0].business, list[0].category], [1, 'T', 'PAYMENT']);
  await ok('POST', `/admin/support/${req.id}`, { status: 'IN_PROGRESS', note: 'Checking the bank' });
  await ok('POST', `/admin/support/${req.id}`, { status: 'CLOSED' });
  assert.strictEqual((await ok('GET', '/admin/support?status=CLOSED'))[0].note, 'Checking the bank');
  await fails(400, 'POST', `/admin/support/${req.id}`, { status: 'WHATEVER' });
  t.token = money;
  await fails(401, 'GET', '/admin/support');
  t.token = t.owner;
  await fails(401, 'GET', '/admin/support');

  // ---- refunds ----
  t.token = boss;
  await ok('PUT', '/admin/plans', { code: 'plan-a', name: 'P', amount: 1000, maxDevices: 2, maxUsers: 5, maxBranches: 1 });
  t.token = t.owner;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  const order = (await ok('POST', '/license/orders', { planCode: 'plan-a' })).order;
  await ok('POST', `/license/orders/${order.id}/payment`, { transferDate: new Date().toISOString(), amount: 1000, bankReference: 'B1' });
  t.token = money;
  const sub = (await ok('GET', '/admin/payments?status=SUBMITTED'))[0];
  await ok('POST', `/admin/payments/${sub.id}/approve`);
  await fails(400, 'POST', `/admin/orders/${order.id}/refund`, { amount: 1500, reason: 'too much' });
  const one = await ok('POST', `/admin/orders/${order.id}/refund`, { amount: 400, reason: 'Customer closed the shop', reference: 'BANK-R1' });
  assert.strictEqual(one.left, 600);
  await fails(400, 'POST', `/admin/orders/${order.id}/refund`, { amount: 700, reason: 'again' });
  const lic = (await ok('GET', '/admin/licenses'))[0];
  const refunds = await ok('GET', `/admin/licenses/${lic.id}/refunds`);
  assert.deepStrictEqual([refunds.length, refunds[0].amount, refunds[0].reference], [1, 400, 'BANK-R1']);
  t.token = support;
  await fails(401, 'POST', `/admin/orders/${order.id}/refund`, { amount: 1, reason: 'x' });

  // ---- exporting customer data is for the top role and is logged ----
  t.token = money;
  await fails(401, 'GET', '/admin/export/businesses');
  t.token = boss;
  const rows = await ok('GET', '/admin/export/businesses');
  assert.deepStrictEqual([rows.length, rows[0].email], [1, 'o@example.test']);
  const actions = (await ok('GET', '/admin/audit')).map((a) => a.action);
  for (const a of ['CUSTOMER_DATA_EXPORT', 'REFUND_RECORDED', 'SUPPORT_CLOSED']) assert(actions.includes(a), a);
});
