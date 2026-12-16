import { withRoleLimits } from '../staff/role-limits';
import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from '../stock/movements';
import { money, qty, sum } from '../common/money';
import { audit } from '../common/audit';
import { requireApproval } from '../common/approvals';
import { CreateReturnDto } from './returns.dto';

const SALE_INCLUDE = {
  payments: true,
  order: { include: { items: { include: { item: { select: { name: true } } } } } },
  returns: { include: { lines: true, user: { select: { name: true } } }, orderBy: { createdAt: 'asc' as const } },
};

type SaleWithReturns = Prisma.SaleGetPayload<{ include: typeof SALE_INCLUDE }>;

@Injectable()
export class ReturnsService {
  constructor(private prisma: PrismaService) {}

  /** The last month's sales (up to 60), each as `forOrder` would show it, plus enough to find it again. */
  async recent(businessId: string) {
    const sales = await this.prisma.sale.findMany({
      where: { businessId, createdAt: { gte: new Date(Date.now() - 30 * 86400000) } },
      include: { ...SALE_INCLUDE, order: { include: { items: { include: { item: { select: { name: true } } } }, customer: { select: { name: true } } } } },
      orderBy: { createdAt: 'desc' },
      take: 60,
    });
    return sales.map((s) => ({
      ...this.view(s as unknown as SaleWithReturns),
      invoiceNumber: s.invoiceNumber,
      createdAt: s.createdAt,
      customerName: (s.order as { customer?: { name: string } | null }).customer?.name ?? null,
      itemCount: s.order.items.length,
      words: s.order.items.map((i) => i.item?.name ?? i.name).join(' '),
    }));
  }

  /** What was sold, what has already come back, and what each line is worth. */
  async forOrder(businessId: string, orderId: string) {
    return this.view(await this.findSale(this.prisma, businessId, orderId));
  }

