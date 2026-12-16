import { assertNotBundle } from '../items/bundles';
import { dues } from '../common/dues';
import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { money, qty, sum } from '../common/money';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from '../stock/movements';
import { PurchaseOrderDto, PurchaseReturnDto, SupplierPaymentDto } from './purchasing.dto';

const ORDER_INCLUDE = {
  supplier: { select: { name: true, phone: true, email: true } },
  lines: { include: { item: { select: { name: true, unit: true, trackSerial: true } } } },
  receipts: { select: { id: true, totalAmount: true, invoiceNumber: true, createdAt: true } },
};

@Injectable()
export class PurchasingService {
  constructor(private prisma: PrismaService) {}

  // ---- Purchase orders ----

  orders(businessId: string) {
    return this.prisma.purchaseOrder.findMany({
      where: { businessId },
      include: ORDER_INCLUDE,
      orderBy: { createdAt: 'desc' },
      take: 200,
    });
  }

  async saveOrder(user: AuthUser, dto: PurchaseOrderDto, id?: string) {
    const { businessId } = user;
    await this.supplier(businessId, dto.supplierId);
    const ids = [...new Set(dto.lines.map((l) => l.itemId))];
    const found = await this.prisma.item.count({ where: { id: { in: ids }, businessId } });
    if (found !== ids.length) throw new BadRequestException('A product on this order was not found');
    await assertNotBundle(this.prisma, businessId, ids);

    const data = {
      supplierId: dto.supplierId,
      note: dto.note,
      expectedAt: dto.expectedAt ? new Date(dto.expectedAt) : null,
      status: dto.ordered ? ('ORDERED' as const) : ('DRAFT' as const),
    };
    return this.prisma.$transaction(async (tx) => {
      if (id) {
        const existing = await this.order(tx, businessId, id);
        if (existing.status !== 'DRAFT') throw new BadRequestException('Only a draft order can be changed');
        await tx.purchaseOrderLine.deleteMany({ where: { orderId: id } });
        return tx.purchaseOrder.update({ where: { id }, data: { ...data, lines: { create: dto.lines } }, include: ORDER_INCLUDE });
      }
      // Numbered per business; the lock stops two orders taking the same number.
      await tx.$queryRaw`SELECT id FROM "Business" WHERE id = ${businessId} FOR UPDATE`;
      const last = await tx.purchaseOrder.findFirst({ where: { businessId }, orderBy: { number: 'desc' } });
      return tx.purchaseOrder.create({
        data: { ...data, businessId, number: (last?.number ?? 0) + 1, lines: { create: dto.lines } },
        include: ORDER_INCLUDE,
      });
    });
  }

  async setStatus(user: AuthUser, id: string, status: 'ORDERED' | 'CANCELLED') {
    const order = await this.order(this.prisma, user.businessId, id);
    const allowed = status === 'ORDERED' ? ['DRAFT'] : ['DRAFT', 'ORDERED', 'PARTIALLY_RECEIVED'];
    if (!allowed.includes(order.status)) throw new BadRequestException(`This order is ${order.status.toLowerCase()}`);
    await audit(this.prisma, user, 'PURCHASE_ORDER', `Order ${order.number} ${status.toLowerCase()}`, id);
    return this.prisma.purchaseOrder.update({ where: { id }, data: { status }, include: ORDER_INCLUDE });
  }

  // ---- Supplier account ----

  async supplierAccount(businessId: string, id: string) {
    const supplier = await this.supplier(businessId, id);
    const [purchases, payments, returns] = await Promise.all([
      this.prisma.purchase.findMany({ where: { supplierId: id } }),
      this.prisma.supplierPayment.findMany({ where: { supplierId: id } }),
      this.prisma.purchaseReturn.findMany({ where: { supplierId: id } }),
    ]);
    let balance = 0;
    const statement = [
      ...purchases.map((p) => ({ type: 'PURCHASE', date: p.createdAt, detail: p.invoiceNumber ?? '', change: Number(p.totalAmount) })),
      ...payments.map((p) => ({ type: 'PAYMENT', date: p.createdAt, detail: p.note ?? '', change: -Number(p.amount) })),
      ...returns.map((r) => ({ type: 'RETURN', date: r.createdAt, detail: r.summary, change: -Number(r.total) })),
    ]
      .sort((a, b) => a.date.getTime() - b.date.getTime())
      .map((e) => ({ ...e, balance: (balance = money(balance + e.change)) }))
      .reverse();
    const charges = purchases.map((x) => ({ date: x.invoiceDate ?? x.createdAt, amount: Number(x.totalAmount), due: x.dueDate, label: x.invoiceNumber ?? '' }));
    const settled = money([...payments.map((x) => Number(x.amount)), ...returns.map((x) => Number(x.total))].reduce((n, a) => n + a, 0));
    const { overdue, dueDate, open } = dues(charges, settled, supplier.termDays);
    return { ...supplier, overdue, dueDate, openInvoices: open, balance, statement };
  }

