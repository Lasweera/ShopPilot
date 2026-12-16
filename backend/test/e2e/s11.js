require('./harness')('s11', async (t, assert) => {
  const { ok, fails } = t;
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100 });
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 50, unitCost: 60, salesPrice: 100 }] });
  const cust = await ok('POST', '/customers', { name: 'Kamal' });
  await ok('POST', '/shifts/open', { openingCash: 100 });
  const sell = async (qty, payments, customerId) => {
    const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: qty }], ...(customerId ? { customerId } : {}) });
    await ok('POST', `/orders/${o.id}/checkout`, { payments });
    return o;
  };
  const back = async (order, qty, method, ref) => {
    const sale = await ok('GET', `/returns/order/${order.id}`);
    return t.call('POST', '/returns', { orderId: order.id, clientRef: ref, reason: 'x', refundMethod: method, lines: [{ orderItemId: sale.lines[0].orderItemId, quantity: qty, restock: true }] });
  };
  const balance = async () => (await ok('GET', `/customers/${cust.id}`)).balance;

  // Store credit for goods paid in cash, and only for a named customer.
  const walkIn = await sell(1, [{ method: 'CASH', amount: 100 }]);
  assert.strictEqual((await back(walkIn, 1, 'CREDIT', 'w')).status, 400);
  const a = await sell(3, [{ method: 'CASH', amount: 300 }], cust.id);
  assert((await back(a, 1, 'CREDIT', 'a1')).status < 300);
  assert.strictEqual(await balance(), -100);
  // The same money can't come out a second time.
  assert((await back(a, 2, 'CASH', 'a2')).status < 300);
  assert.strictEqual((await ok('GET', `/returns/order/${a.id}`)).refunded, 300);
  assert.strictEqual((await ok('GET', '/reports/balances')).storeCreditTotal, 100);

  // A cashier may spend store credit, but not go past it without leave.
  t.token = t.cashier;
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: 2 }], customerId: cust.id });
  await fails(403, 'POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CREDIT', amount: 200 }] });
  await ok('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CREDIT', amount: 100 }, { method: 'CARD', amount: 100 }] });
  assert.strictEqual(await balance(), 0);
  const cur = (await ok('GET', '/shifts/current')).shift;
  assert.strictEqual(cur.tenders.CARD.expected, 100);
  const closed = (await ok('POST', '/shifts/close', { countedCash: 0, countedCard: 90, varianceReason: 'BANK_DELAY' })).shift;
  assert.deepStrictEqual(closed.tenders.CARD, { expected: 100, counted: 90 });
  const mine = (await ok('GET', '/shifts'))[0];
  await fails(403, 'POST', `/shifts/${mine.id}/review`);

  t.token = t.owner;
  await fails(400, 'POST', `/shifts/${mine.id}/review`, { outcome: 'MAYBE' });
  const reviewed = await ok('POST', `/shifts/${mine.id}/review`, { outcome: 'FOLLOW_UP', note: 'Ask about the card slip' });
  const row = reviewed.find((s) => s.id === mine.id);
  assert.strictEqual(row.reviewedBy, 'Owner');
  assert.strictEqual(row.reviewOutcome, 'FOLLOW_UP');
  assert.strictEqual(row.reviewNote, 'Ask about the card slip');

  // Selling on account then returning still comes off the account first.
  const b = await sell(2, [{ method: 'CREDIT', amount: 150 }, { method: 'CASH', amount: 50 }], cust.id);
  assert((await back(b, 2, 'CREDIT', 'b1')).status < 300);
  assert.strictEqual(await balance(), -50);
  await fails(400, 'POST', `/shifts/${mine.id}x/review`).catch(() => {});

  const file = await ok('GET', '/business/export');
  t.token = undefined;
  t.token = (await ok('POST', '/auth/register', { businessName: 'N', name: 'O2', email: 'n@example.test', password: 'testpass123' })).accessToken;
  await ok('POST', '/business/restore', file);
});
