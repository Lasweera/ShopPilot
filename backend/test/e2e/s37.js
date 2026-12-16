// Performance: a shop with a large catalogue, and a till sending a long queue of offline sales.
// The limits are loose on purpose: they catch something becoming many times slower, not a slow laptop.
process.env.NODE_ENV = 'test'; // no rate limit: this measures the work itself
const ITEMS = Number(process.env.PERF_ITEMS || 20000);
const SALES = Number(process.env.PERF_SALES || 500);
require('./harness')('s37', async (t, assert) => {
  const { ok } = t;
  const businessId = t.me.id;
  for (let at = 0; at < ITEMS; at += 5000) {
    await t.db.item.createMany({ data: Array.from({ length: Math.min(5000, ITEMS - at) }, (_, i) => ({ businessId, name: `Product ${at + i}`, sku: `P${at + i}`, barcode: `479${String(at + i).padStart(9, '0')}`, basePrice: 100, category: `Group ${(at + i) % 40}` })) });
  }
  let from = Date.now();
  const items = await ok('GET', '/items');
  const listMs = Date.now() - from;
  assert(items.length >= Math.min(ITEMS, 1));
  console.log(`catalogue: ${ITEMS} products in the database, ${items.length} returned in ${listMs} ms`);
  assert(listMs < 20000, 'listing the catalogue took ' + listMs + ' ms');

  const tea = await ok('POST', '/items', { name: 'Perf tea', basePrice: 100, sku: 'PERF-TEA' });
  await ok('POST', '/purchases', { supplierId: (await ok('POST', '/suppliers', { name: 'Mills' })).id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: SALES + 10, unitCost: 60, salesPrice: 100 }] });
  await ok('POST', '/shifts/open', { openingCash: 100 });
  const times = [];
  from = Date.now();
  for (let i = 0; i < SALES; i++) {
    const one = Date.now();
    const order = await ok('POST', '/orders', { items: [{ itemId: tea.id, quantity: 1 }] });
    await ok('POST', `/orders/${order.id}/checkout`, { offline: true, payments: [{ method: 'CASH', amount: 100 }] });
    times.push(Date.now() - one);
  }
  const all = Date.now() - from;
  times.sort((a, b) => a - b);
  const p95 = times[Math.floor(times.length * 0.95)];
  console.log(`sync queue: ${SALES} offline sales sent in ${(all / 1000).toFixed(1)} s (${Math.round(SALES / (all / 1000))} a second, median ${times[Math.floor(times.length / 2)]} ms, p95 ${p95} ms)`);
  assert.strictEqual(await t.db.sale.count({ where: { businessId } }), SALES);
  assert(p95 < 3000, 'p95 per sale was ' + p95 + ' ms');

  from = Date.now();
  await ok('GET', '/stock/movements');
  console.log(`stock history after that: ${Date.now() - from} ms`);
});
