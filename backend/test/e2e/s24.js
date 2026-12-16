process.env.NODE_ENV = 'test';
require('./harness')('s24', async (t, assert) => {
  const { ok } = t;
  const a = await ok('POST', '/customers', { name: 'Offline Kamal', clientRef: 'cust-1' });
  const b = await ok('POST', '/customers', { name: 'Offline Kamal', clientRef: 'cust-1' });
  assert.strictEqual(a.id, b.id);
  assert.strictEqual(await t.db.customer.count(), 1);
  const c = await ok('POST', '/customers', { name: 'Another', clientRef: 'cust-2' });
  assert.notStrictEqual(a.id, c.id);
  // Without a reference every call makes a customer, as before.
  await ok('POST', '/customers', { name: 'Plain' });
  await ok('POST', '/customers', { name: 'Plain' });
  assert.strictEqual(await t.db.customer.count(), 4);
  // The same reference in another business is its own customer.
  const other = (await ok('POST', '/auth/register', { businessName: 'O', name: 'O', email: 'o7@example.test', password: 'testpass123' })).accessToken;
  t.token = other;
  const d = await ok('POST', '/customers', { name: 'Elsewhere', clientRef: 'cust-1' });
  assert.notStrictEqual(d.id, a.id);
});
