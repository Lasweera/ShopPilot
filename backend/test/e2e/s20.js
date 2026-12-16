process.env.NODE_ENV = 'test';
require('./harness')('s20', async (t, assert) => {
  const { ok } = t;
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100 });
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 10, unitCost: 60, salesPrice: 100 }] });
  const cust = await ok('POST', '/customers', { name: 'Kamal' });
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: 3 }], customerId: cust.id });
  await ok('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CASH', amount: 300 }] });

  let recent = await ok('GET', '/returns/recent');
  assert.strictEqual(recent.length, 1);
  const r = recent[0];
  assert.deepStrictEqual([r.orderId, r.total, r.refunded, r.hasCustomer, r.itemCount, r.customerName], [o.id, 300, 0, true, 1, 'Kamal']);
  assert(/Tea/.test(r.words));
  assert.strictEqual(r.lines[0].returned, 0);

  // A return taken with no connection arrives later, and sent twice it is applied once.
  const body = { orderId: o.id, clientRef: 'offline-1', reason: 'Changed mind', refundMethod: 'CASH', lines: [{ orderItemId: r.lines[0].orderItemId, quantity: 1, restock: true }] };
  await ok('POST', '/returns', body);
  await ok('POST', '/returns', body);
  recent = await ok('GET', '/returns/recent');
  assert.deepStrictEqual([recent[0].refunded, recent[0].lines[0].returned], [100, 1]);
  assert.strictEqual(Number((await t.db.inventory.findFirst()).stock), 8);

  // Cashiers can fetch them too, but not another business's.
  t.token = t.cashier;
  assert.strictEqual((await ok('GET', '/returns/recent')).length, 1);
  const other = (await ok('POST', '/auth/register', { businessName: 'O', name: 'O', email: 'o9@example.test', password: 'testpass123' })).accessToken;
  t.token = other;
  assert.deepStrictEqual(await ok('GET', '/returns/recent'), []);
});
