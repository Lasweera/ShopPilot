import { analyse } from './analysis';
import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';

import { money, qty } from '../common/money';

@Injectable()
export class ReportsService {
  constructor(private prisma: PrismaService) {}

  async salesSummary(businessId: string, from?: string, to?: string) {
    const where = {
      businessId,
      ...(from || to ? { createdAt: { ...(from ? { gte: new Date(from) } : {}), ...(to ? { lte: new Date(to) } : {}) } } : {}),
    };

    const sales = await this.prisma.sale.findMany({
      where,
      include: { payments: true, order: { select: { items: { select: { discount: true } } } } },
    });

    const totalSales = sales.length;
    const totalRevenue = sales.reduce((sum, s) => sum + Number(s.total), 0);
    // Bill discounts plus the discounts given on individual lines.
    const totalDiscount = sales.reduce(
      (sum, s) => sum + Number(s.discount) + s.order.items.reduce((n, l) => n + Number(l.discount), 0),
      0,
    );

    const byMethod: Record<string, number> = {};
    for (const sale of sales) {
      for (const payment of sale.payments) {
        byMethod[payment.method] = (byMethod[payment.method] ?? 0) + Number(payment.amount);
      }
      // Payments record what was tendered; the change went back out as cash.
      if (Number(sale.balance) > 0) byMethod.CASH = (byMethod.CASH ?? 0) - Number(sale.balance);
    }

    // Refunds count on the day the money went back, not the day of the sale.
    const returns = await this.prisma.saleReturn.findMany({ where });
    const totalRefunds = returns.reduce((sum, r) => sum + Number(r.total), 0);
    for (const r of returns) {
      byMethod[r.refundMethod] = (byMethod[r.refundMethod] ?? 0) - Number(r.total);
    }

    const expenses = await this.prisma.expense.findMany({
      where: { businessId, ...(where.createdAt ? { date: where.createdAt } : {}) },
    });

    return {
      totalExpenses: money(expenses.reduce((sum, e) => sum + Number(e.amount), 0)),
      totalSales,
      totalRevenue: money(totalRevenue),
      totalDiscount: money(totalDiscount),
      totalRefunds: money(totalRefunds),
      refundCount: returns.length,
      revenueByPaymentMethod: Object.fromEntries(Object.entries(byMethod).map(([k, v]) => [k, money(v)])),
    };
  }

  // Each item has its own minimum, compared against its total across batches.
  async lowStock(businessId: string, threshold?: number, branchId = '') {
    const items = await this.prisma.item.findMany({
      where: { businessId, archivedAt: null, variants: { none: {} } },
      select: { id: true, name: true, minStock: true, unit: true, inventory: { where: { branchId }, select: { stock: true } } },
    });
    return items
      .map((i) => ({
        itemId: i.id,
        item: { name: i.name },
        unit: i.unit,
        minStock: Number(i.minStock),
        stock: qty(i.inventory.reduce((n, b) => n + Number(b.stock), 0)),
      }))
      .filter((i) => i.stock <= (threshold ?? i.minStock))
      .sort((a, b) => a.stock - b.stock);
  }

  async expiringSoon(businessId: string, days = 7, branchId = '') {
    const cutoff = new Date();
    cutoff.setDate(cutoff.getDate() + days);
    return this.prisma.inventory.findMany({
      where: { businessId, branchId, expireDate: { lte: cutoff, gte: new Date() } },
      include: { item: { select: { name: true } } },
      orderBy: { expireDate: 'asc' },
    });
  }

  /** What the stock on the shelves cost, and what it would sell for. Each batch is valued at its own cost. */
  async valuation(businessId: string, branchId = '') {
    const items = await this.prisma.item.findMany({
      where: { businessId },
      select: { id: true, name: true, category: true, basePrice: true, inventory: { where: { branchId }, select: { stock: true, purchasePrice: true } } },
    });
    const rows = items
      .map((i) => {
        const units = qty(i.inventory.reduce((n, b) => n + Number(b.stock), 0));
        return {
          itemId: i.id,
          name: i.name,
          category: i.category,
          stock: units,
          cost: money(i.inventory.reduce((n, b) => n + Number(b.stock) * Number(b.purchasePrice), 0)),
          retail: money(units * Number(i.basePrice)),
        };
      })
      .filter((r) => r.stock > 0)
      .sort((a, b) => b.cost - a.cost);
    return { cost: money(rows.reduce((n, r) => n + r.cost, 0)), retail: money(rows.reduce((n, r) => n + r.retail, 0)), items: rows };
  }

  analyse(businessId: string, from?: string, to?: string, tzOffset?: number) {
    return analyse(this.prisma, businessId, from, to, tzOffset);
  }

  /** What customers owe the shop, and what the shop owes suppliers. */
  async balances(businessId: string) {
    const [customers, sales, returns, paid, suppliers, bought, payments, sentBack] = await Promise.all([
      this.prisma.customer.findMany({ where: { businessId }, select: { id: true, name: true } }),
      this.prisma.payment.findMany({ where: { method: 'CREDIT', sale: { businessId } }, select: { amount: true, sale: { select: { order: { select: { customerId: true } } } } } }),
      this.prisma.saleReturn.findMany({ where: { businessId, refundMethod: 'CREDIT' }, select: { total: true, sale: { select: { order: { select: { customerId: true } } } } } }),
      this.prisma.customerPayment.findMany({ where: { businessId }, select: { customerId: true, amount: true } }),
      this.prisma.supplier.findMany({ where: { businessId }, select: { id: true, name: true } }),
      this.prisma.purchase.findMany({ where: { businessId }, select: { supplierId: true, totalAmount: true } }),
      this.prisma.supplierPayment.findMany({ where: { businessId }, select: { supplierId: true, amount: true } }),
      this.prisma.purchaseReturn.findMany({ where: { businessId }, select: { supplierId: true, total: true } }),
    ]);
    const owed: Record<string, number> = {};
    const move = (id: string | null | undefined, amount: number) => id && (owed[id] = (owed[id] ?? 0) + amount);
    for (const p of sales) move(p.sale.order.customerId, Number(p.amount));
    for (const r of returns) move(r.sale.order.customerId, -Number(r.total));
    for (const p of paid) move(p.customerId, -Number(p.amount));
    for (const p of bought) move(p.supplierId, Number(p.totalAmount));
    for (const p of payments) move(p.supplierId, -Number(p.amount));
    for (const r of sentBack) move(r.supplierId, -Number(r.total));
    const list = (rows: { id: string; name: string }[]) =>
      rows.map((r) => ({ name: r.name, balance: money(owed[r.id] ?? 0) })).filter((r) => r.balance !== 0).sort((a, b) => b.balance - a.balance);
    const all = list(customers);
    const receivable = all.filter((c) => c.balance > 0);
    const payable = list(suppliers);
    return {
      receivable,
      payable,
      receivableTotal: money(receivable.reduce((n, r) => n + r.balance, 0)),
      payableTotal: money(payable.reduce((n, r) => n + r.balance, 0)),
      storeCreditTotal: money(all.reduce((n, c) => n + Math.max(0, -c.balance), 0)),
    };
  }
}
