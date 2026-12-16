import { currentTaxRate } from '../common/tax';
import { withRoleLimits } from '../staff/role-limits';
import { customerBalance } from '../customers/customers.service';
import { ApprovalType, Prisma } from '@prisma/client';
import { requireApproval } from '../common/approvals';
import { MailService } from '../mail/mail.service';
import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from '../stock/movements';
import { money, qty } from '../common/money';
import { priceBill } from '../common/tax';
import { FRACTIONAL_UNITS } from '../common/units';
import { audit } from '../common/audit';
import { CreateOrderDto, UpdateOrderItemsDto, CheckoutOrderDto, SendReceiptDto } from './dto/order.dto';

// Staff are only ever returned by name - never the whole row (password hash).
const ORDER_INCLUDE = { items: { include: { item: true } }, staff: { select: { name: true } }, customer: { select: { name: true } } };
const SALE_INCLUDE = { payments: true, order: { include: ORDER_INCLUDE } };

type LineInput = { itemId?: string; unitId?: string; name?: string; unitPrice?: number; quantity: number; discount?: number; serials?: string[] };

@Injectable()
export class OrdersService {
  constructor(
    private prisma: PrismaService,
    private mail: MailService,
  ) {}

  /** `agreed` marks prices settled earlier, such as on a special order. */
  async create(user: AuthUser, dto: CreateOrderDto, agreed = false) {
    const { businessId } = user;
    if (dto.clientRef) {
      const existing = await this.findByClientRef(businessId, dto.clientRef);
      if (existing) return existing;
    }

    const lines = await this.priceLines(user, dto.items, dto.customerId, dto.approvalIds, agreed);
    const subtotal = money(lines.reduce((sum, l) => sum + l.total, 0));
    if (dto.exchangeOfId && !(await this.prisma.order.findFirst({ where: { id: dto.exchangeOfId, businessId } }))) {
      throw new BadRequestException('The sale being exchanged was not found');
    }
    const staffId = dto.staffId ?? user.userId;

    if (dto.staffId) {
      const staff = await this.prisma.user.findUnique({ where: { id: dto.staffId } });
      if (!staff || staff.businessId !== businessId) {
        throw new BadRequestException('Staff member not found for this business');
      }
    }

    if (dto.customerId) {
      const customer = await this.prisma.customer.findFirst({ where: { id: dto.customerId, businessId } });
      if (!customer) throw new BadRequestException('Customer not found for this business');
    }

    const created = this.prisma.order.create({
      data: {
        businessId,
        clientRef: dto.clientRef,
        orderType: dto.orderType,
        tableLabel: dto.tableLabel,
        staffId,
        customerId: dto.customerId,
        approvalIds: dto.approvalIds ?? [],
        exchangeOfId: dto.exchangeOfId,
        subtotal,
        total: subtotal,
        items: { create: lines },
      },
      include: ORDER_INCLUDE,
    });

    try {
      return await created;
    } catch (err) {
      // Two copies of the same request raced; the unique index let one in.
      const existing = dto.clientRef && (await this.findByClientRef(businessId, dto.clientRef));
      if (existing) return existing;
      throw err;
    }
  }

  findAll(businessId: string, status?: string) {
    return this.prisma.order.findMany({
      where: { businessId, ...(status ? { status: status as any } : {}) },
      include: { ...ORDER_INCLUDE, sale: { select: { invoiceNumber: true, returns: { select: { total: true } } } } },
      orderBy: { createdAt: 'desc' },
    });
  }

  async findOne(businessId: string, id: string) {
    const order = await this.prisma.order.findUnique({
      where: { id },
      include: { ...ORDER_INCLUDE, sale: { include: { payments: true } } },
    });
    if (!order) throw new NotFoundException('Order not found');
    if (order.businessId !== businessId) throw new ForbiddenException();
    return order;
  }

  async updateItems(user: AuthUser, id: string, dto: UpdateOrderItemsDto) {
    const { businessId } = user;
    const order = await this.findOne(businessId, id);
    if (order.status !== 'OPEN') {
      throw new BadRequestException('Only OPEN orders can be edited');
    }

    const lines = await this.priceLines(user, dto.items, order.customerId ?? undefined, order.approvalIds);
    const subtotal = money(lines.reduce((sum, l) => sum + l.total, 0));

    return this.prisma.$transaction(async (tx) => {
      await tx.orderItem.deleteMany({ where: { orderId: id } });
      return tx.order.update({
        where: { id },
        data: {
          subtotal,
          total: subtotal - Number(order.discount),
          items: { create: lines },
        },
        include: ORDER_INCLUDE,
      });
    });
  }

