import { money, qty } from '../common/money';
import { PrismaService } from '../prisma/prisma.service';
import { analyse } from '../reports/analysis';
import { ReportsService } from '../reports/reports.service';

const DAY = 86400000;
const ago = (days: number) => new Date(Date.now() - days * DAY);

/** Midnight at the till, `back` days ago, as an instant. */
export function localDay(tzOffset: number, back = 0) {
  const shifted = new Date(Date.now() + tzOffset * 60000);
  return new Date(Date.UTC(shifted.getUTCFullYear(), shifted.getUTCMonth(), shifted.getUTCDate() - back) - tzOffset * 60000);
}

/** Every product at one shop: what is there, what sold, what it cost. */
async function stockView(db: PrismaService, businessId: string, branchId: string, days: number) {
  const [items, sold] = await Promise.all([
    db.item.findMany({
      where: { businessId, archivedAt: null },
      include: { inventory: { where: { branchId } } },
    }),
    db.orderItem.findMany({
      where: { itemId: { not: null }, order: { businessId, sale: { branchId, createdAt: { gte: ago(days) } } } },
      select: { itemId: true, quantity: true },
    }),
  ]);
  const bySale = new Map<string, number>();
  for (const l of sold) bySale.set(l.itemId!, (bySale.get(l.itemId!) ?? 0) + Number(l.quantity));
  return items.map((item) => ({
    item,
    stock: qty(item.inventory.reduce((n, b) => n + Number(b.stock), 0)),
    value: money(item.inventory.reduce((n, b) => n + Number(b.stock) * Number(b.purchasePrice), 0)),
    sold: qty(bySale.get(item.id) ?? 0),
  }));
}

/**
 * What to order. Enough to last the supplier's delivery time plus `cover` days
 * at the rate of the last 30 days, on top of the minimum stock as a buffer,
 * less what is already here or on order.
 */
export async function reorder(db: PrismaService, businessId: string, branchId: string, cover = 14) {
  const [rows, orders, bought] = await Promise.all([
    stockView(db, businessId, branchId, 30),
    db.purchaseOrder.findMany({ where: { businessId, status: { in: ['DRAFT', 'ORDERED', 'PARTIALLY_RECEIVED'] } }, include: { lines: true } }),
    db.purchaseItem.findMany({
      where: { purchase: { businessId } },
      include: { inventory: { select: { itemId: true } }, purchase: { include: { supplier: true } } },
      orderBy: { createdAt: 'desc' },
      take: 2000,
    }),
  ]);
  const coming = new Map<string, number>();
  for (const o of orders) {
    for (const l of o.lines) coming.set(l.itemId, (coming.get(l.itemId) ?? 0) + Math.max(0, Number(l.quantity) - Number(l.received)));
  }
  const last = new Map<string, (typeof bought)[number]>();
  for (const b of bought) if (!last.has(b.inventory.itemId)) last.set(b.inventory.itemId, b);

  return rows
    .map(({ item, stock, sold }) => {
      const from = last.get(item.id);
      const supplier = from?.purchase.supplier;
      const leadDays = supplier?.leadDays ?? 7;
      const perDay = sold / 30;
      const safety = Number(item.minStock);
      const onOrder = qty(coming.get(item.id) ?? 0);
      const reorderAt = perDay * leadDays + safety;
      const need = perDay * (leadDays + cover) + safety - stock - onOrder;
      return {
        itemId: item.id,
        itemName: item.name,
        unit: item.unit,
        stock,
        onOrder,
        sold30: sold,
        perDay: Math.round(perDay * 100) / 100,
        leadDays,
        leadKnown: supplier?.leadDays != null,
        safety,
        suggested: Math.ceil(need),
        unitCost: from ? Number(from.unitCost) : Number(item.costPrice ?? 0),
        supplierId: supplier?.id ?? null,
        supplierName: supplier?.name ?? null,
        due: stock + onOrder <= reorderAt && need >= 1,
        daysLeft: perDay > 0 ? Math.floor(stock / perDay) : null,
      };
    })
    .filter((r) => r.due)
    .sort((a, b) => (a.daysLeft ?? 9999) - (b.daysLeft ?? 9999));
}

