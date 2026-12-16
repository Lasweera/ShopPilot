process.env.NODE_ENV = 'test';
require('./harness')('s18', async (t, assert) => {
  const { ok, fails } = t;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, costPrice: 60 });
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 3, unitCost: 60, salesPrice: 100 }] });
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const sell = async (qty, extra = {}) => {
    const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: qty }] });
    return t.call('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CASH', amount: qty * 100 }], ...extra });
  };
  const stock = async () => (await t.db.inventory.findMany({ orderBy: { batchNumber: 'asc' } })).map((b) => [b.batchNumber, Number(b.stock)]);

  assert.strictEqual((await ok('GET', '/business/me')).oversellPolicy, 'ALLOW_OFFLINE');

  // At the till, with a connection, selling more than there is stays refused.
  let r = await sell(5);
  assert.strictEqual(r.status, 400);
  assert.deepStrictEqual(await stock(), [['A', 3]]);

  // An offline sale that arrives late is accepted: the shop already handed the goods over.
  r = await sell(5, { offline: true });
  assert(r.status < 300, JSON.stringify(r.body));
  assert.deepStrictEqual(await stock(), [['A', 0], ['OVERSOLD', -2]]);
  const audit = await t.db.auditLog.findMany({ where: { action: 'OVERSOLD' } });
  assert.strictEqual(audit.length, 1);
  const sale = await t.db.orderItem.findFirst({ where: { unitCost: { not: null } } });
  assert.strictEqual(Number(sale.unitCost), 60);

  // A count puts it right.
  const over = (await t.db.inventory.findFirst({ where: { batchNumber: 'OVERSOLD' } }));
  await ok('POST', '/stock/count', { clientRef: 'c1', lines: [{ inventoryId: over.id, expected: -2, counted: 0 }] });
  assert.deepStrictEqual(await stock(), [['A', 0], ['OVERSOLD', 0]]);

  // The owner can turn it off: then even a late offline sale is refused.
  await ok('PATCH', '/business/me', { oversellPolicy: 'BLOCK' });
  r = await sell(1, { offline: true });
  assert.strictEqual(r.status, 400);
  await fails(400, 'PATCH', '/business/me', { oversellPolicy: 'EVERYTHING' });
  // Reserve-per-device: the till limits itself, so the server still refuses a shortfall, and says how many tills share stock.
  await ok('PATCH', '/business/me', { oversellPolicy: 'RESERVE_DEVICE' });
  const me2 = await ok('GET', '/business/me');
  assert.deepStrictEqual([me2.oversellPolicy, me2.activeDevices >= 1], ['RESERVE_DEVICE', true]);
  assert.strictEqual((await sell(1, { offline: true })).status, 400);
  await ok('PATCH', '/business/me', { oversellPolicy: 'BLOCK' });

  // ---- encrypted backup ----
  await fails(400, 'POST', '/business/export-encrypted', { passphrase: 'short' });
  const file = await ok('POST', '/business/export-encrypted', { passphrase: 'correct horse battery' });
  assert.strictEqual(file.format, 'shoppilot-backup-encrypted-v1');
  const text = JSON.stringify(file);
  for (const word of ['Tea', 'owner', 'items', 'o@example.test']) assert(!text.includes(word), 'readable: ' + word);

  t.token = t.cashier;
  await fails(403, 'POST', '/business/export-encrypted', { passphrase: 'correct horse battery' });
  t.token = undefined;
  t.token = (await ok('POST', '/auth/register', { businessName: 'New', name: 'N', email: 'n@example.test', password: 'testpass123' })).accessToken;
  await t.db.user.updateMany({ data: { emailVerifiedAt: new Date() } });
  await fails(400, 'POST', '/business/restore', { ...file, passphrase: 'wrong passphrase' });
  await fails(400, 'POST', '/business/restore', { ...file, passphrase: undefined });
  const tampered = { ...file, data: Buffer.from(Buffer.from(file.data, 'base64').map((b, i) => (i === 5 ? b ^ 1 : b))).toString('base64') };
  await fails(400, 'POST', '/business/restore', { ...tampered, passphrase: 'correct horse battery' });
  const done = await ok('POST', '/business/restore', { ...file, passphrase: 'correct horse battery' });
  assert(done.products >= 1);
  assert((await ok('GET', '/items')).some((i) => i.name === 'Tea'));
});
