// Admin sign-ins from a new address and lockouts are flagged, and a locked-out admin can be recovered from the console.
process.env.NODE_ENV = 'test';
process.env.TRUST_PROXY = '1';
require('./harness')('s36', async (t, assert) => {
  const sec = require('../../dist/admin/security');
  const secret = 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP';
  const admin = await t.db.adminUser.create({ data: { email: 'root@example.test', name: 'Root', role: 'SUPER_ADMIN', passwordHash: sec.hashPassword('admin-test-pass'), mfaSecret: secret } });
  const login = (ip, password = 'admin-test-pass') => fetch(t.base + '/admin/login', { method: 'POST', headers: { 'content-type': 'application/json', 'x-forwarded-for': ip }, body: JSON.stringify({ email: admin.email, password, code: sec.totp(secret) }) }).then((r) => r.status);
  const count = (action) => t.db.adminAudit.count({ where: { adminId: admin.id, action } });
  assert((await login('10.0.0.1')) < 300);
  assert.strictEqual(await count('UNUSUAL_LOGIN'), 0, 'the first ever sign-in is not unusual');
  assert((await login('10.0.0.1')) < 300);
  assert.strictEqual(await count('UNUSUAL_LOGIN'), 0);
  assert((await login('10.9.9.9')) < 300);
  assert.strictEqual(await count('UNUSUAL_LOGIN'), 1);
  assert((await login('10.9.9.9')) < 300);
  assert.strictEqual(await count('UNUSUAL_LOGIN'), 1, 'the same new address is flagged once');
  for (let i = 0; i < 5; i++) assert.strictEqual(await login('10.0.0.1', 'wrong'), 401);
  assert.strictEqual(await count('ACCOUNT_LOCKED'), 1);
  assert.strictEqual(await login('10.0.0.1'), 403);
  const out = require('child_process').execFileSync('node', ['scripts/admin.js', 'reset-admin', admin.email], { env: { ...process.env, DATABASE_URL: (await t.db.$queryRaw`select current_database() as d`).map((r) => { const u = new URL(process.env.TEST_DATABASE_URL); u.pathname = '/' + r.d; return u.toString(); })[0] } }).toString();
  assert(out.includes('Password (shown once):'));
  const after = await t.db.adminUser.findUnique({ where: { id: admin.id } });
  assert(after.lockedUntil === null && after.mfaSecret !== secret && after.passwordHash !== admin.passwordHash);
  assert.strictEqual(await count('ACCOUNT_RECOVERED'), 1);
});
