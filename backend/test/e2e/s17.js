// One business must never see or change another's records. Business A owns everything;
// business B's owner tries every way in with A's ids.
process.env.NODE_ENV = 'test';
require('./harness')('s17', async (t, assert) => {
  const { ok } = t;
  const A = t.owner;
  const B = (await ok('POST', '/auth/register', { businessName: 'Rival', name: 'Rival Owner', email: 'rival@example.test', password: 'testpass123' })).accessToken;
  const as = async (token, method, path, body, headers = {}) => {
    const r = await fetch(t.base + path, { method, headers: { 'content-type': 'application/json', authorization: 'Bearer ' + token, ...headers }, body: body && JSON.stringify(body) });
    const text = await r.text();
    let json; try { json = JSON.parse(text); } catch { json = text; }
    return { status: r.status, body: json, text };
  };
  const a = async (method, path, body, headers) => { const r = await as(A, method, path, body, headers); assert(r.status < 300, `${method} ${path} ${r.text}`); return r.body; };

  // ---- everything business A has ----
  t.token = A;
  const item = await a('POST', '/items', { name: 'Secret tea', basePrice: 100, sku: 'SECRET1' });
  const supplier = await a('POST', '/suppliers', { name: 'Secret supplier' });
  const customer = await a('POST', '/customers', { name: 'Secret customer', phone: '0770000000' });
  const group = await a('POST', '/customer-groups', { name: 'Secret group', discountPercent: 5 });
  const purchase = await a('POST', '/purchases', { supplierId: supplier.id, invoiceNumber: 'SECRET-INV', items: [{ itemId: item.id, batchNumber: 'B1', quantity: 20, unitCost: 60, salesPrice: 100 }] });
  const inv = (await a('GET', '/inventory'))[0];
  const branch = await a('POST', '/branches', { name: 'Secret branch' });
  const transfer = await a('POST', '/transfers', { toBranchId: branch.id, clientRef: 'tr-a', lines: [{ inventoryId: inv.id, quantity: 1 }] });
  await a('POST', '/shifts/open', { openingCash: 10 });
  const order = await a('POST', '/orders', { items: [{ itemId: item.id, quantity: 2 }], customerId: customer.id });
  await a('POST', `/orders/${order.id}/checkout`, { payments: [{ method: 'CASH', amount: 200 }] });
  const open = await a('POST', '/orders', { items: [{ itemId: item.id, quantity: 1 }] });
  const shift = (await a('POST', '/shifts/close', { countedCash: 210 })).shift;
  const expense = await a('POST', '/expenses', { amount: 30, category: 'Rent', paymentMethod: 'CASH', date: new Date().toISOString(), clientRef: 'e-a' });
  const po = await a('POST', '/purchasing/orders', { supplierId: supplier.id, ordered: true, lines: [{ itemId: item.id, quantity: 5, unitCost: 60 }] });
  const special = await a('POST', '/special-orders', { clientRef: 'so-a', customerId: customer.id, lines: [{ itemId: item.id, quantity: 1 }], deposit: { amount: 20, method: 'CASH' } });
  const staff = (await a('POST', '/staff/invite', { name: 'Secret Staff', email: 'secret-staff@example.test', role: 'CASHIER' }));
  await a('GET', '/items', undefined, { 'x-device-id': 'dev-secret', 'x-device-name': 'Secret device' });
  const sale = await a('GET', `/orders/${order.id}`);
  const ids = { item: item.id, supplier: supplier.id, customer: customer.id, group: group.id, purchase: purchase.id, inv: inv.id, branch: branch.id, transfer: transfer.id, order: order.id, open: open.id, shift: shift.id, expense: expense.id, po: po.id, special: special.id, staff: staff.id };
  const before = JSON.stringify({
    items: await t.db.item.findMany({ orderBy: { id: 'asc' } }),
    customers: await t.db.customer.findMany({ orderBy: { id: 'asc' } }),
    suppliers: await t.db.supplier.findMany({ orderBy: { id: 'asc' } }),
    inventory: await t.db.inventory.findMany({ orderBy: { id: 'asc' } }),
    users: await t.db.user.findMany({ select: { id: true, role: true, isActive: true }, orderBy: { id: 'asc' } }),
    counts: [await t.db.order.count(), await t.db.expense.count(), await t.db.customerPayment.count(), await t.db.supplierPayment.count(), await t.db.specialOrderPayment.count(), await t.db.saleReturn.count(), await t.db.stockMovement.count()],
  });

  // ---- 1. B asks for A's records by id ----
  const m = 'application/json';
  const attacks = [
    ['GET', `/items/${ids.item}`], ['PATCH', `/items/${ids.item}`, { name: 'Hacked' }], ['POST', `/items/${ids.item}/duplicate`], ['POST', `/items/${ids.item}/archive`], ['POST', `/items/${ids.item}/restore`], ['DELETE', `/items/${ids.item}`],
    ['GET', `/insights/items/${ids.item}/trail`], ['GET', `/purchasing/costs/${ids.item}`],
    ['GET', `/customers/${ids.customer}`], ['PATCH', `/customers/${ids.customer}`, { name: 'Hacked' }], ['POST', `/customers/${ids.customer}/payments`, { amount: 1, method: 'CASH', clientRef: 'x1' }],
    ['PATCH', `/customer-groups/${ids.group}`, { name: 'Hacked', discountPercent: 90 }], ['DELETE', `/customer-groups/${ids.group}`],
    ['GET', `/suppliers/${ids.supplier}`], ['PATCH', `/suppliers/${ids.supplier}`, { name: 'Hacked' }], ['DELETE', `/suppliers/${ids.supplier}`],
    ['GET', `/purchasing/suppliers/${ids.supplier}`], ['POST', `/purchasing/suppliers/${ids.supplier}/payments`, { amount: 1, method: 'CASH', clientRef: 'x2' }],
    ['GET', `/inventory/${ids.inv}`], ['PATCH', `/inventory/${ids.inv}`, { stock: 0 }], ['DELETE', `/inventory/${ids.inv}`],
    ['GET', `/orders/${ids.order}`], ['PATCH', `/orders/${ids.open}/items`, { items: [] }], ['PATCH', `/orders/${ids.open}/cancel`], ['POST', `/orders/${ids.order}/send-receipt`, { email: 'x@example.test', consent: true }],
    ['POST', `/orders/${ids.open}/checkout`, { payments: [{ method: 'CASH', amount: 100 }] }], ['POST', `/orders/${ids.order}/share-link`],
    ['GET', `/returns/order/${ids.order}`], ['POST', '/returns', { orderId: ids.order, clientRef: 'r1', reason: 'x', refundMethod: 'CASH', lines: [{ orderItemId: sale.items[0].id, quantity: 1, restock: true }] }],
    ['GET', `/purchases/${ids.purchase}`],
    ['GET', `/expenses/${ids.expense}/attachment`], ['DELETE', `/expenses/${ids.expense}`],
    ['PATCH', `/purchasing/orders/${ids.po}`, { supplierId: ids.supplier, lines: [{ itemId: ids.item, quantity: 1, unitCost: 1 }] }], ['POST', `/purchasing/orders/${ids.po}/send`], ['POST', `/purchasing/orders/${ids.po}/cancel`],
    ['PATCH', `/branches/${ids.branch}`, { name: 'Hacked' }], ['POST', `/transfers/${ids.transfer}/receive`], ['POST', `/transfers/${ids.transfer}/cancel`], ['PATCH', '/devices/dev-secret', { branchId: '' }],
    ['PATCH', `/staff/${ids.staff}/role`, { role: 'ADMIN' }], ['PATCH', `/staff/${ids.staff}/deactivate`], ['PATCH', `/staff/${ids.staff}/activate`], ['DELETE', `/staff/${ids.staff}`],
    ['POST', `/shifts/${ids.shift}/review`],
    ['POST', `/special-orders/${ids.special}/deposit`, { amount: 1, method: 'CASH', clientRef: 'x3' }], ['POST', `/special-orders/${ids.special}/status`, { status: 'READY' }], ['POST', `/special-orders/${ids.special}/collect`, { clientRef: 'x4', method: 'CASH' }], ['POST', `/special-orders/${ids.special}/cancel`, { method: 'CASH' }],
    ['GET', `/approvals/${ids.item}`], ['POST', `/approvals/${ids.item}/decide`, { approve: true }],
  ];
  const leaks = [];
  for (const [method, path, body] of attacks) {
    const r = await as(B, method, path, body);
    if (r.status < 300) leaks.push(`${method} ${path} -> ${r.status}`);
    for (const secret of ['Secret', 'SECRET', '0770000000']) if (r.text.includes(secret)) leaks.push(`${method} ${path} showed "${secret}"`);
  }

  // ---- 2. B builds its own records out of A's ids ----
  const own = [
    ['POST', '/orders', { items: [{ itemId: ids.item, quantity: 1 }] }],
    ['POST', '/orders', { items: [{ name: 'x', unitPrice: 5, quantity: 1 }], customerId: ids.customer }],
    ['POST', '/purchases', { supplierId: ids.supplier, items: [{ itemId: ids.item, batchNumber: 'X', quantity: 1, unitCost: 1, salesPrice: 2 }] }],
    ['POST', '/purchasing/orders', { supplierId: ids.supplier, lines: [{ itemId: ids.item, quantity: 1, unitCost: 1 }] }],
    ['POST', '/stock/adjust', { inventoryId: ids.inv, type: 'DAMAGE', quantity: 1, reason: 'x' }],
    ['POST', '/transfers', { toBranchId: ids.branch, clientRef: 'tr-b', lines: [{ inventoryId: ids.inv, quantity: 1 }] }],
    ['POST', '/special-orders', { clientRef: 'so-b', customerId: ids.customer, lines: [{ itemId: ids.item, quantity: 1 }] }],
    ['POST', '/items', { name: 'Child', basePrice: 1, parentId: ids.item, variantName: 'x' }],
    ['PATCH', '/customers/' + ids.customer, { groupId: ids.group }],
    ['POST', '/customers', { name: 'Mine', groupId: ids.group }],
    ['POST', '/shifts/cash', { type: 'IN', amount: 1, reason: 'x', clientRef: 'c1' }],
  ];
  for (const [method, path, body] of own) {
    const r = await as(B, method, path, body);
    if (r.status < 300) leaks.push(`${method} ${path} ${JSON.stringify(body).slice(0, 60)} -> ${r.status}`);
  }

  // ---- 3. B's lists hold only B's own things ----
  for (const path of ['/items', '/customers', '/suppliers', '/inventory', '/orders', '/purchases', '/expenses', '/branches', '/staff', '/customer-groups', '/purchasing/orders', '/purchasing/balances', '/special-orders', '/special-orders/reserved', '/transfers', '/shifts', '/audit', '/reports/balances', '/devices', '/approvals', '/license/status']) {
    const r = await as(B, 'GET', path);
    for (const [name, id] of Object.entries(ids)) if (r.text.includes(id)) leaks.push(`GET ${path} listed A's ${name}`);
    for (const secret of ['Secret', 'SECRET', '0770000000', 'dev-secret']) if (r.text.includes(secret)) leaks.push(`GET ${path} showed "${secret}"`);
  }
  // The backup of B holds none of A.
  const backup = await as(B, 'GET', '/business/export');
  for (const secret of ['Secret', 'SECRET', '0770000000']) if (backup.text.includes(secret)) leaks.push(`export showed "${secret}"`);

  // ---- 4. nothing of A's changed ----
  const after = JSON.stringify({
    items: await t.db.item.findMany({ orderBy: { id: 'asc' } }),
    customers: await t.db.customer.findMany({ orderBy: { id: 'asc' } }),
    suppliers: await t.db.supplier.findMany({ orderBy: { id: 'asc' } }),
    inventory: await t.db.inventory.findMany({ orderBy: { id: 'asc' } }),
    users: await t.db.user.findMany({ select: { id: true, role: true, isActive: true }, orderBy: { id: 'asc' } }),
    counts: [await t.db.order.count(), await t.db.expense.count(), await t.db.customerPayment.count(), await t.db.supplierPayment.count(), await t.db.specialOrderPayment.count(), await t.db.saleReturn.count(), await t.db.stockMovement.count()],
  });
  if (before !== after) leaks.push('A\'s records changed while B was attacking');
  // B owns nothing that came from A.
  const bBiz = (await as(B, 'GET', '/business/me')).body.id;
  for (const model of ['item', 'customer', 'supplier', 'order', 'expense', 'branch']) {
    const n = await t.db[model].count({ where: { businessId: bBiz } });
    if (n > 0 && model !== 'customer') leaks.push(`B now owns ${n} ${model}(s)`);
  }
  assert.deepStrictEqual(leaks, [], leaks.join('\n'));
});