  /** What is owed to each supplier that has any history. */
  async supplierBalances(businessId: string) {
    const [bought, paid, returned] = await Promise.all([
      this.prisma.purchase.groupBy({ by: ['supplierId'], where: { businessId }, _sum: { totalAmount: true } }),
      this.prisma.supplierPayment.groupBy({ by: ['supplierId'], where: { businessId }, _sum: { amount: true } }),
      this.prisma.purchaseReturn.groupBy({ by: ['supplierId'], where: { businessId }, _sum: { total: true } }),
    ]);
    const out: Record<string, number> = {};
    for (const b of bought) out[b.supplierId] = Number(b._sum.totalAmount);
    for (const p of paid) out[p.supplierId] = money((out[p.supplierId] ?? 0) - Number(p._sum.amount));
    for (const r of returned) out[r.supplierId] = money((out[r.supplierId] ?? 0) - Number(r._sum.total));
    return out;
  }

  /** Past-due amounts, for the suppliers that have any. */
  async supplierOverdue(businessId: string) {
    const out: Record<string, number> = {};
    for (const p of (await this.payables(businessId)).items) {
      if (p.status === 'OVERDUE') out[p.supplierId] = money((out[p.supplierId] ?? 0) + p.open);
    }
    return out;
  }

  /**
   * Every unpaid invoice that has a pay-by date (its own, or the supplier's usual days to pay), soonest first,
   * with what is overdue and what falls due in the next seven days.
   */
  async payables(businessId: string, now = new Date()) {
    const suppliers = await this.prisma.supplier.findMany({
      where: { businessId, OR: [{ termDays: { not: null } }, { purchases: { some: { dueDate: { not: null } } } }] },
      select: { id: true, name: true },
    });
    const soon = now.getTime() + 7 * 86400000;
    const items: { supplierId: string; supplierName: string; invoice: string; date: Date; due: Date; amount: number; open: number; status: 'OVERDUE' | 'DUE_SOON' | 'LATER' }[] = [];
    for (const s of suppliers) {
      const { openInvoices } = await this.supplierAccount(businessId, s.id);
      for (const o of openInvoices) {
        items.push({ supplierId: s.id, supplierName: s.name, invoice: o.label, date: o.date, due: o.due, amount: o.amount, open: o.open, status: o.due < now ? 'OVERDUE' : o.due.getTime() <= soon ? 'DUE_SOON' : 'LATER' });
      }
    }
    items.sort((a, b) => a.due.getTime() - b.due.getTime());
    const total = (st: string) => money(items.filter((i) => i.status === st).reduce((n, i) => n + i.open, 0));
    return { overdue: total('OVERDUE'), dueSoon: total('DUE_SOON'), items };
  }

  async pay(user: AuthUser, supplierId: string, dto: SupplierPaymentDto) {
    const { businessId } = user;
    const supplier = await this.supplier(businessId, supplierId);
    await this.prisma.$transaction(async (tx) => {
      await tx.$queryRaw`SELECT id FROM "Supplier" WHERE id = ${supplierId} FOR UPDATE`;
      const where = { supplierId_clientRef: { supplierId, clientRef: dto.clientRef } };
      if (await tx.supplierPayment.findUnique({ where })) return;
      await tx.supplierPayment.create({ data: { ...dto, businessId, supplierId } });
      await audit(tx, user, 'SUPPLIER_PAYMENT', `Paid ${dto.amount} to ${supplier.name}`, supplierId);
    });
    return this.supplierAccount(businessId, supplierId);
  }

