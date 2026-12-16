process.env.NODE_ENV = 'test';
require('./harness')('s26', async (t, assert) => {
  const { ok, fails } = t;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });

  // ---- setup extras ----
  const me = await ok('GET', '/business/me');
  assert.deepStrictEqual([me.shopCategory, me.timezone, me.locale], [null, 'Asia/Colombo', 'en']);
  await ok('PATCH', '/business/me', { shopCategory: 'CLOTHING', timezone: 'Asia/Kolkata', locale: 'si' });
  const after = await ok('GET', '/business/me');
  assert.deepStrictEqual([after.shopCategory, after.timezone, after.locale], ['CLOTHING', 'Asia/Kolkata', 'si']);
  await fails(400, 'PATCH', '/business/me', { shopCategory: 'SPACESHIPS' });
  await fails(400, 'PATCH', '/business/me', { timezone: 'not a zone!' });

  // ---- sample products ----
  const added = await ok('POST', '/business/sample-data');
  assert.strictEqual(added.added, 6);
  await fails(400, 'POST', '/business/sample-data');
  const items = await ok('GET', '/items');
  assert(items.every((i) => i.isSample && /^Sample: /.test(i.name)));
  assert(items.some((i) => i.name === 'Sample: T-shirt'), 'the shop category picks the samples');
  // A real product is untouched, and a sold sample is archived, not deleted.
  const real = await ok('POST', '/items', { name: 'My real product', basePrice: 10 });
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const tshirt = items.find((i) => i.name === 'Sample: T-shirt');
  const o = await ok('POST', '/orders', { items: [{ itemId: tshirt.id, quantity: 1 }] });
  await ok('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CASH', amount: 1800 }] });
  const gone = await ok('DELETE', '/business/sample-data');
  assert.deepStrictEqual(gone, { removed: 5, archived: 1 });
  const left = await ok('GET', '/items');
  assert.deepStrictEqual(left.map((i) => i.name), ['My real product']);
  assert.strictEqual(await t.db.inventory.count({ where: { item: { isSample: true, archivedAt: null } } }), 0);
  t.token = t.cashier;
  await fails(403, 'POST', '/business/sample-data');
  t.token = t.owner;

  // ---- the read-only accountant ----
  const invited = await ok('POST', '/staff/invite', { name: 'Anna Accounts', email: 'anna@example.test', role: 'ACCOUNTANT' });
  assert(invited.temporaryPassword);
  t.token = undefined;
  const login = await ok('POST', '/auth/login', { email: 'anna@example.test', password: invited.temporaryPassword });
  assert.strictEqual(login.user.role, 'ACCOUNTANT');
  t.token = login.accessToken;
  // Can look at the money records...
  for (const p of ['/reports/sales-summary', '/reports/balances', '/expenses', '/customers', '/suppliers', '/shifts', '/orders', '/items', '/inventory', '/business/me']) {
    const r = await t.call('GET', p);
    assert(r.status < 300, p + ' ' + JSON.stringify(r.body));
  }
  // ...but cannot change a thing, anywhere.
  for (const [m, p, b] of [
    ['POST', '/items', { name: 'x', basePrice: 1 }],
    ['POST', '/orders', { items: [] }],
    ['POST', '/expenses', { amount: 1, category: 'x', paymentMethod: 'CASH', date: new Date().toISOString(), clientRef: 'z' }],
    ['POST', '/customers', { name: 'x' }],
    ['POST', '/shifts/open', { openingCash: 1 }],
    ['PATCH', '/business/me', { name: 'Hacked' }],
    ['POST', '/stock/adjust', { inventoryId: real.id, type: 'LOSS', quantity: 1, reason: 'x' }],
    ['POST', '/returns', {}],
  ]) {
    const r = await t.call(m, p, b);
    assert.strictEqual(r.status, 403, `${m} ${p} -> ${r.status}`);
  }
  // And not at what is private to owners and managers.
  for (const p of ['/business/export', '/staff', '/audit']) {
    const r = await t.call('GET', p);
    assert.strictEqual(r.status, 403, `${p} -> ${r.status}`);
  }
});
