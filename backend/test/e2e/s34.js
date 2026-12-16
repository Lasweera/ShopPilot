// Own payment types, single Advanced features, product attributes and a tax rate that starts on a date.
require('./harness')('s34', async (t, assert) => {
  const { ok, fails } = t;
  let me = await ok('PATCH', '/business/me', { paymentTypes: ['Cheque', 'LankaQR'], features: ['transfers'], dateFormat: 'DMY', numberFormat: 'COMMA', taxRate: 10, taxInclusive: false });
  assert.deepStrictEqual([me.paymentTypes, me.features, me.dateFormat, me.numberFormat], [['Cheque', 'LankaQR'], ['transfers'], 'DMY', 'COMMA']);
  await fails(400, 'PATCH', '/business/me', { features: ['everything'] });
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, sku: 'T1', attributes: { Origin: ' Kandy ', Empty: '' } });
  assert.deepStrictEqual(tea.attributes, { Origin: 'Kandy' });
  await ok('POST', '/purchases', { supplierId: (await ok('POST', '/suppliers', { name: 'Mills' })).id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 10, unitCost: 60, salesPrice: 100 }] });
  await ok('POST', '/shifts/open', { openingCash: 100 });
  const sell = async (amount, extra = {}) => {
    const order = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: 1 }] });
    return ok('POST', `/orders/${order.id}/checkout`, { payments: [{ method: 'OTHER', amount, ...extra }] });
  };
  let sale = await sell(110, { label: 'Cheque' });
  assert.strictEqual(sale.payments[0].label, 'Cheque');
  assert.strictEqual(Number(sale.total), 110);
  // not yet
  await ok('PATCH', '/business/me', { nextTaxRate: 20, nextTaxFrom: new Date(Date.now() + 86400000).toISOString() });
  assert.strictEqual(Number((await sell(110)).total), 110);
  // from its start date the new rate applies
  await ok('PATCH', '/business/me', { nextTaxFrom: new Date(Date.now() - 1000).toISOString() });
  assert.strictEqual(Number((await sell(120)).total), 120);
  me = await ok('PATCH', '/business/me', { nextTaxRate: null, nextTaxFrom: null });
  assert.strictEqual(me.nextTaxFrom, null);
});
