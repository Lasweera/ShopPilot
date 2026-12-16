process.env.NODE_ENV = 'test';
require('./harness')('s22', async (t, assert) => {
  const { ok, fails } = t;
  // A till that was offline sends its shift later, and sending anything twice changes nothing.
  const a = await ok('POST', '/shifts/open', { openingCash: 100, clientRef: 'open-1' });
  const b = await ok('POST', '/shifts/open', { openingCash: 100, clientRef: 'open-1' });
  assert.strictEqual(a.shift.id, b.shift.id);
  assert.strictEqual(await t.db.shift.count(), 1);
  await fails(409, 'POST', '/shifts/open', { openingCash: 5, clientRef: 'open-2' });

  await ok('POST', '/shifts/cash', { type: 'OUT', amount: 20, reason: 'Milk', clientRef: 'm1' });
  await ok('POST', '/shifts/cash', { type: 'OUT', amount: 20, reason: 'Milk', clientRef: 'm1' });
  const cur = (await ok('GET', '/shifts/current')).shift;
  assert.deepStrictEqual([cur.cashOut, cur.expectedCash], [20, 80]);

  const close = { countedCash: 80, clientRef: 'close-1' };
  const c1 = await ok('POST', '/shifts/close', close);
  const c2 = await ok('POST', '/shifts/close', close);
  assert.strictEqual(c1.shift.id, c2.shift.id);
  assert.strictEqual(c2.shift.countedCash, 80);
  // Not even an open that arrives after its own close starts a second shift.
  const again = await ok('POST', '/shifts/open', { openingCash: 100, clientRef: 'open-1' });
  assert.strictEqual(again.shift.id, a.shift.id);
  assert.strictEqual(await t.db.shift.count(), 1);
  // A different person's references are their own.
  t.token = t.cashier;
  const mine = await ok('POST', '/shifts/open', { openingCash: 1, clientRef: 'open-1' });
  assert.notStrictEqual(mine.shift.id, a.shift.id);
  // Without a reference everything works as before.
  await ok('POST', '/shifts/close', { countedCash: 1 });
  await ok('POST', '/shifts/open', { openingCash: 0 });
});
