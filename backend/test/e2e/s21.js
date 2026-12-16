process.env.NODE_ENV = 'test';
require('./harness')('s21', async (t, assert) => {
  const { ok, fails } = t;
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, costPrice: 60 });
  const cup = await ok('POST', '/items', { name: 'Cup', basePrice: 50, costPrice: 20 });
  for (const [it, n, c] of [[tea, 10, 60], [cup, 10, 20]]) await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: it.id, batchNumber: 'A', quantity: n, unitCost: c, salesPrice: 100 }] });
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const stock = async (id) => Number((await t.db.inventory.aggregate({ _sum: { stock: true }, where: { itemId: id } }))._sum.stock);

  // ---- a bundle ----
  await fails(400, 'POST', '/items', { name: 'Gift', basePrice: 130, isBundle: true });
  await fails(400, 'POST', '/items', { name: 'Gift', basePrice: 130, isBundle: true, components: [{ itemId: tea.id, quantity: 1 }, { itemId: tea.id, quantity: 2 }] });
  const gift = await ok('POST', '/items', { name: 'Gift set', basePrice: 130, isBundle: true, components: [{ itemId: tea.id, quantity: 1 }, { itemId: cup.id, quantity: 2 }] });
  assert.deepStrictEqual(gift.components.map((c) => [c.itemId, Number(c.quantity)]).sort(), [[tea.id, 1], [cup.id, 2]].sort());
  // No nesting, and no stock of its own.
  await fails(400, 'POST', '/items', { name: 'Big gift', basePrice: 1, isBundle: true, components: [{ itemId: gift.id, quantity: 1 }] });
  await fails(400, 'POST', '/purchases', { supplierId: sup.id, items: [{ itemId: gift.id, batchNumber: 'A', quantity: 1, unitCost: 1, salesPrice: 1 }] });
  await fails(400, 'POST', '/inventory', { itemId: gift.id, batchNumber: 'X', purchasePrice: 1, salesPrice: 1, stock: 1 });
  const listed = (await ok('GET', '/items')).find((i) => i.id === gift.id);
  assert.strictEqual(listed.isBundle, true);
  assert.strictEqual(listed.components.length, 2);

  // Renaming does not need the parts again.
  const renamed = await ok('PATCH', `/items/${gift.id}`, { name: 'Gift box' });
  assert.strictEqual(renamed.name, 'Gift box');
  assert.strictEqual((await ok('GET', `/items/${gift.id}`)).components.length, 2);

  // Selling two takes 2 tea and 4 cups out of stock, and costs what the parts cost.
  const o = await ok('POST', '/orders', { items: [{ itemId: gift.id, quantity: 2 }] });
  await ok('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CASH', amount: 260 }] });
  assert.deepStrictEqual([await stock(tea.id), await stock(cup.id)], [8, 6]);
  const line = await t.db.orderItem.findFirst({ where: { orderId: o.id } });
  assert.strictEqual(Number(line.unitCost), 100); // 60 + 2 x 20

  // Not enough of a part: the whole sale is refused and nothing is taken.
  const big = await ok('POST', '/orders', { items: [{ itemId: gift.id, quantity: 4 }] });
  await fails(400, 'POST', `/orders/${big.id}/checkout`, { payments: [{ method: 'CASH', amount: 520 }] });
  assert.deepStrictEqual([await stock(tea.id), await stock(cup.id)], [8, 6]);

  // Taking one back puts its parts back.
  const sale = await ok('GET', `/returns/order/${o.id}`);
  await ok('POST', '/returns', { orderId: o.id, clientRef: 'r1', reason: 'x', refundMethod: 'CASH', lines: [{ orderItemId: sale.lines[0].orderItemId, quantity: 1, restock: true }] });
  assert.deepStrictEqual([await stock(tea.id), await stock(cup.id)], [9, 8]);

  // Copying and changing back.
  const copy = await ok('POST', `/items/${gift.id}/duplicate`);
  assert.strictEqual((await ok('GET', `/items/${copy.id}`)).components.length, 2);
  const plain = await ok('PATCH', `/items/${copy.id}`, { isBundle: false });
  assert.deepStrictEqual([plain.isBundle, (await ok('GET', `/items/${copy.id}`)).components.length], [false, 0]);
  // A product that has stock cannot become a bundle.
  await fails(400, 'PATCH', `/items/${tea.id}`, { isBundle: true, components: [{ itemId: cup.id, quantity: 1 }] });

  // ---- sizes and colours ----
  const shirt = await ok('POST', '/items', { name: 'Shirt', basePrice: 1500, costPrice: 900, sku: 'SHIRT', category: 'Clothing' });
  await fails(400, 'POST', `/items/${shirt.id}/variants`, {});
  const grid = await ok('POST', `/items/${shirt.id}/variants`, { sizes: ['S', 'M', 'L'], colours: ['Red', 'Blue'], stock: 5 });
  assert.deepStrictEqual(grid, { created: 6, skipped: 0 });
  const variants = (await ok('GET', '/items')).filter((i) => i.parentId === shirt.id);
  assert.strictEqual(variants.length, 6);
  const m = variants.find((v) => v.variantName === 'M / Red');
  assert.deepStrictEqual([m.name, m.sku, Number(m.basePrice), m.category], ['Shirt M / Red', 'SHIRT-M-RED', 1500, 'Clothing']);
  assert.strictEqual(await stock(m.id), 5);
  // Running it again adds only what is new.
  const more = await ok('POST', `/items/${shirt.id}/variants`, { sizes: ['M', 'XL'], colours: ['Red'] });
  assert.deepStrictEqual(more, { created: 1, skipped: 1 });
  await fails(400, 'POST', `/items/${m.id}/variants`, { sizes: ['X'] });
  await fails(400, 'POST', `/items/${shirt.id}/variants`, { sizes: Array.from({ length: 11 }, (_, i) => 'S' + i), colours: Array.from({ length: 11 }, (_, i) => 'C' + i) });
  t.token = t.cashier;
  await fails(403, 'POST', `/items/${shirt.id}/variants`, { sizes: ['XS'] });

  // ---- backup keeps bundles ----
  t.token = t.owner;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  const file = await ok('GET', '/business/export');
  assert.strictEqual(file.bundleComponents.length, 2);
  t.token = (await ok('POST', '/auth/register', { businessName: 'New', name: 'N', email: 'n3@example.test', password: 'testpass123' })).accessToken;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  await ok('POST', '/business/restore', file);
  const back = (await ok('GET', '/items')).find((i) => i.name === 'Gift box');
  assert.strictEqual(back.components.length, 2);
});
