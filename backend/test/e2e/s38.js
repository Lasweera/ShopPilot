// A Super Admin can export one shop's data with a reason; nobody else can, and no secrets leave.
process.env.NODE_ENV = 'test';
require('./harness')('s38', async (t, assert) => {
  const sec = require('../../dist/admin/security');
  const secret = 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP';
  const signIn = async (role) => {
    const email = role.toLowerCase() + '@example.test';
    await t.db.adminUser.create({ data: { email, name: role, role, passwordHash: sec.hashPassword('admin-test-pass'), mfaSecret: secret } });
    t.token = undefined;
    return (await t.ok('POST', '/admin/login', { email, password: 'admin-test-pass', code: sec.totp(secret) })).token;
  };
  await t.ok('POST', '/items', { name: 'Ceylon tea', basePrice: 450 });
  const other = await t.db.business.create({ data: { name: 'Someone else' } });
  await t.db.item.create({ data: { name: 'Not theirs', basePrice: 1, businessId: other.id } });
  const path = `/admin/businesses/${t.me.id}/export`;
  const why = { reason: 'Owner asked by email' };
  const exported = () => t.db.adminAudit.count({ where: { action: 'BUSINESS_DATA_EXPORT' } });

  t.token = undefined;
  await t.fails(401, 'POST', path, why);
  t.token = t.owner;
  await t.fails(401, 'POST', path, why);
  for (const role of ['SUPPORT', 'FINANCE']) {
    t.token = await signIn(role);
    await t.fails(401, 'POST', path, why);
  }
  assert.strictEqual(await exported(), 0);

  t.token = await signIn('SUPER_ADMIN');
  await t.fails(400, 'POST', path, {});
  await t.fails(400, 'POST', '/admin/businesses/not-an-id/export', why);
  await t.fails(404, 'POST', '/admin/businesses/00000000-0000-4000-8000-000000000000/export', why);
  const data = await t.ok('POST', path, why);
  assert.strictEqual(data.business.id, t.me.id);
  assert.deepStrictEqual(data.items.map((i) => i.name), ['Ceylon tea']);
  assert.strictEqual(data.staff.length, 2);
  const text = JSON.stringify(data);
  for (const word of ['"password"', 'mfaSecret', 'refreshHash', 'keyHash', 'Not theirs']) assert(!text.includes(word), word);
  const row = await t.db.adminAudit.findFirst({ where: { action: 'BUSINESS_DATA_EXPORT' } });
  assert.strictEqual(row.target, t.me.id);
  assert.strictEqual(row.detail, why.reason);
  assert.strictEqual(await exported(), 1);
});
