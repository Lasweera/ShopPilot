process.env.NODE_ENV = 'test';
require('./harness')('s29', async (t, assert) => {
  const { ok, fails } = t;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100 });
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 10, unitCost: 60, salesPrice: 100 }] });
  const batch = (await ok('GET', '/inventory'))[0];
  assert.strictEqual(batch.location, null);

  const floor = await ok('POST', '/locations', { name: 'Shop floor' });
  const back = await ok('POST', '/locations', { name: 'Back room' });
  await fails(400, 'POST', '/locations', { name: 'shop FLOOR' });
  assert.deepStrictEqual((await ok('GET', '/locations')).map((l) => l.name), ['Back room', 'Shop floor']);

  // Place a batch; stock and selling do not change.
  const moved = await ok('PATCH', `/inventory/${batch.id}/location`, { locationId: back.id });
  assert.strictEqual(moved.location.name, 'Back room');
  assert.strictEqual((await ok('GET', '/inventory'))[0].location.name, 'Back room');
  assert.strictEqual((await ok('GET', '/locations')).find((l) => l.id === back.id).batches, 1);
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: 3 }] });
  await ok('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CASH', amount: 300 }] });
  assert.strictEqual(Number((await t.db.inventory.findFirst()).stock), 7);

  // Not another business's place, nor an unknown one.
  const other = (await ok('POST', '/auth/register', { businessName: 'O', name: 'O', email: 'o8@example.test', password: 'testpass123' })).accessToken;
  t.token = other;
  const theirs = await ok('POST', '/locations', { name: 'Theirs' });
  assert.deepStrictEqual(await ok('GET', '/locations'), [{ id: theirs.id, name: 'Theirs', batches: 0 }]);
  await fails(400, 'PATCH', `/inventory/${batch.id}/location`, { locationId: theirs.id });
  t.token = t.owner;
  await fails(400, 'PATCH', `/inventory/${batch.id}/location`, { locationId: theirs.id });
  t.token = t.cashier;
  await fails(403, 'POST', '/locations', { name: 'Cashier place' });
  t.token = t.owner;

  // Backups keep places, and where each batch was.
  const file = await ok('GET', '/business/export');
  assert.strictEqual(file.storageLocations.length, 2);
  t.token = (await ok('POST', '/auth/register', { businessName: 'New', name: 'N', email: 'n6@example.test', password: 'testpass123' })).accessToken;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  await ok('POST', '/business/restore', file);
  assert.strictEqual((await ok('GET', '/inventory'))[0].location.name, 'Back room');

  // Taking a place away leaves the stock where it was, unplaced.
  t.token = t.owner;
  await ok('DELETE', `/locations/${back.id}`);
  const after = (await ok('GET', '/inventory'))[0];
  assert.deepStrictEqual([after.location, Number(after.stock)], [null, 7]);
});