/** Stock that has barely moved in `days`: two or more years' worth at that rate. */
export async function slowStock(db: PrismaService, businessId: string, branchId: string, days = 60) {
  const rows = await stockView(db, businessId, branchId, days);
  const items = rows
    .filter((r) => r.stock > 0 && r.item.createdAt < ago(Math.min(days, 14)) && (r.sold === 0 || (r.stock / r.sold) * days > 730))
    .map((r) => ({ itemId: r.item.id, itemName: r.item.name, stock: r.stock, sold: r.sold, value: r.value, dead: r.sold === 0 }))
    .sort((a, b) => b.value - a.value);
  return { days, value: money(items.reduce((n, i) => n + i.value, 0)), items };
}

/** Batches that will not sell out before they expire, at the last 30 days' rate. */
export async function expiryRisk(db: PrismaService, businessId: string, branchId: string, horizon = 60) {
  const rows = await stockView(db, businessId, branchId, 30);
  const out: { itemId: string; itemName: string; batchNumber: string; expireDate: Date; stock: number; atRisk: number; value: number; daysLeft: number }[] = [];
  for (const { item, sold } of rows) {
    const perDay = sold / 30;
    // Older batches are sold first, so later ones wait behind them.
    let ahead = 0;
    for (const b of item.inventory.filter((b) => b.expireDate && Number(b.stock) > 0).sort((a, c) => +a.expireDate! - +c.expireDate!)) {
      const stock = Number(b.stock);
      const daysLeft = Math.ceil((+b.expireDate! - Date.now()) / DAY);
      const canSell = Math.max(0, perDay * Math.max(0, daysLeft) - ahead);
      const atRisk = qty(Math.max(0, stock - canSell));
      ahead += Math.min(stock, canSell);
      if (daysLeft <= horizon && atRisk > 0) {
        out.push({ itemId: item.id, itemName: item.name, batchNumber: b.batchNumber, expireDate: b.expireDate!, stock, atRisk, value: money(atRisk * Number(b.purchasePrice)), daysLeft });
      }
    }
  }
  return out.sort((a, b) => a.daysLeft - b.daysLeft);
}

/** Things worth a second look. They are signals, not proof that anything is wrong. */
export async function alerts(db: PrismaService, businessId: string, days = 7) {
  const since = ago(days);
  const [sales, returns, adjustments, shifts] = await Promise.all([
    db.sale.findMany({ where: { businessId, createdAt: { gte: ago(30) } }, include: { order: { include: { staff: { select: { name: true } }, items: true } } } }),
    db.saleReturn.findMany({ where: { businessId, createdAt: { gte: ago(30) } }, include: { user: { select: { name: true } } } }),
    db.stockMovement.findMany({
      where: { businessId, createdAt: { gte: since }, type: { in: ['ADJUSTMENT', 'DAMAGE', 'COUNT'] as never }, quantity: { lt: 0 } },
      include: { item: { select: { name: true, basePrice: true } }, user: { select: { name: true } } },
    }),
    db.shift.findMany({ where: { businessId, closedAt: { gte: since } }, include: { user: { select: { name: true } } } }),
  ]);
  const out: { type: string; severity: 'high' | 'medium'; title: string; detail: string; at: Date }[] = [];

  for (const s of sales) {
    if (s.createdAt < since) continue;
    const off = Number(s.discount) + s.order.items.reduce((n, l) => n + Number(l.discount), 0);
    const before = Number(s.total) + off;
    if (before > 0 && off / before >= 0.25) {
      out.push({ type: 'DISCOUNT', severity: off / before >= 0.5 ? 'high' : 'medium', title: `${Math.round((off / before) * 100)}% discount on ${s.invoiceNumber ?? 'a sale'}`, detail: `${money(off).toFixed(2)} off by ${s.order.staff?.name ?? 'unknown'}`, at: s.createdAt });
    }
  }

  // More refunds by one person this period than their usual rate.
  const people = new Map<string, { recent: number; month: number; value: number; last: Date }>();
  for (const r of returns) {
    const name = r.user?.name ?? 'Unknown';
    const p = people.get(name) ?? { recent: 0, month: 0, value: 0, last: r.createdAt };
    p.month++;
    if (r.createdAt >= since) {
      p.recent++;
      p.value += Number(r.total);
      if (r.createdAt > p.last) p.last = r.createdAt;
    }
    people.set(name, p);
  }
  for (const [name, p] of people) {
    const usual = ((p.month - p.recent) / (30 - days)) * days;
    if (p.recent >= 3 && p.recent > usual * 2) {
      out.push({ type: 'REFUNDS', severity: 'medium', title: `${p.recent} refunds by ${name}`, detail: `${money(p.value).toFixed(2)} in ${days} days; usually about ${qty(Math.round(usual * 10) / 10)}`, at: p.last });
    }
  }

  for (const m of adjustments) {
    const value = Math.abs(Number(m.quantity)) * Number(m.item.basePrice);
    if (Math.abs(Number(m.quantity)) >= 10 || value >= 1000) {
      out.push({ type: 'STOCK', severity: value >= 5000 ? 'high' : 'medium', title: `${qty(Math.abs(Number(m.quantity)))} × ${m.item.name} removed`, detail: `${m.reason ?? m.type} by ${m.user?.name ?? 'unknown'}, ${money(value).toFixed(2)} at selling price`, at: m.createdAt });
    }
  }

  for (const s of shifts) {
    const diff = money(Number(s.countedCash) - Number(s.expectedCash));
    if (diff !== 0) {
      out.push({ type: 'CASH', severity: Math.abs(diff) >= 500 ? 'high' : 'medium', title: `Drawer ${diff < 0 ? 'short' : 'over'} by ${Math.abs(diff).toFixed(2)}`, detail: `${s.user.name}'s shift${s.note ? `: ${s.note}` : ''}`, at: s.closedAt! });
    }
  }
  return out.sort((a, b) => +b.at - +a.at);
}