  async cancel(businessId: string, id: string) {
    const order = await this.findOne(businessId, id);
    if (order.status !== 'OPEN') {
      throw new BadRequestException('Only OPEN orders can be cancelled');
    }
    return this.prisma.order.update({ where: { id }, data: { status: 'CANCELLED' } });
  }

  /** `within` runs in the same transaction, for what must happen with the sale or not at all. */
  async checkout(user: AuthUser, id: string, dto: CheckoutOrderDto, within?: (tx: Prisma.TransactionClient) => Promise<void>) {
    const { businessId } = user;
    const order = await this.findOne(businessId, id);
    // A retry of a checkout that already succeeded gets the same sale back.
    if (order.status === 'COMPLETED' && order.sale) {
      return this.findSale(id);
    }
    if (order.status !== 'OPEN') {
      throw new BadRequestException('Order is not open for checkout');
    }

    const discount = money(dto.discount ?? 0);
    const subtotal = Number(order.subtotal);
    if (discount > subtotal) {
      throw new BadRequestException('Discount is more than the bill');
    }
    const business = withRoleLimits(user, await this.prisma.business.findUniqueOrThrow({ where: { id: businessId } }));
    const bill = priceBill(
      order.items.map((l) => ({ total: Number(l.total), taxRate: Number(l.taxRate) })),
      discount,
      business.taxInclusive,
      Number(business.cashRounding),
    );
    const { total } = bill;
    const paidAmount = money(dto.payments.reduce((sum, p) => sum + p.amount, 0));
    const balance = money(paidAmount - total);

    if (paidAmount < total) {
      throw new BadRequestException(`Paid amount (${paidAmount}) is less than order total (${total})`);
    }
    const pointsValue = money(dto.payments.filter((p) => p.method === 'POINTS').reduce((n, p) => n + p.amount, 0));
    let pointsRedeemed = 0;
    if (pointsValue > 0) {
      if (!business.loyaltyEnabled || !order.customerId) throw new BadRequestException('Points need a customer and loyalty switched on');
      pointsRedeemed = Math.ceil(pointsValue / Number(business.pointValue) - 1e-9);
      if (pointsValue > total) throw new BadRequestException('Points cannot be more than the amount due');
    }
    const pointsEarned =
      business.loyaltyEnabled && order.customerId ? Math.floor((total - pointsValue) / Number(business.pointsPerAmount) + 1e-9) : 0;

    // Change is only ever handed back from cash.
    const cash = dto.payments.filter((p) => p.method === 'CASH').reduce((sum, p) => sum + p.amount, 0);
    if (balance > money(cash)) {
      throw new BadRequestException('Card and transfer payments cannot be more than the amount due');
    }

    if (dto.payments.some((p) => p.method === 'CREDIT')) {
      if (!order.customerId) throw new BadRequestException('Choose a customer to sell on account');
      // Nothing can be left over: change can't be borrowed.
      if (paidAmount > total) throw new BadRequestException('Payments on account cannot be more than the amount due');
    }

    return this.prisma.$transaction(async (tx) => {
      const approvals = [...(dto.approvalIds ?? []), ...order.approvalIds];
      // A sale with its own rules has had its prices approved already.
      if (within) await within(tx);
      else await this.checkApprovals(tx, user, business, order, discount, dto.payments, approvals);
      if (order.customerId && (pointsRedeemed > 0 || pointsEarned > 0)) {
        const moved = await tx.customer.updateMany({
          where: { id: order.customerId, points: { gte: pointsRedeemed } },
          data: { points: { increment: pointsEarned - pointsRedeemed } },
        });
        if (moved.count === 0) throw new BadRequestException('The customer does not have enough points');
      }
      const shift = await tx.shift.findUnique({ where: { openKey: user.userId }, select: { id: true } });

      for (const [index, line] of order.items.entries()) {
        let unitCost: number | null = null;
        const allowShort = business.allowNegativeStock || (!!dto.offline && business.oversellPolicy === 'ALLOW_OFFLINE');
        const parts = line.itemId ? await tx.bundleComponent.findMany({ where: { bundleId: line.itemId } }) : [];
        if (parts.length) {
          // A bundle has no stock: each part leaves stock, and the bundle costs what its parts cost.
          let cost = 0;
          for (const part of parts) {
            const each = await this.deductStockFifo(tx, user, id, part.itemId, Number(part.quantity) * Number(line.quantity), allowShort);
            cost += each * Number(part.quantity);
          }
          unitCost = money(cost);
        } else if (line.itemId) {
          // Custom items carry no stock. A box takes its units out, and costs what they cost.
          const factor = Number(line.unitFactor);
          unitCost = await this.deductStockFifo(tx, user, id, line.itemId, qty(Number(line.quantity) * factor), allowShort);
          if (factor !== 1) unitCost = money(unitCost * factor);
          await this.sellSerials(tx, line);
        }
        await tx.orderItem.update({ where: { id: line.id }, data: { tax: bill.taxes[index], unitCost } });
      }

      await tx.order.update({ where: { id }, data: { status: 'COMPLETED', discount, total } });

      // The row lock taken here keeps invoice numbers in order with no gaps.
      const { nextInvoiceNumber } = await tx.business.update({
        where: { id: businessId },
        data: { nextInvoiceNumber: { increment: 1 } },
      });
      if (discount > 0) await audit(tx, user, 'BILL_DISCOUNT', `Discount ${discount} on a bill of ${total}`, id);

      return tx.sale.create({
        data: {
          orderId: id,
          businessId,
          subtotal: order.subtotal,
          discount,
          total,
          tax: bill.tax,
          taxInclusive: business.taxInclusive,
          rounding: bill.rounding,
          invoiceNumber: business.invoicePrefix + String(nextInvoiceNumber - 1).padStart(business.invoiceDigits, '0'),
          paidAmount,
          balance,
          pointsEarned,
          pointsRedeemed,
          shiftId: shift?.id,
          branchId: user.branchId,
          deviceName: user.deviceName,
          payments: { create: dto.payments.map((p) => ({ method: p.method, amount: p.amount, label: p.method === 'OTHER' ? p.label?.trim() || null : null })) },
        },
        include: SALE_INCLUDE,
      });
    });
  }

