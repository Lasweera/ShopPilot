require('./harness')('s9', async (t, assert) => {
  const { ok, fails } = t;
  await ok('PATCH', '/business/me', { currencySymbol: 'Rs', invoicePrefix: 'A-' });
  const group = await ok('POST', '/customer-groups', { name: 'Trade', discountPercent: 5 });
  const cust = await ok('POST', '/customers', { name: 'Kamal', groupId: group.id });
  const sup = await ok('POST', '/suppliers', { name: 'Mills' });
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, sku: 'T1' });
  const green = await ok('POST', '/items', { name: 'Tea green', basePrice: 120, parentId: tea.id, variantName: 'Green' });
  const po = await ok('POST', '/purchasing/orders', { supplierId: sup.id, ordered: true, lines: [{ itemId: tea.id, quantity: 10, unitCost: 60 }] });
  await ok('POST', '/purchases', { supplierId: sup.id, purchaseOrderId: po.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 10, unitCost: 60, salesPrice: 100 }] });
  await ok('POST', `/purchasing/suppliers/${sup.id}/payments`, { amount: 100, method: 'CASH', clientRef: 'p1' });
  const inv = (await ok('GET', '/inventory'))[0];
  await ok('POST', '/purchasing/returns', { supplierId: sup.id, reason: 'bad', clientRef: 'r1', lines: [{ inventoryId: inv.id, quantity: 1 }] });
  await ok('POST', '/shifts/open', { openingCash: 500 });
  const order = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: 2 }], customerId: cust.id });
  await ok('POST', `/orders/${order.id}/checkout`, { payments: [{ method: 'CASH', amount: 100 }, { method: 'CREDIT', amount: 90 }] });
  const lines = await ok('GET', `/returns/order/${order.id}`);
  await ok('POST', '/returns', { orderId: order.id, clientRef: 'ret1', reason: 'x', refundMethod: 'CASH', lines: [{ orderItemId: lines.lines[0].orderItemId, quantity: 1, restock: true }] });
  await ok('POST', `/customers/${cust.id}/payments`, { amount: 10, method: 'CASH', clientRef: 'cp1' });
  await ok('POST', '/expenses', { amount: 30, category: 'Rent', paymentMethod: 'CASH', date: new Date().toISOString(), clientRef: 'e1' });
  const shop = await ok('POST', '/branches', { name: 'Kandy' });
  await ok('POST', '/transfers', { toBranchId: shop.id, clientRef: 'tr1', lines: [{ inventoryId: inv.id, quantity: 1 }] });

  const file = await ok('GET', '/business/export');
  await fails(409, 'POST', '/business/restore', file);
  t.token = t.cashier;
  await fails(403, 'POST', '/business/restore', file);
  t.token = undefined;
  t.token = (await ok('POST', '/auth/register', { businessName: 'New', name: 'Owner two', email: 'n@example.test', password: 'testpass123' })).accessToken;
  await fails(400, 'POST', '/business/restore', { hello: 1 });
  // a row pointing at another shop's product is refused, and nothing is kept
  const bad = JSON.parse(JSON.stringify(file));
  bad.inventory[0].itemId = 'not-in-the-file';
  await fails(400, 'POST', '/business/restore', bad);
  assert.strictEqual((await ok('GET', '/items')).length, 0);

  const done = await ok('POST', '/business/restore', file);
  assert.deepStrictEqual([done.products, done.sales, done.customers, done.staff.length], [2, 1, 1, 1]);
  const again = await ok('GET', '/business/export');
  const size = (d) => Object.fromEntries(Object.entries(d).filter(([, v]) => Array.isArray(v)).map(([k, v]) => [k, v.length]));
  const before = size(file), after = size(again);
  after.audit -= 1; // the restore itself
  assert.deepStrictEqual(after, before);
  assert.strictEqual(again.business.currencySymbol, 'Rs');
  const items = await ok('GET', '/items');
  const t2 = items.find((i) => i.name === 'Tea'), g2 = items.find((i) => i.name === 'Tea green');
  assert(g2.parentId === t2.id && t2.id !== tea.id);
  const sum = (rows) => rows.reduce((n, r) => n + Number(r.stock), 0);
  assert.strictEqual(sum(again.inventory), sum(file.inventory));
  const bal = await ok('GET', '/reports/balances');
  t.token = t.owner;
  assert.deepStrictEqual(bal.receivableTotal, (await ok('GET', '/reports/balances')).receivableTotal);
  // restored staff sign in with the new password
  t.token = undefined;
  await ok('POST', '/auth/login', { email: done.staff[0].email, password: done.staff[0].password });
  assert.strictEqual(green.parentId, tea.id);
});
