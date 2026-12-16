// Receipt numbers: prefix, number of digits and the next number can be set; the next number only goes up.
require('./harness')('s31', async (t, assert) => {
  const { ok, fails } = t;
  await ok('PATCH', '/business/me', { invoicePrefix: 'R-', invoiceDigits: 4 });
  await ok('POST', '/shifts/open', { openingCash: 100 });
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, sku: 'T1' });
  await ok('POST', '/purchases', { supplierId: (await ok('POST', '/suppliers', { name: 'Mills' })).id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 10, unitCost: 60, salesPrice: 100 }] });
  const sell = async () => {
    const order = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: 1 }] });
    const sale = await ok('POST', `/orders/${order.id}/checkout`, { payments: [{ method: 'CASH', amount: 100 }] });
    return sale.invoiceNumber;
  };
  assert.strictEqual(await sell(), 'R-0001');
  await fails(400, 'PATCH', '/business/me', { invoiceDigits: 2 });
  await fails(400, 'PATCH', '/business/me', { nextInvoiceNumber: 1 });
  await ok('PATCH', '/business/me', { nextInvoiceNumber: 500 });
  assert.strictEqual(await sell(), 'R-0500');
  await ok('PATCH', '/business/me', { invoiceDigits: 6 });
  assert.strictEqual(await sell(), 'R-000501');
});