  /** Emails a copy of the receipt, when the customer asked for it. */
  async sendReceipt(user: AuthUser, id: string, dto: SendReceiptDto) {
    const order = await this.findOne(user.businessId, id);
    if (!order.sale) throw new BadRequestException('That sale is not complete');
    if (!dto.consent) throw new BadRequestException('Ask the customer before sending them a receipt');
    if (!this.mail.isConfigured) throw new BadRequestException('Email is not set up on the server yet');
    const business = withRoleLimits(user, await this.prisma.business.findUniqueOrThrow({ where: { id: user.businessId } }));
    const sale = order.sale;
    const text = [
      business.name,
      business.address ?? '',
      `Receipt ${sale.invoiceNumber ?? ''}   ${sale.createdAt.toISOString().slice(0, 10)}`,
      '',
      ...order.items.map((l) => `${Number(l.quantity)} x ${l.item?.name ?? l.name}   ${Number(l.total).toFixed(2)}`),
      '',
      Number(sale.discount) > 0 ? `Discount   -${Number(sale.discount).toFixed(2)}` : '',
      Number(sale.tax) > 0 ? `${business.taxName}   ${Number(sale.tax).toFixed(2)}${sale.taxInclusive ? ' (included)' : ''}` : '',
      `Total   ${business.currencySymbol} ${Number(sale.total).toFixed(2)}`,
      '',
      business.receiptFooter ?? '',
    ]
      .filter((line, i, all) => line !== '' || all[i - 1] !== '')
      .join('\n');
    if (!(await this.mail.send(dto.email, `Your receipt from ${business.name}`, text))) {
      throw new BadRequestException('The email could not be sent. Try again.');
    }
    return { sent: true };
  }

  private findByClientRef(businessId: string, clientRef: string) {
    return this.prisma.order.findUnique({
      where: { businessId_clientRef: { businessId, clientRef } },
      include: ORDER_INCLUDE,
    });
  }

  private findSale(orderId: string) {
    return this.prisma.sale.findUnique({
      where: { orderId },
      include: SALE_INCLUDE,
    });
  }