/** Yesterday and today at a glance. */
export async function briefing(db: PrismaService, businessId: string, branchId: string, tzOffset: number) {
  const today = localDay(tzOffset);
  const [now, before, order, expiring, unusual] = await Promise.all([
    analyse(db, businessId, today.toISOString(), undefined, tzOffset),
    analyse(db, businessId, localDay(tzOffset, 1).toISOString(), new Date(+today - 1).toISOString(), tzOffset),
    reorder(db, businessId, branchId),
    expiryRisk(db, businessId, branchId, 14),
    alerts(db, businessId, 1),
  ]);
  const day = (r: Awaited<ReturnType<typeof analyse>>) => ({
    sales: r.overview.sales,
    total: r.overview.total,
    grossProfit: r.profit.grossProfit,
    margin: r.profit.margin,
    expenses: r.profit.expenses,
    refunds: r.overview.refunds,
    best: r.products[0]?.name ?? null,
  });
  return {
    today: day(now),
    yesterday: day(before),
    reorder: order.slice(0, 5).map((r) => r.itemName),
    reorderCount: order.length,
    expiring: expiring.length,
    unusual: unusual.slice(0, 5).map((a) => a.title),
  };
}

/** A few plain indicators, each with its reason and what to check. */
export async function health(db: PrismaService, businessId: string, branchId: string) {
  const from = ago(30).toISOString();
  const [month, earlier, order, slow, balances] = await Promise.all([
    analyse(db, businessId, from),
    analyse(db, businessId, ago(60).toISOString(), from),
    reorder(db, businessId, branchId),
    slowStock(db, businessId, branchId),
    new ReportsService(db).balances(businessId),
  ]);
  type Status = 'good' | 'watch' | 'act' | 'unknown';
  const out: { name: string; status: Status; reason: string; check: string }[] = [];
  const add = (name: string, status: Status, reason: string, check: string) => out.push({ name, status, reason, check });

  const now = month.overview.total;
  const then = earlier.overview.total;
  if (then <= 0) add('Sales trend', 'unknown', 'Not enough history to compare two 30-day periods.', 'Look again next month.');
  else {
    const change = Math.round(((now - then) / then) * 100);
    add('Sales trend', change >= -5 ? 'good' : change >= -20 ? 'watch' : 'act', `Sales are ${Math.abs(change)}% ${change >= 0 ? 'up' : 'down'} on the previous 30 days (${now.toFixed(2)} against ${then.toFixed(2)}).`, change >= -5 ? 'Nothing to do.' : 'Check which products and days dropped in Reports.');
  }

  const margin = month.profit.margin;
  if (month.profit.revenue <= 0) add('Gross margin', 'unknown', 'No sales in the last 30 days.', 'Record some sales.');
  else add('Gross margin', margin >= 20 ? 'good' : margin >= 10 ? 'watch' : 'act', `${margin}% of sales before tax is left after the cost of goods.`, margin >= 20 ? 'Nothing to do.' : 'Compare supplier costs with your selling prices.');

  add('Stock availability', order.length === 0 ? 'good' : order.length <= 5 ? 'watch' : 'act', `${order.length} product(s) need ordering.`, order.length ? 'Open the reorder list.' : 'Nothing to do.');
  add('Money tied up', slow.value === 0 ? 'good' : 'watch', `${slow.value.toFixed(2)} of stock has barely moved in ${slow.days} days.`, slow.value ? 'Discount, return or stop reordering it.' : 'Nothing to do.');

  const owed = balances.receivableTotal;
  const share = now > 0 ? owed / now : owed > 0 ? 1 : 0;
  add('Customer credit', share <= 0.1 ? 'good' : share <= 0.3 ? 'watch' : 'act', `Customers owe ${owed.toFixed(2)}.`, share <= 0.1 ? 'Nothing to do.' : 'Follow up on the largest balances.');
  return out;
}