  async create(user: AuthUser, dto: CreateReturnDto) {
    const { businessId } = user;
    const business = withRoleLimits(user, await this.prisma.business.findUniqueOrThrow({ where: { id: businessId } }));

    return this.prisma.$transaction(async (tx) => {
      // One return at a time per sale, so two tills can't both refund the last unit.
      await tx.$queryRaw`SELECT id FROM "Sale" WHERE "orderId" = ${dto.orderId} FOR UPDATE`;
      const sale = await this.findSale(tx, businessId, dto.orderId);
      if (sale.returns.some((r) => r.clientRef === dto.clientRef)) return this.view(sale);

      const returned = returnedQuantities(sale);
      const lines = dto.lines.map((line) => {
        const sold = sale.order.items.find((i) => i.id === line.orderItemId);
        if (!sold) throw new BadRequestException('That line is not on this sale');
        const before = returned.get(sold.id) ?? 0;
        const after = qty(before + line.quantity);
        if (after > Number(sold.quantity)) {
          throw new BadRequestException(`Only ${qty(Number(sold.quantity) - before)} of ${sold.item?.name ?? sold.name} can be returned`);
        }
        returned.set(sold.id, after);
        return { sold, ...line, amount: money(refundFor(sale, sold, after) - refundFor(sale, sold, before)) };
      });

      let total = money(lines.reduce((sum, l) => sum + l.amount, 0));
      // Rounding line by line can drift a cent; returning everything refunds exactly what was paid.
      const refunded = money(sale.returns.reduce((sum, r) => sum + Number(r.total), 0));
      const everything = sale.order.items.every((i) => (returned.get(i.id) ?? 0) === Number(i.quantity));
      if (everything) total = money(Number(sale.total) - refunded);

      // Money only goes back the way it could have come in: what was put on
      // account comes off the account, not out of the till.
      const onAccount = sum(sale.payments.filter((p) => p.method === 'CREDIT'));
      const credited = money(
        sale.returns.filter((r) => r.refundMethod === 'CREDIT').reduce((n, r) => n + Number(r.total), 0),
      );
      const withPoints = sum(sale.payments.filter((p) => p.method === 'POINTS'));
      // "Credit" past what is still on account is store credit: the customer's to spend later.
      const offAccount = Math.min(credited, onAccount);
      const moneyLeft = money(Number(sale.total) - onAccount - withPoints - (refunded - offAccount));
      const left =
        dto.refundMethod !== 'CREDIT'
          ? moneyLeft
          : sale.order.customerId
            ? money(onAccount - offAccount + moneyLeft)
            : 0;
      // The part that was paid with points goes back as points.
      const value = total;
      let pointsBack = 0;
      if (total > left && withPoints > 0) {
        const excess = money(total - left);
        pointsBack = Math.min(sale.pointsRedeemed, Math.ceil(excess / Number(business.pointValue) - 1e-9));
        total = left;
      }
      if (total > left) {
        throw new BadRequestException(
          dto.refundMethod === 'CREDIT'
            ? 'Store credit needs a customer on the sale'
            : `Only ${left.toFixed(2)} was paid on this sale. Take the rest off the customer's account.`,
        );
      }

      if (user.role === 'CASHIER' && !business.cashierCanRefund) {
        await requireApproval(tx, user, dto.approvalIds, 'REFUND', total, 'Cashiers are not allowed to give refunds', true);
      }
      if (sale.order.customerId && (pointsBack > 0 || sale.pointsEarned > 0)) {
        // Points earned on what came back are taken away again.
        const lost = Number(sale.total) > 0 ? Math.round((sale.pointsEarned * value) / Number(sale.total)) : 0;
        const customer = await tx.customer.findUniqueOrThrow({ where: { id: sale.order.customerId } });
        await tx.customer.update({ where: { id: customer.id }, data: { points: Math.max(0, customer.points + pointsBack - lost) } });
      }

      await tx.saleReturn.create({
        data: {
          businessId,
          saleId: sale.id,
          clientRef: dto.clientRef,
          reason: dto.reason,
          refundMethod: dto.refundMethod,
          total,
          userId: user.userId,
          lines: {
            create: lines.map((l) => ({ orderItemId: l.orderItemId, quantity: l.quantity, amount: l.amount, restock: l.restock, disposition: l.restock ? null : (l.disposition ?? null) })),
          },
        },
      });

      for (const l of lines) {
        if (l.restock && l.sold.itemId) {
          const parts = await tx.bundleComponent.findMany({ where: { bundleId: l.sold.itemId } });
          // A bundle going back puts each of its parts back.
          if (parts.length) for (const part of parts) await this.restock(tx, user, sale.orderId, part.itemId, qty(l.quantity * Number(part.quantity)), dto.reason);
          else await this.restock(tx, user, sale.orderId, l.sold.itemId, qty(l.quantity * Number(l.sold.unitFactor ?? 1)), dto.reason);
        }
        if (!l.restock && l.disposition) await audit(tx, user, 'RETURN_' + l.disposition, `${l.quantity} x ${l.sold.name ?? 'item'} (${dto.reason})`, l.sold.itemId ?? undefined);
        // Which serials came back isn't asked for: any sold on this line will do.
        const back = await tx.serialNumber.findMany({ where: { orderItemId: l.orderItemId, status: 'SOLD' }, take: Math.ceil(l.quantity) });
        await tx.serialNumber.updateMany({
          where: { id: { in: back.map((s) => s.id) } },
          data: l.restock ? { status: 'IN_STOCK', orderItemId: null } : { status: 'REMOVED' },
        });
      }
      await audit(tx, user, 'REFUND', `Refund ${total.toFixed(2)}: ${dto.reason}`, sale.orderId);
      return this.view(await this.findSale(tx, businessId, dto.orderId));
    });
  }

  private async findSale(db: Prisma.TransactionClient, businessId: string, orderId: string) {
    const sale = await db.sale.findFirst({ where: { orderId, businessId }, include: SALE_INCLUDE });
    if (!sale) throw new NotFoundException('Sale not found');
    return sale;
  }

