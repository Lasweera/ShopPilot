require('./harness')('s12', async (t, assert) => {
  const { ok, fails } = t;
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100 });
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 3, unitCost: 60, salesPrice: 100 }] });
  const cust = await ok('POST', '/customers', { name: 'Kamal' });
  t.token = t.cashier;
  await ok('POST', '/shifts/open', { openingCash: 100 });
  const line = { itemId: tea.id, quantity: 2 };
  // Same price rules as a sale.
  await fails(403, 'POST', '/special-orders', { clientRef: 'x', customerId: cust.id, lines: [{ ...line, unitPrice: 50 }] });
  await fails(400, 'POST', '/special-orders', { clientRef: 'x', customerId: cust.id, lines: [line], deposit: { amount: 500, method: 'CASH' } });
  const body = { clientRef: 'a', customerId: cust.id, lines: [line, ], deposit: { amount: 50, method: 'CASH' } };
  const o = await ok('POST', '/special-orders', body);
  assert.strictEqual((await ok('POST', '/special-orders', body)).id, o.id);
  assert.deepStrictEqual([o.number, o.total, o.deposit, o.due, o.status], [1, 200, 50, 150, 'OPEN']);
  assert.deepStrictEqual(await ok('GET', '/special-orders/reserved'), { [tea.id]: 2 });
  await ok('POST', `/special-orders/${o.id}/deposit`, { amount: 30, method: 'CARD', clientRef: 'd1' });
  await ok('POST', `/special-orders/${o.id}/deposit`, { amount: 30, method: 'CARD', clientRef: 'd1' });
  await fails(400, 'POST', `/special-orders/${o.id}/deposit`, { amount: 121, method: 'CASH', clientRef: 'd2' });
  await ok('POST', `/special-orders/${o.id}/status`, { status: 'READY' });
  let shift = (await ok('GET', '/shifts/current')).shift;
  assert.deepStrictEqual([shift.expectedCash, shift.deposits, shift.tenders.CARD.expected], [150, 50, 30]);

  // A second order that can't be filled leaves nothing behind.
  const big = await ok('POST', '/special-orders', { clientRef: 'b', customerId: cust.id, lines: [{ itemId: tea.id, quantity: 10 }], deposit: { amount: 10, method: 'CASH' } });
  await fails(400, 'POST', `/special-orders/${big.id}/collect`, { clientRef: 'cb', method: 'CASH' });
  assert.strictEqual(await t.db.order.count({ where: { status: 'OPEN' } }), 0);

  await fails(400, 'POST', `/special-orders/${o.id}/collect`, { clientRef: 'c' });
  const done = await ok('POST', `/special-orders/${o.id}/collect`, { clientRef: 'c', method: 'CASH' });
  assert.deepStrictEqual([done.status, done.due], ['COLLECTED', 0]);
  await ok('POST', `/special-orders/${o.id}/collect`, { clientRef: 'c', method: 'CASH' });
  assert.strictEqual(await t.db.sale.count(), 1);
  const sale = await t.db.sale.findFirst({ include: { payments: true } });
  assert.deepStrictEqual(sale.payments.map((p) => [p.method, Number(p.amount)]).sort(), [['CASH', 120], ['DEPOSIT', 80]]);
  assert.strictEqual(Number((await t.db.inventory.findFirst()).stock), 1);
  shift = (await ok('GET', '/shifts/current')).shift;
  assert.strictEqual(shift.expectedCash, 100 + 50 + 10 + 120);

  // Cancelling gives the deposit back, with the usual leave for refunds.
  await t.db.business.updateMany({ data: { cashierCanRefund: false } });
  const res = await t.call('POST', `/special-orders/${big.id}/cancel`, { method: 'CASH' });
  assert.strictEqual(res.body.approvalType, 'REFUND');
  t.token = t.owner;
  const gone = await ok('POST', `/special-orders/${big.id}/cancel`, { method: 'CASH' });
  assert.deepStrictEqual([gone.status, gone.deposit], ['CANCELLED', 0]);
  assert.deepStrictEqual(await ok('GET', '/special-orders/reserved'), {});

  // The collected sale can be returned like any other, deposit part included.
  const orderId = (await t.db.sale.findFirst()).orderId;
  const r = await ok('GET', `/returns/order/${orderId}`);
  await ok('POST', '/returns', { orderId, clientRef: 'r', reason: 'x', refundMethod: 'CASH', lines: [{ orderItemId: r.lines[0].orderItemId, quantity: 2, restock: true }] });

  const file = await ok('GET', '/business/export');
  t.token = undefined;
  t.token = (await ok('POST', '/auth/register', { businessName: 'N', name: 'O2', email: 'n@example.test', password: 'testpass123' })).accessToken;
  await ok('POST', '/business/restore', file);
  assert.strictEqual((await ok('GET', '/special-orders')).length, 2);
});
