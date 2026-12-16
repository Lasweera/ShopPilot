process.env.NODE_ENV = 'test';
require('./harness')('s30', async (t, assert) => {
  const { ok, fails } = t;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100 });
  const day = 86400000;
  const at = (d) => new Date(Date.now() + d * day).toISOString();
  const buy = (supplierId, batch, cost, extra = {}) => ok('POST', '/purchases', { supplierId, invoiceNumber: `INV-${batch}`, items: [{ itemId: tea.id, batchNumber: batch, quantity: 1, unitCost: cost, salesPrice: 100 }], ...extra });

  const mills = await ok('POST', '/suppliers', { name: 'Mills' });
  const cash = await ok('POST', '/suppliers', { name: 'Cash and carry', termDays: 30 });

  // Mills has no usual terms: only invoices given a pay-by date are tracked.
  await buy(mills.id, 'A', 100, { dueDate: at(-3) });
  await buy(mills.id, 'B', 200, { dueDate: at(3) });
  await buy(mills.id, 'C', 300, { dueDate: at(30) });
  await buy(mills.id, 'D', 50);
  await buy(cash.id, 'E', 400);
  await fails(400, 'POST', '/purchases', { supplierId: mills.id, dueDate: 'tomorrow', items: [] });

  let p = await ok('GET', '/purchasing/payables');
  assert.deepStrictEqual(p.items.map((i) => [i.supplierName, i.invoice, i.status, i.open]), [
    ['Mills', 'INV-A', 'OVERDUE', 100],
    ['Mills', 'INV-B', 'DUE_SOON', 200],
    ['Mills', 'INV-C', 'LATER', 300],
    ['Cash and carry', 'INV-E', 'LATER', 400],
  ]);
  assert.strictEqual(p.overdue, 100);
  assert.strictEqual(p.dueSoon, 200);
  assert.deepStrictEqual(await ok('GET', '/purchasing/overdue'), { [mills.id]: 100 });

  // A part payment settles the oldest invoice first, then eats into the next.
  await ok('POST', `/purchasing/suppliers/${mills.id}/payments`, { amount: 150, method: 'CASH', clientRef: 'pay-1' });
  p = await ok('GET', '/purchasing/payables');
  const mine = p.items.filter((i) => i.supplierName === 'Mills');
  // 100 settles INV-A, and the other 50 goes against INV-B. INV-D has no pay-by date and no terms, so it is never listed.
  assert.deepStrictEqual(mine.map((i) => [i.invoice, i.status, i.open]), [['INV-B', 'DUE_SOON', 150], ['INV-C', 'LATER', 300]]);
  assert.strictEqual(p.overdue, 0);
  assert.deepStrictEqual(await ok('GET', '/purchasing/overdue'), {});

  // The supplier's own page lists what is still open.
  const acct = await ok('GET', `/purchasing/suppliers/${mills.id}`);
  assert.deepStrictEqual(acct.openInvoices.map((i) => i.label), ['INV-B', 'INV-C']);

  // The morning checklist flags it for managers.
  const sod = await ok('GET', '/helpers/start-of-day');
  const chk = sod.checks.find((c) => c.key === 'payables');
  assert.strictEqual(chk.state, 'attention');
  assert.strictEqual(chk.go, 'suppliers');
  assert.match(chk.detail, /due this week/);

  // Another shop sees none of it.
  t.token = (await ok('POST', '/auth/register', { businessName: 'O', name: 'O', email: 'o30@example.test', password: 'testpass123' })).accessToken;
  assert.deepStrictEqual((await ok('GET', '/purchasing/payables')).items, []);
});
