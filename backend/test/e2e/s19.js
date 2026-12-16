process.env.NODE_ENV = 'test';
require('./harness')('s19', async (t, assert) => {
  const { ok, fails } = t;
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, costPrice: 60 });
  const sup = await ok('POST', '/suppliers', { name: 'Mills' });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 50, unitCost: 55, salesPrice: 100 }] });
  await ok('POST', '/shifts/open', { openingCash: 100 });
  const sell = async (qty) => {
    const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: qty }] });
    await ok('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CASH', amount: qty * 100 }] });
  };

  // ---- the usual items ----
  assert.deepStrictEqual(await ok('GET', '/items/usual'), []);
  for (const q of [2, 2, 2, 5]) await sell(q);
  const usual = await ok('GET', '/items/usual');
  assert.deepStrictEqual([usual.length, usual[0].name, usual[0].times, usual[0].usualQuantity], [1, 'Tea', 4, 2]);

  // ---- the product card ----
  const card = await ok('GET', `/items/${tea.id}/card`);
  assert.deepStrictEqual([card.price, card.stock, card.sold7, card.cost, card.margin], [100, 39, 11, 55, 45]);
  assert.strictEqual(card.lastPurchase.supplier, 'Mills');
  assert.deepStrictEqual(card.suppliers, ['Mills']);
  assert.strictEqual(card.batches.length, 1);
  // A cashier sees price and stock, never cost or suppliers.
  t.token = t.cashier;
  const plain = await ok('GET', `/items/${tea.id}/card`);
  assert.strictEqual(plain.price, 100);
  for (const k of ['cost', 'margin', 'lastPurchase', 'suppliers']) assert(!(k in plain), k);
  await ok('GET', '/items/usual');
  // Another business's product is not there.
  const other = (await ok('POST', '/auth/register', { businessName: 'O', name: 'O', email: 'o2@example.test', password: 'testpass123' })).accessToken;
  t.token = other;
  await fails(404, 'GET', `/items/${tea.id}/card`);

  // ---- start of day ----
  t.token = t.cashier;
  let start = await ok('GET', '/helpers/start-of-day?tzOffset=0');
  assert.strictEqual(start.checks.find((c) => c.key === 'shift').state, 'attention');
  assert(!start.checks.some((c) => c.key === 'approvals'), 'cashiers do not see manager checks');
  await ok('POST', '/shifts/open', { openingCash: 20 });
  start = await ok('GET', '/helpers/start-of-day?tzOffset=0');
  assert.strictEqual(start.checks.find((c) => c.key === 'shift').state, 'ok');
  await fails(403, 'POST', '/helpers/checklist', { text: 'Sweep the floor', phase: 'OPEN' });

  t.token = t.owner;
  start = await ok('GET', '/helpers/start-of-day?tzOffset=0');
  for (const k of ['shifts', 'approvals', 'low', 'expiry', 'negative', 'orders']) assert(start.checks.some((c) => c.key === k), k);
  const line = await ok('POST', '/helpers/checklist', { text: 'Switch on the fridge', phase: 'OPEN' });
  await fails(400, 'POST', '/helpers/checklist', { text: 'x', phase: 'NOW' });
  t.token = t.cashier;
  assert.deepStrictEqual((await ok('GET', '/helpers/start-of-day')).custom.map((c) => c.text), ['Switch on the fridge']);
  t.token = t.owner;
  await ok('DELETE', `/helpers/checklist/${line.id}`);
  assert.deepStrictEqual((await ok('GET', '/helpers/start-of-day')).custom, []);

  // ---- why the drawer is over or short ----
  t.token = t.cashier;
  await fails(400, 'POST', '/shifts/close', { countedCash: 5 });
  await fails(400, 'POST', '/shifts/close', { countedCash: 5, varianceReason: 'NONSENSE' });
  await fails(400, 'POST', '/shifts/close', { countedCash: 5, varianceReason: 'OTHER' });
  const closed = (await ok('POST', '/shifts/close', { countedCash: 5, varianceReason: 'CHANGE_ERROR' })).shift;
  assert.strictEqual(closed.countedCash, 5);
  const history = await ok('GET', '/shifts');
  assert.strictEqual(history.find((s) => s.id === closed.id).varianceReason, 'CHANGE_ERROR');

  // A drawer that matches needs no reason.
  t.token = t.owner;
  const mine = (await ok('GET', '/shifts/current')).shift;
  const done = await ok('POST', '/shifts/close', { countedCash: mine.expectedCash });
  assert.strictEqual(done.shift.countedCash, mine.expectedCash);
  assert.strictEqual((await ok('GET', '/shifts')).find((s) => s.id === done.shift.id).varianceReason, null);
  // A card total that is off needs one too.
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: 1 }] });
  await ok('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CARD', amount: 100 }] });
  await fails(400, 'POST', '/shifts/close', { countedCash: 0, countedCard: 90 });
  await ok('POST', '/shifts/close', { countedCash: 0, countedCard: 90, varianceReason: 'BANK_DELAY' });
});
