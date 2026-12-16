// Two devices editing one product: untouched fields merge, the same field changed on both is refused.
require('./harness')('s32', async (t, assert) => {
  const { ok, fails } = t;
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, sku: 'T1' });
  const base = { name: 'Tea', basePrice: 100, sku: 'T1', brand: null };
  await ok('PATCH', `/items/${tea.id}`, { basePrice: 120 });
  // this device only changed the brand; the other device's price must survive
  let now = await ok('PATCH', `/items/${tea.id}`, { name: 'Tea', basePrice: 100, sku: 'T1', brand: 'Dilmah', base });
  assert.deepStrictEqual([Number(now.basePrice), now.brand], [120, 'Dilmah']);
  // both changed the price
  await fails(409, 'PATCH', `/items/${tea.id}`, { basePrice: 110, base });
  assert.strictEqual(Number((await ok('GET', '/items'))[0].basePrice), 120);
  // both changed it to the same thing: nothing to decide
  await ok('PATCH', `/items/${tea.id}`, { basePrice: 120, base });
  // the person chose theirs to win: no base, saved as given
  now = await ok('PATCH', `/items/${tea.id}`, { basePrice: 110 });
  assert.strictEqual(Number(now.basePrice), 110);
});