  async sendBack(user: AuthUser, dto: PurchaseReturnDto) {
    const { businessId } = user;
    const supplier = await this.supplier(businessId, dto.supplierId);
    await this.prisma.$transaction(async (tx) => {
      await tx.$queryRaw`SELECT id FROM "Supplier" WHERE id = ${dto.supplierId} FOR UPDATE`;
      const where = { supplierId_clientRef: { supplierId: dto.supplierId, clientRef: dto.clientRef } };
      if (await tx.purchaseReturn.findUnique({ where })) return;

      let total = 0;
      const parts: string[] = [];
      for (const line of dto.lines) {
        const batch = await tx.inventory.findFirst({
          where: { id: line.inventoryId, businessId },
          include: { item: { select: { name: true } } },
        });
        if (!batch) throw new NotFoundException('Inventory batch not found');
        const taken = await tx.inventory.updateMany({
          where: { id: batch.id, stock: { gte: line.quantity } },
          data: { stock: { decrement: line.quantity } },
        });
        if (taken.count === 0) throw new BadRequestException(`Only ${Number(batch.stock)} of ${batch.item.name} left`);
        await recordMovement(tx, { businessId, batch, type: 'PURCHASE_RETURN', quantity: -line.quantity, reason: dto.reason, userId: user.userId });
        total += line.quantity * Number(batch.purchasePrice);
        parts.push(`${qty(line.quantity)} x ${batch.item.name}`);
      }
      await tx.purchaseReturn.create({
        data: {
          businessId,
          supplierId: dto.supplierId,
          total: money(total),
          reason: dto.reason,
          summary: parts.join(', ').slice(0, 300),
          clientRef: dto.clientRef,
        },
      });
      await audit(tx, user, 'PURCHASE_RETURN', `Returned ${money(total)} to ${supplier.name}: ${dto.reason}`, dto.supplierId);
    });
    return this.supplierAccount(businessId, dto.supplierId);
  }

  // ---- Prices ----

  /** What an item has cost, newest first, and how each supplier compares. */
  async costs(businessId: string, itemId: string) {
    if (!(await this.prisma.item.findFirst({ where: { id: itemId, businessId }, select: { id: true } }))) throw new NotFoundException('Product not found');
    const rows = await this.prisma.purchaseItem.findMany({
      where: { inventory: { itemId }, purchase: { businessId } },
      include: { purchase: { include: { supplier: true } } },
      orderBy: { createdAt: 'desc' },
      take: 200,
    });
    const history = rows.map((r) => ({
      date: r.createdAt,
      supplierId: r.purchase.supplierId,
      supplierName: r.purchase.supplier.name,
      quantity: Number(r.quantity),
      unitCost: Number(r.unitCost),
    }));
    const suppliers = [...new Set(history.map((h) => h.supplierId))].map((id) => {
      const mine = history.filter((h) => h.supplierId === id);
      const supplier = rows.find((r) => r.purchase.supplierId === id)!.purchase.supplier;
      const units = mine.reduce((n, h) => n + h.quantity, 0);
      return {
        supplierId: id,
        supplierName: supplier.name,
        lastCost: mine[0].unitCost,
        lowestCost: Math.min(...mine.map((h) => h.unitCost)),
        averageCost: money(mine.reduce((n, h) => n + h.unitCost * h.quantity, 0) / units),
        leadDays: supplier.leadDays,
        terms: supplier.terms,
        purchases: mine.length,
      };
    });
    return { history, suppliers: suppliers.sort((a, b) => a.lastCost - b.lastCost) };
  }

  private async supplier(businessId: string, id: string) {
    const supplier = await this.prisma.supplier.findFirst({ where: { id, businessId } });
    if (!supplier) throw new NotFoundException('Supplier not found');
    return supplier;
  }

  private async order(db: Prisma.TransactionClient, businessId: string, id: string) {
    const order = await db.purchaseOrder.findFirst({ where: { id, businessId }, include: { lines: true } });
    if (!order) throw new NotFoundException('Purchase order not found');
    return order;
  }
}
