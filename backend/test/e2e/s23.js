process.env.NODE_ENV = 'test';
require('./harness')('s23', async (t, assert) => {
  const { ok, fails } = t;
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, costPrice: 60 });
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 3, unitCost: 60, salesPrice: 100 }] });
  await ok('POST', '/shifts/open', { openingCash: 0 });
  const sell = async (qty) => {
    const o = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: qty }] });
    return t.call('POST', `/orders/${o.id}/checkout`, { payments: [{ method: 'CASH', amount: qty * 100 }] });
  };

  // ---- negative stock policy ----
  assert.strictEqual((await sell(5)).status, 400);
  await ok('PATCH', '/business/me', { allowNegativeStock: true });
  const r = await sell(5);
  assert(r.status < 300, JSON.stringify(r.body));
  const stock = (await t.db.inventory.findMany({ orderBy: { batchNumber: 'asc' } })).map((b) => [b.batchNumber, Number(b.stock)]);
  assert.deepStrictEqual(stock, [['A', 0], ['OVERSOLD', -2]]);
  assert.strictEqual(await t.db.auditLog.count({ where: { action: 'OVERSOLD' } }), 1);
  t.token = t.cashier;
  await fails(403, 'PATCH', '/business/me', { allowNegativeStock: false });
  t.token = t.owner;

  // ---- return disposition ----
  const o = await t.db.order.findFirst({ where: { sale: { isNot: null } }, include: { items: true } });
  const line = o.items[0].id;
  const back = (restock, disposition) => ({ orderId: o.id, clientRef: 'r-' + Math.random(), reason: 'x', refundMethod: 'CASH', lines: [{ orderItemId: line, quantity: 1, restock, ...(disposition ? { disposition } : {}) }] });
  await ok('POST', '/returns', back(false, 'DAMAGED'));
  await ok('POST', '/returns', back(false, 'SUPPLIER_RETURN'));
  await ok('POST', '/returns', back(false));
  await fails(400, 'POST', '/returns', back(false, 'NONSENSE'));
  const rows = await t.db.returnLine.findMany({ orderBy: { id: 'asc' } });
  assert.deepStrictEqual(rows.map((x) => x.disposition).sort(), [null, 'DAMAGED', 'SUPPLIER_RETURN'].sort());
  assert.strictEqual(await t.db.auditLog.count({ where: { action: 'RETURN_DAMAGED' } }), 1);

  // ---- clock drift ----
  const call = (skewSeconds) => fetch(t.base + '/items', { headers: { authorization: 'Bearer ' + t.owner, 'x-device-id': 'till-1', 'x-device-name': 'Till', 'x-device-time': String(Date.now() + skewSeconds * 1000) } });
  assert.strictEqual((await call(2)).status, 200);
  let device = await t.db.device.findFirst({ where: { id: 'till-1' } });
  assert(Math.abs(device.clockSkewSec) < 60, 'a small difference is not a problem');
  const res = await call(-1800);
  assert(res.headers.get('x-server-time'), 'the server sends its time');
  device = await t.db.device.findFirst({ where: { id: 'till-1' } });
  assert(Math.abs(device.clockSkewSec + 1800) < 30, String(device.clockSkewSec));
  assert.strictEqual(await t.db.auditLog.count({ where: { action: 'CLOCK_DRIFT' } }), 1);
  await call(-1800); // the same drift again is not logged again
  assert.strictEqual(await t.db.auditLog.count({ where: { action: 'CLOCK_DRIFT' } }), 1);
});
