process.env.NODE_ENV = 'test';
require('./harness')('s28', async (t, assert) => {
  const { ok, fails } = t;
  const tea = await ok('POST', '/items', { name: 'Tea', basePrice: 100, costPrice: 60 });
  const sup = await ok('POST', '/suppliers', { name: 'S' });
  await ok('POST', '/purchases', { supplierId: sup.id, items: [{ itemId: tea.id, batchNumber: 'A', quantity: 50, unitCost: 60, salesPrice: 100 }] });

  // ---- make roles ----
  await fails(400, 'POST', '/staff-roles', { name: 'Boss', baseRole: 'OWNER' });
  const senior = await ok('POST', '/staff-roles', { name: 'Senior cashier', baseRole: 'CASHIER', maxDiscountPercent: 10, canRefund: true });
  await fails(400, 'POST', '/staff-roles', { name: 'senior cashier', baseRole: 'CASHIER' });
  const books = await ok('POST', '/staff-roles', { name: 'Bookkeeper', baseRole: 'ACCOUNTANT' });
  t.token = t.cashier;
  assert.strictEqual((await ok('GET', '/staff-roles')).length, 2);
  await fails(403, 'POST', '/staff-roles', { name: 'Sneaky', baseRole: 'CASHIER', canRefund: true });
  t.token = t.owner;

  // ---- people with them ----
  const a = await ok('POST', '/staff/invite', { name: 'Sam Senior', email: 'sam@example.test', role: 'CASHIER', staffRoleId: senior.id });
  assert.strictEqual(a.role, 'CASHIER');
  assert.strictEqual(a.staffRole.name, 'Senior cashier');
  const b = await ok('POST', '/staff/invite', { name: 'Bea Books', email: 'bea@example.test', role: 'CASHIER', staffRoleId: books.id });
  assert.strictEqual(b.role, 'ACCOUNTANT');
  await fails(400, 'POST', '/staff/invite', { name: 'X', email: 'x@example.test', role: 'CASHIER', staffRoleId: '00000000-0000-4000-8000-000000000000' });
  const login = async (who) => (await ok('POST', '/auth/login', { email: who.email, password: who.temporaryPassword })).accessToken;
  const sam = await login(a);
  const bea = await login(b);

  // The plain cashier is limited by the shop's settings (nothing allowed); Sam by his role.
  const sell = async (token, items, extra = {}) => {
    t.token = token;
    await t.call('POST', '/shifts/open', { openingCash: 0 });
    const o = await t.call('POST', '/orders', { items });
    if (o.status >= 300) return o;
    return t.call('POST', `/orders/${o.body.id}/checkout`, { payments: [{ method: 'CASH', amount: 1000 }], ...extra });
  };
  const line = [{ itemId: tea.id, quantity: 2, discount: 20 }]; // 10% of 200
  const plain = await sell(t.cashier, line, { discount: 0 });
  assert.strictEqual(plain.status, 403, 'a plain cashier needs approval for a discount');
  assert.strictEqual(plain.body.approvalType, 'DISCOUNT');
  const ok1 = await sell(sam, line);
  assert(ok1.status < 300, JSON.stringify(ok1.body));
  const over = await sell(sam, [{ itemId: tea.id, quantity: 2, discount: 60 }]); // 30%
  assert.strictEqual(over.status, 403);
  // Sam may refund; a plain cashier may not.
  const sale = await t.db.order.findFirst({ where: { sale: { isNot: null } }, include: { items: true } });
  const refund = (token, ref) => { t.token = token; return t.call('POST', '/returns', { orderId: sale.id, clientRef: ref, reason: 'x', refundMethod: 'CASH', lines: [{ orderItemId: sale.items[0].id, quantity: 1, restock: true }] }); };
  assert.strictEqual((await refund(t.cashier, 'r0')).status, 403);
  assert((await refund(sam, 'r1')).status < 300);
  // The bookkeeper can look and not touch.
  t.token = bea;
  assert((await t.call('GET', '/reports/balances')).status < 300);
  assert.strictEqual((await t.call('POST', '/items', { name: 'x', basePrice: 1 })).status, 403);

  // ---- changing and removing ----
  t.token = t.owner;
  await ok('PATCH', `/staff-roles/${senior.id}`, { name: 'Senior cashier', baseRole: 'CASHIER', maxDiscountPercent: 0, canRefund: false });
  assert.strictEqual((await refund(sam, 'r2')).status, 403, 'changing the role takes effect at once');
  t.token = t.owner;
  await fails(400, 'DELETE', `/staff-roles/${senior.id}`);
  const staff = await ok('GET', '/staff');
  const samRow = staff.find((x) => x.email === 'sam@example.test');
  await ok('PATCH', `/staff/${samRow.id}/role`, { role: 'CASHIER' });
  assert.strictEqual((await ok('GET', '/staff')).find((x) => x.email === 'sam@example.test').staffRole, null);
  await ok('DELETE', `/staff-roles/${senior.id}`);
  assert.strictEqual((await ok('GET', '/staff-roles')).length, 1);
});
