process.env.LICENSE_ENFORCEMENT = 'on';
// A throwaway signing key for the test server.
const { generateKeyPairSync } = require('crypto');
process.env.LICENSE_PRIVATE_KEY = Buffer.from(generateKeyPairSync('ed25519').privateKey.export({ type: 'pkcs8', format: 'pem' })).toString('base64');
process.env.NODE_ENV = 'test';

require('./harness')('s14', async (t, assert) => {
  const { ok, fails } = t;
  const sec = require('../../dist/admin/security');
  const keys = require('../../dist/license/keys');
  const mk = async (email, role) => {
    const secret = sec.newTotpSecret();
    await t.db.adminUser.create({ data: { email, name: role, role, passwordHash: sec.hashPassword('Correct-horse-1'), mfaSecret: secret } });
    return secret;
  };
  const secrets = { boss: await mk('boss@example.test', 'SUPER_ADMIN'), money: await mk('money@example.test', 'FINANCE') };
  const login = async (email, secret, password = 'Correct-horse-1', code = sec.totp(secret)) =>
    t.call('POST', '/admin/login', { email, password, code });
  const asAdmin = async (who) => {
    const r = await login(`${who}@example.test`, secrets[who]);
    assert.strictEqual(r.status < 300, true, JSON.stringify(r.body));
    return r.body.token;
  };

  // Admin sign-in needs the password and a live code.
  assert.strictEqual((await login('boss@example.test', secrets.boss, 'wrong')).status, 401);
  assert.strictEqual((await login('boss@example.test', secrets.boss, 'Correct-horse-1', '000000')).status, 401);
  assert.strictEqual((await login('nobody@example.test', secrets.boss)).status, 401);
  const boss = await asAdmin('boss');
  const money = await asAdmin('money');

  // The two sign-ins never cross.
  const owner = t.owner;
  t.token = owner;
  await fails(401, 'GET', '/admin/dashboard');
  t.token = boss;
  await fails(401, 'GET', '/items');
  t.token = money;
  await fails(401, 'PUT', '/admin/plans', { code: 'x1', name: 'X', amount: 1, maxDevices: 1, maxUsers: 1, maxBranches: 1 });
  t.token = boss;
  await ok('PUT', '/admin/plans', { code: 'standard', name: 'Standard', amount: 25000, maxDevices: 1, maxUsers: 3, maxBranches: 1 });

  // Locked until licensed, but the order screens stay open.
  t.token = owner;
  const blocked = await t.call('GET', '/items');
  assert.deepStrictEqual([blocked.status, blocked.body.code], [403, 'LICENSE_REQUIRED']);
  await ok('GET', '/business/me');
  let s = await ok('GET', '/license/status');
  assert.deepStrictEqual([s.required, s.state, s.license], [true, 'NONE', null]);
  assert.strictEqual((await ok('GET', '/license/plans')).length, 1);

  t.token = t.cashier;
  await fails(403, 'POST', '/license/orders', { planCode: 'standard' });
  t.token = owner;
  s = await ok('POST', '/license/orders', { planCode: 'standard' });
  const order = s.order;
  assert(/^SP-[A-Z2-9]{8}$/.test(order.reference), order.reference);
  assert.strictEqual(order.amount, 25000);

  // A wrong amount is rejected by the admin; the customer can send it again.
  const pay = (amount, ref) => ok('POST', `/license/orders/${order.id}/payment`, { transferDate: new Date().toISOString(), amount, bankReference: ref });
  s = await pay(20000, 'BANK-1');
  assert.strictEqual(s.state, 'PAYMENT_SUBMITTED');
  t.token = money;
  let queue = await ok('GET', '/admin/payments?status=SUBMITTED');
  assert.strictEqual(queue.length, 1);
  await fails(400, 'POST', `/admin/payments/${queue[0].id}/approve`);
  await fails(400, 'POST', `/admin/payments/${queue[0].id}/reject`, {});
  await ok('POST', `/admin/payments/${queue[0].id}/reject`, { reason: 'Short by 5000' });
  t.token = owner;
  s = await ok('GET', '/license/status');
  assert.deepStrictEqual([s.state, s.order.lastSubmission.reason], ['REJECTED', 'Short by 5000']);
  await pay(25000, 'BANK-2');

  // Approval makes one licence, and repeating it makes no more.
  t.token = money;
  queue = await ok('GET', '/admin/payments?status=SUBMITTED');
  const first = await ok('POST', `/admin/payments/${queue[0].id}/approve`);
  const again = await ok('POST', `/admin/payments/${queue[0].id}/approve`);
  assert.deepStrictEqual([first.repeated, again.repeated, again.licenseId], [false, true, first.licenseId]);
  assert.strictEqual(await t.db.license.count(), 1);

  // The business now has a signed key that only it can use.
  t.token = owner;
  s = await ok('GET', '/license/status');
  assert.strictEqual(s.state, 'ACTIVE');
  const claims = keys.readLicense(s.license.key);
  assert.deepStrictEqual([claims.biz, claims.plan, claims.dev], [t.me.id, 'standard', 1]);
  assert.strictEqual(keys.readLicense(s.license.key.slice(0, -3) + 'AAA'), null);
  assert.strictEqual(keys.readLicense(s.license.key.replace(/\.[^.]+\./, (m) => '.' + Buffer.from(JSON.stringify({ ...claims, plan: 'big' })).toString('base64url') + '.')), null);
  await ok('GET', '/items');
  await ok('POST', '/license/activate', { key: s.license.key });
  await fails(400, 'POST', '/license/activate', { key: 'SP1.abc.def' });

  // Another shop can't use it.
  const other = (await ok('POST', '/auth/register', { businessName: 'Other', name: 'Two', email: 'two@example.test', password: 'testpass123' })).accessToken;
  const mine = t.token;
  t.token = other;
  await fails(400, 'POST', '/license/activate', { key: s.license.key });
  // The same bank reference can't approve a second licence.
  await ok('POST', '/license/orders', { planCode: 'standard' });
  const o2 = (await ok('GET', '/license/status')).order;
  await ok('POST', `/license/orders/${o2.id}/payment`, { transferDate: new Date().toISOString(), amount: 25000, bankReference: 'BANK-2' });
  t.token = money;
  const dup = (await ok('GET', '/admin/payments?status=SUBMITTED'))[0];
  assert.strictEqual(dup.duplicateReference, true);
  await fails(409, 'POST', `/admin/payments/${dup.id}/approve`);

  // Suspending needs the top role and a reason, and stops the shop at once.
  await fails(401, 'POST', `/admin/licenses/${first.licenseId}/suspend`, { reason: 'x' });
  t.token = boss;
  await fails(400, 'POST', `/admin/licenses/${first.licenseId}/suspend`, {});
  await ok('POST', `/admin/licenses/${first.licenseId}/suspend`, { reason: 'Chargeback dispute' });
  t.token = mine;
  const locked = await t.call('GET', '/items');
  assert.deepStrictEqual([locked.status, locked.body.code], [403, 'LICENSE_SUSPENDED']);
  s = await ok('GET', '/license/status');
  assert.deepStrictEqual([s.state, s.license.key], ['SUSPENDED', null]);
  await fails(403, 'POST', '/license/activate', { key: keys.signLicense(claims) });
  t.token = boss;
  await ok('POST', `/admin/licenses/${first.licenseId}/reactivate`, { reason: 'Resolved' });
  t.token = mine;
  await ok('GET', '/items');

  // One device allowed: a second is turned away until the first is released.
  const withDevice = async (id) => {
    const r = await fetch(t.base + '/items', { headers: { authorization: 'Bearer ' + mine, 'x-device-id': id, 'x-device-name': id } });
    return r.status;
  };
  assert.strictEqual(await withDevice('till-1'), 200);
  assert.strictEqual(await withDevice('till-2'), 403);
  await ok('POST', '/license/devices/till-1/release');
  assert.strictEqual(await withDevice('till-2'), 200);

  // Everything above left a trail.
  t.token = money;
  const actions = (await ok('GET', '/admin/audit')).map((a) => a.action);
  for (const a of ['LOGIN', 'LOGIN_FAILED', 'PAYMENT_APPROVED', 'PAYMENT_REJECTED']) assert(actions.includes(a), a);
  t.token = boss;
  const trail = (await ok('GET', '/admin/audit')).map((a) => a.action);
  assert(trail.includes('LICENSE_SUSPENDED') && trail.includes('LICENSE_ACTIVE'), trail.join());
  const detail = await ok('GET', `/admin/licenses/${first.licenseId}`);
  assert.deepStrictEqual(detail.events.map((e) => e.type).sort(), ['ISSUED', 'REACTIVATED', 'SUSPENDED']);
});