  /** Puts units back in the batches this sale took them from. */
  private async restock(
    tx: Prisma.TransactionClient,
    user: AuthUser,
    orderId: string,
    itemId: string,
    quantity: number,
    reason: string,
  ) {
    const { businessId } = user;
    const history = await tx.stockMovement.findMany({
      where: { businessId, itemId, reference: orderId, type: { in: ['SALE', 'RETURN'] } },
      orderBy: { createdAt: 'desc' },
    });
    // Still out of each batch = sold from it, less what has come back.
    const out = new Map<string, number>();
    for (const m of history) {
      if (m.inventoryId) out.set(m.inventoryId, qty((out.get(m.inventoryId) ?? 0) - Number(m.quantity)));
    }

    let remaining = quantity;
    const give = async (inventoryId: string, amount: number) => {
      const batch = await tx.inventory.update({ where: { id: inventoryId }, data: { stock: { increment: amount } } });
      await recordMovement(tx, {
        businessId,
        batch,
        type: 'RETURN',
        quantity: amount,
        reason,
        reference: orderId,
        userId: user.userId,
      });
      remaining = qty(remaining - amount);
    };

    for (const [inventoryId, taken] of out) {
      if (remaining <= 0) break;
      if (taken > 0) await give(inventoryId, Math.min(taken, remaining));
    }
    if (remaining > 0) {
      // Sold before stock history was kept, or that batch is gone.
      const latest = await tx.inventory.findFirst({ where: { businessId, itemId, branchId: user.branchId }, orderBy: { createdAt: 'desc' } });
      if (!latest) throw new BadRequestException('This item has no stock batch. Turn off "Put back in stock".');
      await give(latest.id, remaining);
    }
  }

  private view(sale: SaleWithReturns) {
    const returned = returnedQuantities(sale);
    return {
      orderId: sale.orderId,
      total: Number(sale.total),
      refunded: money(sale.returns.reduce((n, r) => n + Number(r.total), 0)),
      onAccount: Math.max(
        0,
        money(
          sum(sale.payments.filter((p) => p.method === 'CREDIT')) -
            sale.returns.filter((r) => r.refundMethod === 'CREDIT').reduce((n, r) => n + Number(r.total), 0),
        ),
      ),
      hasCustomer: sale.order.customerId !== null,
      lines: sale.order.items.map((i) => ({
        orderItemId: i.id,
        name: (i.item?.name ?? i.name) + (i.unitName ? ` (${i.unitName})` : ''),
        quantity: Number(i.quantity),
        returned: returned.get(i.id) ?? 0,
        refundableAmount: money(refundFor(sale, i, Number(i.quantity))),
        stocked: i.itemId !== null,
      })),
      returns: sale.returns.map((r) => ({
        id: r.id,
        total: Number(r.total),
        reason: r.reason,
        refundMethod: r.refundMethod,
        userName: r.user?.name ?? null,
        createdAt: r.createdAt,
      })),
    };
  }
}

function returnedQuantities(sale: SaleWithReturns) {
  const out = new Map<string, number>();
  for (const line of sale.returns.flatMap((r) => r.lines)) {
    out.set(line.orderItemId, qty((out.get(line.orderItemId) ?? 0) + Number(line.quantity)));
  }
  return out;
}

/**
 * What the customer paid for the first `units` of a line: its share of the bill,
 * after the bill discount and with any tax added on top.
 */
function refundFor(sale: SaleWithReturns, line: { id: string }, units: number) {
  const subtotal = Number(sale.subtotal);
  const share = subtotal > 0 ? (subtotal - Number(sale.discount)) / subtotal : 0;
  const weight = (i: SaleWithReturns['order']['items'][number]) =>
    Number(i.total) * share + (sale.taxInclusive ? 0 : Number(i.tax));
  const all = sale.order.items.reduce((n, i) => n + weight(i), 0);
  const item = sale.order.items.find((i) => i.id === line.id)!;
  return all > 0 ? money((Number(sale.total) * weight(item) * units) / all / Number(item.quantity)) : 0;
}