/** What is left to do before the day can be closed. */
export async function dayClose(db: PrismaService, businessId: string, tzOffset: number) {
  const today = localDay(tzOffset);
  const [report, open, closed, approvals, transfers, parked] = await Promise.all([
    analyse(db, businessId, today.toISOString(), undefined, tzOffset),
    db.shift.findMany({ where: { businessId, closedAt: null }, include: { user: { select: { name: true } } } }),
    db.shift.findMany({ where: { businessId, closedAt: { gte: today } }, include: { user: { select: { name: true } } } }),
    db.approvalRequest.count({ where: { businessId, status: 'PENDING', createdAt: { gte: today } } }),
    db.stockTransfer.count({ where: { businessId, status: 'SENT' } }),
    db.order.count({ where: { businessId, status: 'OPEN', createdAt: { gte: today } } }),
  ]);
  const differences = closed
    .map((s) => ({ name: s.user.name, difference: money(Number(s.countedCash) - Number(s.expectedCash)), note: s.note || s.varianceReason }))
    .filter((s) => s.difference !== 0);
  const checks = [
    { label: 'Cash shifts closed', done: open.length === 0, detail: open.length ? `Still open: ${open.map((s) => s.user.name).join(', ')}` : `${closed.length} closed today` },
    { label: 'Drawer counts match', done: differences.every((d) => d.note), detail: differences.length ? differences.map((d) => `${d.name} ${d.difference > 0 ? '+' : ''}${d.difference.toFixed(2)}${d.note ? ` (${d.note})` : ', not explained'}`).join('; ') : 'No differences' },
    { label: 'No approvals waiting', done: approvals === 0, detail: `${approvals} waiting` },
    { label: 'No unfinished sales', done: parked === 0, detail: `${parked} order(s) not checked out` },
    { label: 'No goods in transit', done: transfers === 0, detail: `${transfers} transfer(s) on the way` },
  ];
  return {
    checks,
    summary: {
      sales: report.overview.sales,
      total: report.overview.total,
      grossProfit: report.profit.grossProfit,
      expenses: report.profit.expenses,
      refunds: report.overview.refunds,
      methods: report.methods,
      cash: report.cash,
    },
  };
}

/** Everything that changed one product's stock, to explain a count that doesn't match. */
export async function trail(db: PrismaService, businessId: string, branchId: string, itemId: string, days = 30) {
  const movements = await db.stockMovement.findMany({
    where: { businessId, itemId, createdAt: { gte: ago(days) }, inventory: { branchId } },
    include: { user: { select: { name: true } } },
    orderBy: { createdAt: 'desc' },
  });
  const totals: Record<string, number> = {};
  for (const m of movements) totals[m.type] = qty((totals[m.type] ?? 0) + Number(m.quantity));
  return {
    days,
    totals,
    movements: movements.map((m) => ({ type: m.type, quantity: Number(m.quantity), batchNumber: m.batchNumber, reason: m.reason, userName: m.user?.name ?? null, createdAt: m.createdAt })),
  };
}

/** The first things a new shop should do. */
export async function setup(db: PrismaService, businessId: string) {
  const where = { businessId };
  const [business, items, stock, sales, staff] = await Promise.all([
    db.business.findUniqueOrThrow({ where: { id: businessId } }),
    db.item.count({ where }),
    db.inventory.count({ where }),
    db.sale.count({ where }),
    db.user.count({ where }),
  ]);
  return [
    { key: 'details', label: 'Add your address and phone for receipts', done: !!(business.address && business.phone) },
    { key: 'money', label: 'Set your currency and tax', done: business.currencySymbol !== '' },
    { key: 'products', label: 'Add or import your products', done: items > 0 },
    { key: 'stock', label: 'Enter your opening stock', done: stock > 0 },
    { key: 'sale', label: 'Make your first sale', done: sales > 0 },
    { key: 'staff', label: 'Add your staff (optional)', done: staff > 1 },
  ];
}
