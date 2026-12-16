import { currentTaxRate } from '../common/tax';
import { withRoleLimits } from '../staff/role-limits';
import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { PaymentMethod, Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { requireApproval } from '../common/approvals';
import { audit } from '../common/audit';
import { money, qty, sum } from '../common/money';
import { priceBill } from '../common/tax';
import { OrdersService } from '../orders/orders.service';
import { PrismaService } from '../prisma/prisma.service';
import { CancelDto, CollectDto, CreateSpecialOrderDto, DepositDto, StatusDto } from './special-orders.dto';

const INCLUDE = {
  lines: true,
  payments: { orderBy: { createdAt: 'asc' as const } },
  customer: { select: { name: true, phone: true } },
};
const ACTIVE = ['OPEN', 'ORDERED', 'READY'] as const;

type Order = Prisma.SpecialOrderGetPayload<{ include: typeof INCLUDE }>;

@Injectable()
export class SpecialOrdersService {
  constructor(
    private prisma: PrismaService,
    private orders: OrdersService,
  ) {}

  async list(businessId: string) {
    const orders = await this.prisma.specialOrder.findMany({ where: { businessId }, include: INCLUDE, orderBy: { number: 'desc' }, take: 200 });
    const total = await this.totals(businessId);
    return orders.map((o) => this.view(o, total));
  }

  /** How many of each product are promised to somebody. */
  async reserved(businessId: string) {
    const lines = await this.prisma.specialOrderLine.findMany({
      where: { itemId: { not: null }, specialOrder: { businessId, status: { in: [...ACTIVE] } } },
    });
    const out: Record<string, number> = {};
    for (const l of lines) out[l.itemId!] = qty((out[l.itemId!] ?? 0) + Number(l.quantity));
    return out;
  }

  async create(user: AuthUser, dto: CreateSpecialOrderDto) {
    const { businessId } = user;
    const seen = await this.prisma.specialOrder.findUnique({ where: { businessId_clientRef: { businessId, clientRef: dto.clientRef } } });
    if (seen) return this.one(businessId, seen.id);
    const customer = await this.prisma.customer.findFirst({ where: { id: dto.customerId, businessId } });
    if (!customer) throw new BadRequestException('Customer not found for this business');

    const items = await this.prisma.item.findMany({ where: { businessId, id: { in: dto.lines.flatMap((l) => l.itemId ?? []) } } });
    const serial = items.find((i) => i.trackSerial);
    if (serial) throw new BadRequestException(`${serial.name} needs a serial number, so sell it at the till`);
    // The same price and permission rules as a sale.
    const priced = await this.orders.priceLines(user, dto.lines, dto.customerId, dto.approvalIds);
    const total = (await this.totals(businessId))(priced.map((l) => ({ total: l.total, taxRate: l.taxRate })));
    if (dto.deposit && dto.deposit.amount > total) throw new BadRequestException(`The deposit cannot be more than ${total.toFixed(2)}`);

    const id = await this.prisma.$transaction(async (tx) => {
      // One at a time per business, so numbers don't repeat.
      await tx.$queryRaw`SELECT id FROM "Business" WHERE id = ${businessId} FOR UPDATE`;
      const last = await tx.specialOrder.aggregate({ where: { businessId }, _max: { number: true } });
      const created = await tx.specialOrder.create({
        data: {
          businessId,
          number: (last._max.number ?? 0) + 1,
          customerId: dto.customerId,
          expectedAt: dto.expectedAt,
          note: dto.note,
          clientRef: dto.clientRef,
          userId: user.userId,
          lines: {
            create: priced.map((l, i) => ({
              itemId: l.itemId,
              name: l.name ?? items.find((x) => x.id === l.itemId)!.name,
              quantity: dto.lines[i].quantity,
              unitPrice: l.unitPrice,
            })),
          },
          payments: dto.deposit
            ? { create: { businessId, amount: dto.deposit.amount, method: dto.deposit.method, userId: user.userId, clientRef: dto.clientRef } }
            : undefined,
        },
      });
      await audit(tx, user, 'SPECIAL_ORDER', `Special order ${created.number} for ${customer.name}`, created.id);
      return created.id;
    });
    return this.one(businessId, id);
  }

  async deposit(user: AuthUser, id: string, dto: DepositDto) {
    const { businessId } = user;
    await this.prisma.$transaction(async (tx) => {
      const order = await this.lock(tx, businessId, id);
      if (order.payments.some((p) => p.clientRef === dto.clientRef)) return;
      this.mustBeActive(order);
      const due = money(this.view(order, await this.totals(businessId)).due);
      if (dto.amount > due) throw new BadRequestException(`Only ${due.toFixed(2)} is left to pay`);
      await tx.specialOrderPayment.create({ data: { ...dto, businessId, specialOrderId: id, userId: user.userId } });
    });
    return this.one(businessId, id);
  }

  async setStatus(businessId: string, id: string, dto: StatusDto) {
    this.mustBeActive(await this.find(this.prisma, businessId, id));
    await this.prisma.specialOrder.update({ where: { id }, data: { status: dto.status } });
    return this.one(businessId, id);
  }

  /** Turns it into a sale: stock leaves, the deposit counts, and the rest is paid now. */
  async collect(user: AuthUser, id: string, dto: CollectDto) {
    const { businessId } = user;
    const order = await this.find(this.prisma, businessId, id);
    if (order.status === 'COLLECTED') return this.one(businessId, id);
    this.mustBeActive(order);
    const { total, deposit, due } = this.view(order, await this.totals(businessId));
    if (deposit > total) throw new BadRequestException('The deposit is more than the bill. Cancel the order and take it again.');
    if (due > 0 && !dto.method) throw new BadRequestException('Choose how the rest is paid');

    const sale = await this.orders.create(
      user,
      {
        clientRef: dto.clientRef,
        customerId: order.customerId,
        items: order.lines.map((l) => ({ ...(l.itemId ? { itemId: l.itemId } : { name: l.name }), unitPrice: Number(l.unitPrice), quantity: Number(l.quantity) })),
      },
      true,
    );
    const payments: { method: PaymentMethod; amount: number }[] = [];
    if (deposit > 0) payments.push({ method: 'DEPOSIT', amount: deposit });
    if (due > 0) payments.push({ method: dto.method!, amount: due });
    try {
      await this.orders.checkout(user, sale.id, { payments }, async (tx) => {
        const current = await this.lock(tx, businessId, id);
        this.mustBeActive(current);
        if (money(sum(current.payments)) !== deposit) throw new BadRequestException('The deposit changed. Try again.');
        await tx.specialOrder.update({ where: { id }, data: { status: 'COLLECTED', orderId: sale.id } });
      });
    } catch (err) {
      // Nothing was sold, so don't leave a bill lying open.
      await this.prisma.order.updateMany({ where: { id: sale.id, status: 'OPEN' }, data: { status: 'CANCELLED', clientRef: null } });
      throw err;
    }
    return this.one(businessId, id);
  }

  async cancel(user: AuthUser, id: string, dto: CancelDto) {
    const { businessId } = user;
    const business = withRoleLimits(user, await this.prisma.business.findUniqueOrThrow({ where: { id: businessId } }));
    await this.prisma.$transaction(async (tx) => {
      const order = await this.lock(tx, businessId, id);
      if (order.status === 'CANCELLED') return;
      this.mustBeActive(order);
      const held = money(sum(order.payments));
      if (held > 0) {
        if (!dto.method) throw new BadRequestException('Choose how the deposit is given back');
        if (user.role === 'CASHIER' && !business.cashierCanRefund) {
          await requireApproval(tx, user, dto.approvalIds, 'REFUND', held, 'Cashiers are not allowed to give refunds', true);
        }
        await tx.specialOrderPayment.create({
          data: { businessId, specialOrderId: id, amount: -held, method: dto.method, userId: user.userId, clientRef: 'cancel' },
        });
      }
      await tx.specialOrder.update({ where: { id }, data: { status: 'CANCELLED' } });
      await audit(tx, user, 'SPECIAL_ORDER', `Cancelled special order ${order.number}, ${held.toFixed(2)} given back`, id);
    });
    return this.one(businessId, id);
  }

  private async one(businessId: string, id: string) {
    return this.view(await this.find(this.prisma, businessId, id), await this.totals(businessId));
  }

  private async find(db: Prisma.TransactionClient, businessId: string, id: string) {
    const order = await db.specialOrder.findFirst({ where: { id, businessId }, include: INCLUDE });
    if (!order) throw new NotFoundException('Special order not found');
    return order;
  }

  private async lock(tx: Prisma.TransactionClient, businessId: string, id: string) {
    await tx.$queryRaw`SELECT id FROM "SpecialOrder" WHERE id = ${id} FOR UPDATE`;
    return this.find(tx, businessId, id);
  }

  private mustBeActive(order: { status: string }) {
    if (order.status === 'COLLECTED' || order.status === 'CANCELLED') {
      throw new BadRequestException(`This order was already ${order.status.toLowerCase()}`);
    }
  }

  /** What a bill for these lines would come to, tax and rounding included. */
  private async totals(businessId: string) {
    const business = await this.prisma.business.findUniqueOrThrow({ where: { id: businessId } });
    const taxRate = currentTaxRate(business);
    return (lines: { total: number; taxRate?: number }[]) =>
      priceBill(lines.map((l) => ({ total: l.total, taxRate: l.taxRate ?? taxRate })), 0, business.taxInclusive, Number(business.cashRounding)).total;
  }

  private view(order: Order, totalOf: (lines: { total: number; taxRate?: number }[]) => number) {
    const lines = order.lines.map((l) => ({
      itemId: l.itemId,
      name: l.name,
      quantity: Number(l.quantity),
      unitPrice: Number(l.unitPrice),
    }));
    const total = totalOf(lines.map((l) => ({ total: money(l.quantity * l.unitPrice) })));
    const deposit = money(sum(order.payments));
    return {
      id: order.id,
      number: order.number,
      status: order.status,
      customerId: order.customerId,
      customerName: order.customer.name,
      customerPhone: order.customer.phone,
      expectedAt: order.expectedAt,
      note: order.note,
      orderId: order.orderId,
      createdAt: order.createdAt,
      lines,
      total,
      deposit,
      due: order.status === 'CANCELLED' || order.status === 'COLLECTED' ? 0 : money(total - deposit),
    };
  }
}
