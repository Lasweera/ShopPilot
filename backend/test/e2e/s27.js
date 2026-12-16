process.env.NODE_ENV = 'test';
require('./harness')('s27', async (t, assert) => {
  const { ok, fails } = t;
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  const nails = await ok('POST', '/items', { name: 'Nails', basePrice: 10, costPrice: 6, units: [{ name: 'box', factor: 12, price: 100 }, { name: 'dozen', factor: 12 }] });
  assert.deepStrictEqual(nails.units.map((u) => u.name).sort(), ['box', 'dozen']);
  await fails(400, 'POST', '/items', { name: 'Bad', basePrice: 1, units: [{ name: 'box', factor: 2 }, { name: 'Box', factor: 3 }] });
  await fails(400, 'POST', '/items', { name: 'Bad', basePrice: 1, trackSerial: true, units: [{ name: 'box', factor: 2 }] });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: nails.id, batchNumber: 'A', quantity: 60, unitCost: 6, salesPrice: 10 }] });
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const box = nails.units.find((u) => u.name === 'box');
  const dozen = nails.units.find((u) => u.name === 'dozen');
  const stock = async () => Number((await t.db.inventory.aggregate({ _sum: { stock: true } }))._sum.stock);

  // Two boxes at the box price: 24 nails leave stock, money is 200, cost is 2 x 12 x 6.
  const o = await ok('POST', '/orders', { items: [{ itemId: nails.id, unitId: box.id, quantity: 2 }] });
  assert.strictEqual(o.total, 200);
  await ok('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CASH', amount: 200 }] });
  assert.strictEqual(await stock(), 36);
  let line = await t.db.orderItem.findFirst({ where: { orderId: o.id } });
  assert.deepStrictEqual([line.unitName, Number(line.unitFactor), Number(line.quantity), Number(line.unitCost)], ['box', 12, 2, 72]);

  // A unit with no price of its own is the base price times what it holds.
  const o2 = await ok('POST', '/orders', { items: [{ itemId: nails.id, unitId: dozen.id, quantity: 1 }, { itemId: nails.id, quantity: 3 }] });
  assert.strictEqual(o2.total, 120 + 30);
  await ok('POST', `/orders/${o2.id}/checkout`, { payments: [{ method: 'CASH', amount: 150 }] });
  assert.strictEqual(await stock(), 36 - 12 - 3);

  // Wrong unit, part of a box, and not enough stock are refused.
  await fails(400, 'POST', '/orders', { items: [{ itemId: nails.id, unitId: '00000000-0000-4000-8000-000000000000', quantity: 1 }] });
  await fails(400, 'POST', '/orders', { items: [{ itemId: nails.id, unitId: box.id, quantity: 1.5 }] });
  const big = await ok('POST', '/orders', { items: [{ itemId: nails.id, unitId: box.id, quantity: 5 }] });
  await fails(400, 'POST', `/orders/${big.id}/checkout`, { payments: [{ method: 'CASH', amount: 500 }] });
  assert.strictEqual(await stock(), 21);

  // A cashier cannot change the box price without leave, same as any price.
  t.token = t.cashier;
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const cheap = await t.call('POST', '/orders', { items: [{ itemId: nails.id, unitId: box.id, quantity: 1, unitPrice: 50 }] });
  assert.strictEqual(cheap.status, 403);
  t.token = t.owner;

  // Taking back one box puts 12 nails back, at 100.
  const view = await ok('GET', `/returns/order/${o.id}`);
  assert(/\(box\)/.test(view.lines[0].name), view.lines[0].name);
  await ok('POST', '/returns', { orderId: o.id, clientRef: 'r1', reason: 'x', refundMethod: 'CASH', lines: [{ orderItemId: view.lines[0].orderItemId, quantity: 1, restock: true }] });
  assert.strictEqual(await stock(), 33);
  assert.strictEqual((await ok('GET', `/returns/order/${o.id}`)).refunded, 100);

  // Editing the units keeps the sales as they were.
  await ok('PATCH', `/items/${nails.id}`, { units: [{ name: 'carton', factor: 100 }] });
  assert.deepStrictEqual((await ok('GET', `/items/${nails.id}`)).units.map((u) => u.name), ['carton']);
  line = await t.db.orderItem.findFirst({ where: { orderId: o.id } });
  assert.strictEqual(line.unitName, 'box');

  // Backups keep the units.
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  await ok('PATCH', `/items/${nails.id}`, { units: [{ name: 'box', factor: 12, price: 100 }] });
  const file = await ok('GET', '/business/export');
  assert.strictEqual(file.itemUnits.length, 1);
  t.token = (await ok('POST', '/auth/register', { businessName: 'New', name: 'N', email: 'n5@example.test', password: 'testpass123' })).accessToken;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  await ok('POST', '/business/restore', file);
  const back = (await ok('GET', '/items')).find((i) => i.name === 'Nails');
  assert.deepStrictEqual(back.units.map((u) => u.name), ['box']);
});