  async priceLines(user: AuthUser, lines: LineInput[], customerId?: string, approvalIds?: string[], agreed = false) {
    const { businessId } = user;
    const business = withRoleLimits(user, await this.prisma.business.findUniqueOrThrow({ where: { id: businessId } }));
    const group = customerId
      ? (await this.prisma.customer.findFirst({ where: { id: customerId, businessId }, include: { group: true } }))?.group
      : null;
    let overridden = 0;

    const ids = lines.map((l) => l.itemId).filter((id): id is string => !!id);
    const items = await this.prisma.item.findMany({ where: { id: { in: ids }, businessId }, include: { units: true } });
    const itemMap = new Map(items.map((i) => [i.id, i]));

    const priced = lines.map((line) => {
      const item = line.itemId ? itemMap.get(line.itemId) : undefined;
      if (line.itemId && !item) throw new BadRequestException(`Item ${line.itemId} not found for this business`);
      if (item && !Number.isInteger(line.quantity) && !FRACTIONAL_UNITS.includes(item.unit) && !item.fractional) {
        throw new BadRequestException(`${item.name} is sold in whole units`);
      }
      const unit = line.unitId ? item?.units.find((u) => u.id === line.unitId) : undefined;
      if (line.unitId && !unit) throw new BadRequestException(`That unit is not available for ${item?.name ?? 'this item'}`);
      if (unit && !Number.isInteger(line.quantity)) throw new BadRequestException(`${item?.name} is sold in whole ${unit.name}s`);
      const serials = (line.serials ?? []).map((s) => s.trim()).filter(Boolean);
      if (item?.trackSerial && new Set(serials).size !== line.quantity) {
        throw new BadRequestException(`Enter ${line.quantity} serial numbers for ${item.name}`);
      }
      let unitPrice = money(line.unitPrice ?? 0);
      if (item) {
        // What this customer normally pays. A box has its own price, or the unit price times what is in it.
        const base = group?.wholesale && item.wholesalePrice ? Number(item.wholesalePrice) : Number(item.basePrice);
        const usual = unit ? money(unit.price !== null ? Number(unit.price) : base * Number(unit.factor)) : money(base * (1 - (group?.discountPercent ?? 0) / 100));
        unitPrice = line.unitPrice === undefined ? usual : money(line.unitPrice);
        overridden += Math.abs(unitPrice - usual) * line.quantity;
      }
      const gross = money(unitPrice * line.quantity);
      const discount = money(line.discount ?? 0);
      if (discount > gross) throw new BadRequestException(`Discount is more than the price of ${item?.name ?? line.name}`);
      return {
        itemId: item?.id,
        unitName: unit?.name,
        unitFactor: unit ? Number(unit.factor) : 1,
        name: item ? undefined : line.name,
        quantity: line.quantity,
        unitPrice,
        discount,
        total: money(gross - discount),
        taxRate: Number(item?.taxRate ?? currentTaxRate(business)),
        serials: item?.trackSerial ? serials : [],
      };
    });

    // Checked here so the till hears early; spent at checkout.
    if (user.role === 'CASHIER' && !agreed) {
      const custom = priced.filter((l) => !l.itemId).reduce((n, l) => n + l.total, 0);
      if (custom > 0 && !business.cashierCanAddCustomItem) {
        await requireApproval(this.prisma, user, approvalIds, 'CUSTOM_ITEM', custom, 'Cashiers are not allowed to add custom items', false);
      }
      if (overridden > 0.001 && !business.cashierCanOverridePrice) {
        await requireApproval(this.prisma, user, approvalIds, 'PRICE_OVERRIDE', overridden, 'Cashiers are not allowed to change prices', false);
      }
    }
    return priced;
  }

  private async sellSerials(tx: any, line: { id: string; itemId: string | null; serials: string[] }) {
    for (const serial of line.serials) {
      const sold = await tx.serialNumber.updateMany({
        where: { itemId: line.itemId, serial, status: 'IN_STOCK' },
        data: { status: 'SOLD', orderItemId: line.id },
      });
      if (sold.count === 0) throw new BadRequestException(`Serial ${serial} is not in stock`);
    }
  }

