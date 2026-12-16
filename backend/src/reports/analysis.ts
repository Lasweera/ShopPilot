import { PrismaService } from '../prisma/prisma.service';
import { money, qty, sum } from '../common/money';

type Totals = Record<string, number>;
const add = (into: Totals, key: string, amount: number) => (into[key] = (into[key] ?? 0) + amount);

/**
 * Every report for one period.
 *
 * Revenue is what was sold after all discounts and without tax. Cost is what
 * those units cost when bought (first in, first out, noted at the sale). Returns
 * take their share of both off on the day the money went back.
 * `tzOffset` is the till's minutes ahead of UTC, for days and hours.
 */
export async function analyse(db: PrismaService, businessId: string, from?: string, to?: string, tzOffset = 0) {
  const start = from ? new Date(from) : new Date(0);
  const end = to ? new Date(to) : new Date();
  const range = { gte: start, lte: end };
  const where = { businessId, createdAt: range };
  const saleInclude = {
    payments: true,
    order: {
      include: {
        items: { include: { item: { select: { name: true, category: true } } } },
        staff: { select: { name: true } },
        customer: { select: { name: true } },
      },
    },
  };

  const [sales, returns, expenses, purchases, shifts, movements, supplierPaid, customerPaid, cashMoves] = await Promise.all([
    db.sale.findMany({ where, include: saleInclude }),
    db.saleReturn.findMany({ where, include: { user: { select: { name: true } }, lines: true, sale: { include: saleInclude } } }),
    db.expense.findMany({ where: { businessId, date: range } }),
    db.purchase.findMany({ where, include: { supplier: { select: { name: true } }, items: { include: { inventory: { include: { item: { select: { name: true } } } } } } } }),
    db.shift.findMany({ where: { businessId, openedAt: range }, include: { user: { select: { name: true } } }, orderBy: { openedAt: 'desc' } }),
    db.stockMovement.groupBy({ by: ['type'], where, _sum: { quantity: true }, _count: true }),
    db.supplierPayment.findMany({ where: { ...where, method: 'CASH' } }),
    db.customerPayment.findMany({ where: { ...where, method: 'CASH' } }),
    db.cashMovement.findMany({ where: { shift: { businessId }, createdAt: range } }),
  ]);

  const products = new Map<string, { name: string; category: string; quantity: number; revenue: number; cost: number; uncosted: number }>();
  const taxes = new Map<number, { taxable: number; tax: number }>();
  const staff = new Map<string, { sales: number; total: number; discounts: number; refunds: number }>();
  const customers: Totals = {};
  const methods: Totals = {};
  const days = new Map<string, { count: number; total: number }>();
  const hours = Array.from({ length: 24 }, () => ({ count: 0, total: 0 }));
  const local = (d: Date) => new Date(d.getTime() + tzOffset * 60000);
  const person = (name: string) => {
    if (!staff.has(name)) staff.set(name, { sales: 0, total: 0, discounts: 0, refunds: 0 });
    return staff.get(name)!;
  };

  type SaleRow = (typeof sales)[number];
  // Each line's share of the bill discount and the tax, and its value without tax.
  const lineFigures = (sale: SaleRow) => {
    const subtotal = Number(sale.subtotal);
    const share = subtotal > 0 ? (subtotal - Number(sale.discount)) / subtotal : 0;
    return sale.order.items.map((l) => {
      const gross = Number(l.total) * share;
      const tax = Number(l.tax);
      return {
        line: l,
        revenue: sale.taxInclusive ? gross - tax : gross,
        tax,
        cost: l.unitCost === null ? 0 : Number(l.unitCost) * Number(l.quantity),
      };
    });
  };
  const count = (line: SaleRow['order']['items'][number], quantity: number, revenue: number, cost: number, tax: number) => {
    const name = line.item?.name ?? line.name ?? 'Item';
    const p = products.get(name) ?? { name, category: line.item?.category || 'No category', quantity: 0, revenue: 0, cost: 0, uncosted: 0 };
    p.quantity += quantity;
    p.revenue += revenue;
    p.cost += cost;
    if (line.unitCost === null) p.uncosted += revenue;
    products.set(name, p);
    const rate = Number(line.taxRate);
    const t = taxes.get(rate) ?? { taxable: 0, tax: 0 };
    t.taxable += revenue;
    t.tax += tax;
    taxes.set(rate, t);
  };

  let discounts = 0;
  for (const sale of sales) {
    for (const f of lineFigures(sale)) count(f.line, Number(f.line.quantity), f.revenue, f.cost, f.tax);
    const given = Number(sale.discount) + sale.order.items.reduce((n, l) => n + Number(l.discount), 0);
    discounts += given;
    const who = person(sale.order.staff?.name ?? 'Unknown');
    who.sales += 1;
    who.total += Number(sale.total);
    who.discounts += given;
    if (sale.order.customer) add(customers, sale.order.customer.name, Number(sale.total));
    for (const p of sale.payments) add(methods, p.method, Number(p.amount));
    if (Number(sale.balance) > 0) add(methods, 'CASH', -Number(sale.balance));
    const when = local(sale.createdAt);
    const day = when.toISOString().slice(0, 10);
    const d = days.get(day) ?? { count: 0, total: 0 };
    d.count += 1;
    d.total += Number(sale.total);
    days.set(day, d);
    hours[when.getUTCHours()].count += 1;
    hours[when.getUTCHours()].total += Number(sale.total);
  }

  for (const r of returns) {
    const figures = lineFigures(r.sale);
    for (const back of r.lines) {
      const f = figures.find((x) => x.line.id === back.orderItemId);
      if (!f) continue;
      const part = Number(back.quantity) / Number(f.line.quantity);
      // Goods that went back on the shelf give their cost back; damaged ones don't.
      count(f.line, -Number(back.quantity), -f.revenue * part, back.restock ? -f.cost * part : 0, -f.tax * part);
    }
    person(r.user?.name ?? 'Unknown').refunds += Number(r.total);
    add(methods, r.refundMethod, -Number(r.total));
  }

  const productRows = [...products.values()]
    .map((p) => ({ name: p.name, category: p.category, quantity: qty(p.quantity), revenue: money(p.revenue), cost: money(p.cost), margin: money(p.revenue - p.cost), uncosted: money(p.uncosted) }))
    .sort((a, b) => b.revenue - a.revenue);
  const categories = new Map<string, { name: string; quantity: number; revenue: number; margin: number }>();
  for (const p of productRows) {
    const c = categories.get(p.category) ?? { name: p.category, quantity: 0, revenue: 0, margin: 0 };
    c.quantity = qty(c.quantity + p.quantity);
    c.revenue = money(c.revenue + p.revenue);
    c.margin = money(c.margin + p.margin);
    categories.set(p.category, c);
  }

  const revenue = money(productRows.reduce((n, p) => n + p.revenue, 0));
  const cost = money(productRows.reduce((n, p) => n + p.cost, 0));
  const spent = sum(expenses);
  const taken = money(sales.reduce((n, s) => n + Number(s.total), 0));

  const shops = await db.branch.findMany({ where: { businessId } });
  const branches = ['', ...shops.map((b) => b.id)].map((id) => {
    const mine = sales.filter((s) => s.branchId === id);
    return { name: shops.find((b) => b.id === id)?.name ?? 'Main shop', count: mine.length, total: money(mine.reduce((n, s) => n + Number(s.total), 0)) };
  });

  // The same length of time just before, to compare with.
  let previous: { count: number; total: number } | null = null;
  if (from) {
    const length = end.getTime() - start.getTime() + 1;
    const before = await db.sale.findMany({
      where: { businessId, createdAt: { gte: new Date(start.getTime() - length), lt: start } },
      select: { total: true },
    });
    previous = { count: before.length, total: money(before.reduce((n, s) => n + Number(s.total), 0)) };
  }

  const suppliers = new Map<string, { name: string; count: number; total: number }>();
  const bought = new Map<string, { name: string; quantity: number; cost: number }>();
  for (const p of purchases) {
    const s = suppliers.get(p.supplierId) ?? { name: p.supplier.name, count: 0, total: 0 };
    s.count += 1;
    s.total = money(s.total + Number(p.totalAmount));
    suppliers.set(p.supplierId, s);
    for (const line of p.items) {
      const name = line.inventory.item.name;
      const b = bought.get(name) ?? { name, quantity: 0, cost: 0 };
      b.quantity = qty(b.quantity + Number(line.quantity));
      b.cost = money(b.cost + Number(line.quantity) * Number(line.unitCost));
      bought.set(name, b);
    }
  }

  const cashIn = (type: 'IN' | 'OUT') => sum(cashMoves.filter((m) => m.type === type));
  const byTotal = <T extends { total: number }>(rows: Iterable<T>) => [...rows].sort((a, b) => b.total - a.total);

  return {
    overview: {
      sales: sales.length,
      total: taken,
      average: sales.length ? money(taken / sales.length) : 0,
      discounts: money(discounts),
      refunds: money(returns.reduce((n, r) => n + Number(r.total), 0)),
      previous,
    },
    profit: {
      revenue,
      cost,
      grossProfit: money(revenue - cost),
      margin: revenue > 0 ? money(((revenue - cost) / revenue) * 100) : 0,
      expenses: spent,
      netProfit: money(revenue - cost - spent),
      // Sold without a recorded cost, so the margin on it reads too high.
      uncosted: money(productRows.reduce((n, p) => n + p.uncosted, 0)),
    },
    products: productRows,
    categories: [...categories.values()].sort((a, b) => b.revenue - a.revenue),
    tax: [...taxes.entries()].map(([rate, t]) => ({ rate, taxable: money(t.taxable), tax: money(t.tax) })).sort((a, b) => a.rate - b.rate),
    cash: {
      sales: money(sales.reduce((n, s) => n + sum(s.payments.filter((p) => p.method === 'CASH')) - Number(s.balance), 0)),
      customerPayments: sum(customerPaid),
      paidIn: cashIn('IN'),
      refunds: money(returns.filter((r) => r.refundMethod === 'CASH').reduce((n, r) => n + Number(r.total), 0)),
      expenses: sum(expenses.filter((e) => e.paymentMethod === 'CASH')),
      supplierPayments: sum(supplierPaid),
      paidOut: cashIn('OUT'),
    },
    methods: Object.fromEntries(Object.entries(methods).map(([k, v]) => [k, money(v)])),
    staff: byTotal([...staff.entries()].map(([name, s]) => ({ name, sales: s.sales, total: money(s.total), discounts: money(s.discounts), refunds: money(s.refunds) }))),
    shifts: shifts.map((s) => ({
      name: s.user.name,
      openedAt: s.openedAt,
      closedAt: s.closedAt,
      expected: s.expectedCash === null ? null : Number(s.expectedCash),
      counted: s.countedCash === null ? null : Number(s.countedCash),
    })),
    customers: byTotal(Object.entries(customers).map(([name, total]) => ({ name, total: money(total) }))),
    suppliers: byTotal(suppliers.values()),
    branches,
    bought: [...bought.values()].sort((a, b) => b.cost - a.cost),
    days: [...days.entries()].sort().map(([date, d]) => ({ date, count: d.count, total: money(d.total) })),
    hours: hours.map((h, hour) => ({ hour, count: h.count, total: money(h.total) })),
    stockMovements: movements.map((m) => ({ type: m.type, count: m._count, quantity: qty(Number(m._sum.quantity)) })),
  };
}
