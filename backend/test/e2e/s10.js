require('./harness')('s10', async (t, assert) => {
  const { ok, fails } = t;
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100 });
  await ok('POST', '/purchases', { supplierId: (await ok('POST', '/suppliers', { name: 'Stocker' })).id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 50, unitCost: 60, salesPrice: 100 }] });

  // Import: added, matched again, bad rows rejected by validation.
  let r = await ok('POST', '/customers/import', { rows: [{ name: 'Kamal', phone: '0771', creditLimit: 150, creditDays: 30 }, { name: 'Nimal' }] });
  assert.deepStrictEqual([r.created, r.updated, r.errors], [2, 0, []]);
  r = await ok('POST', '/customers/import', { rows: [{ name: 'Kamal Perera', phone: '0771' }, { name: 'nimal', note: 'x' }] });
  assert.deepStrictEqual([r.created, r.updated], [0, 2]);
  await fails(400, 'POST', '/customers/import', { rows: [{ name: '' }] });
  r = await ok('POST', '/suppliers/import', { rows: [{ name: 'Mills', termDays: 14 }, { name: 'mills', phone: '011' }] });
  assert.deepStrictEqual([r.created, r.updated], [1, 1]);

  const kamal = (await ok('GET', '/customers')).find((c) => c.phone === '0771');
  assert.strictEqual(Number(kamal.creditLimit), 150);

  t.token = t.cashier;
  await fails(403, 'PATCH', `/customers/${kamal.id}`, { creditLimit: 9999 });
  await fails(403, 'POST', '/customers/import', { rows: [{ name: 'Z' }] });
  await ok('PATCH', `/customers/${kamal.id}`, { note: 'ok' });

  await ok('POST', '/shifts/open', { openingCash: 0 });
  const sell = async (qty, extra = {}) => {
    const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: qty }], customerId: kamal.id });
    return [o, await t.call('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CREDIT', amount: qty * 100 }], ...extra })];
  };
  t.token = t.owner; await ok('PATCH', '/business/me', { cashierCanSellOnCredit: true }); t.token = t.cashier;
  let [, res] = await sell(1);
  assert(res.status < 300, JSON.stringify(res.body));
  let order;
  [order, res] = await sell(1); // 200 owed would pass the limit of 150
  assert.strictEqual(res.status, 403);
  assert.strictEqual(res.body.approvalType, 'CREDIT_SALE');
  assert(/over the limit/.test(res.body.message), res.body.message);

  t.token = t.owner;
  [, res] = await sell(1); // a manager or owner may go over
  assert(res.status < 300, JSON.stringify(res.body));

  // Due dates: nothing overdue until the days have passed; repayments settle the oldest first.
  let c = await ok('GET', `/customers/${kamal.id}`);
  assert.strictEqual(c.overdue, 0);
  assert(c.dueDate);
  const sales = await t.db.sale.findMany({ orderBy: { createdAt: 'asc' } });
  await t.db.sale.update({ where: { id: sales[0].id }, data: { createdAt: new Date(Date.now() - 40 * 86400000) } });
  assert.strictEqual((await ok('GET', `/customers/${kamal.id}`)).overdue, 100);
  await ok('POST', `/customers/${kamal.id}/payments`, { amount: 60, method: 'CASH', clientRef: 'a' });
  assert.strictEqual((await ok('GET', `/customers/${kamal.id}`)).overdue, 40);

  const mills = (await ok('GET', '/suppliers')).find((s) => s.name === 'mills');
  await ok('POST', '/purchases', { supplierId: mills.id, invoiceDate: new Date(Date.now() - 20 * 86400000).toISOString(), items: [{ itemId: tea.id, batchNumber: 'B', quantity: 2, unitCost: 50, salesPrice: 100 }] });
  assert.strictEqual((await ok('GET', `/purchasing/suppliers/${mills.id}`)).overdue, 100);
  await ok('POST', `/purchasing/suppliers/${mills.id}/payments`, { amount: 30, method: 'CASH', clientRef: 's' });
  assert.deepStrictEqual(await ok('GET', '/purchasing/overdue'), { [mills.id]: 70 });
});