  /** Refuses, or spends the manager's approval for, whatever a cashier may not do alone. */
  private async checkApprovals(
    tx: Prisma.TransactionClient,
    user: AuthUser,
    business: { cashierMaxDiscountPercent: number; cashierCanSellOnCredit: boolean; cashierCanAddCustomItem: boolean; cashierCanOverridePrice: boolean; taxRate: unknown },
    order: { customerId: string | null; items: { itemId: string | null; unitPrice: unknown; quantity: unknown; discount: unknown; total: unknown; item?: { basePrice: unknown } | null }[] },
    billDiscount: number,
    payments: { method: string; amount: number }[],
    approvals: string[],
  ) {
    if (user.role !== 'CASHIER') return;
    const need = (type: ApprovalType, amount: number, message: string) => requireApproval(tx, user, approvals, type, amount, message, true);

    // Line and bill discounts count together against the limit.
    const discounts = money(order.items.reduce((n, l) => n + Number(l.discount), 0) + billDiscount);
    const gross = order.items.reduce((n, l) => n + Number(l.unitPrice) * Number(l.quantity), 0);
    const percent = business.cashierMaxDiscountPercent;
    if (discounts > 0 && discounts > money((gross * percent) / 100)) {
      await need('DISCOUNT', discounts, `Cashiers can give at most ${percent}% discount`);
    }
    const credit = money(payments.filter((p) => p.method === 'CREDIT').reduce((n, p) => n + p.amount, 0));
    // One approval covers both reasons; the limit is the one worth telling the manager.
    let overLimit: string | null = null;
    let storeCredit = 0;
    if (credit > 0 && order.customerId) {
      // One sale on account at a time per customer, so two tills can't both fit under the limit.
      await tx.$queryRaw`SELECT id FROM "Customer" WHERE id = ${order.customerId} FOR UPDATE`;
      const customer = await tx.customer.findUniqueOrThrow({ where: { id: order.customerId } });
      const owed = await customerBalance(tx, customer.id);
      // A balance in their favour is their own money: spending it needs nobody's leave.
      storeCredit = Math.max(0, -owed);
      if (customer.creditLimit !== null) {
        const limit = Number(customer.creditLimit);
        if (money(owed + credit) > limit) overLimit = `${customer.name} would owe ${money(owed + credit)}, over the limit of ${limit}`;
      }
    }
    if (credit > storeCredit && (overLimit || !business.cashierCanSellOnCredit)) {
      await need('CREDIT_SALE', credit, overLimit ?? 'Cashiers are not allowed to sell on account');
    }
    const custom = money(order.items.filter((l) => !l.itemId).reduce((n, l) => n + Number(l.total), 0));
    if (custom > 0 && !business.cashierCanAddCustomItem) {
      await need('CUSTOM_ITEM', custom, 'Cashiers are not allowed to add custom items');
    }
    if (!business.cashierCanOverridePrice) {
      // Whatever price approval was needed when the order was made is spent now.
      await tx.approvalRequest.updateMany({
        where: { id: { in: approvals }, type: 'PRICE_OVERRIDE', requestedById: user.userId, status: 'APPROVED' },
        data: { status: 'USED' },
      });
    }
  }

  private async deductStockFifo(tx: any, user: AuthUser, orderId: string, itemId: string, quantity: number, allowShort = false) {
    const { businessId } = user;
    const withExpiry = await tx.inventory.findMany({
      where: { businessId, itemId, branchId: user.branchId, stock: { gt: 0 }, expireDate: { not: null } },
      orderBy: { expireDate: 'asc' },
    });
    const withoutExpiry = await tx.inventory.findMany({
      where: { businessId, itemId, branchId: user.branchId, stock: { gt: 0 }, expireDate: null },
      orderBy: { createdAt: 'asc' },
    });
    const batches = [...withExpiry, ...withoutExpiry];

    let remaining = quantity;
    let cost = 0;
    for (const batch of batches) {
      if (remaining <= 0) break;
      const take = Math.min(Number(batch.stock), remaining);
      // Only take the stock if it is still there: another till may have
      // sold from this batch since it was read.
      const taken = await tx.inventory.updateMany({
        where: { id: batch.id, stock: { gte: take } },
        data: { stock: { decrement: take } },
      });
      if (taken.count === 0) throw new ConflictException('Stock changed while selling. Please try again.');
      await recordMovement(tx, { businessId, batch, type: 'SALE', quantity: -take, reference: orderId, userId: user.userId });
      cost += take * Number(batch.purchasePrice);
      remaining = qty(remaining - take);
    }

    if (remaining > 0) {
      const item = await tx.item.findUnique({ where: { id: itemId }, select: { name: true, costPrice: true, basePrice: true } });
      if (!allowShort) throw new BadRequestException(`Not enough ${item?.name ?? 'stock'} (short by ${remaining})`);
      // The goods already left the shop, so the sale stands. The shortfall is booked against a
      // batch that goes negative, to be put right by a count or a late delivery.
      const where = { businessId, itemId, branchId: user.branchId, batchNumber: 'OVERSOLD' };
      const batch =
        (await tx.inventory.findFirst({ where })) ??
        (await tx.inventory.create({ data: { ...where, purchasePrice: item?.costPrice ?? 0, salesPrice: item?.basePrice ?? 0, stock: 0 } }));
      await tx.inventory.update({ where: { id: batch.id }, data: { stock: { decrement: remaining } } });
      await recordMovement(tx, { businessId, batch, type: 'SALE', quantity: -remaining, reference: orderId, userId: user.userId, reason: 'Sold while offline, more than was in stock' });
      await audit(tx, user, 'OVERSOLD', `${item?.name ?? 'Item'}: ${remaining} sold with no stock to match`, itemId);
      cost += remaining * Number(batch.purchasePrice);
      remaining = 0;
    }
    return money(cost / quantity);
  }
}
