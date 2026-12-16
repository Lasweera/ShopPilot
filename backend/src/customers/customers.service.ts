import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';
import { audit } from '../common/audit';
import { money, sum } from '../common/money';
import { dues } from '../common/dues';
import { CreateCustomerDto, CustomerPaymentDto, ImportCustomersDto, UpdateCustomerDto } from './customers.dto';

// Everything that moves a customer's balance.
export const ACCOUNT_INCLUDE = {
  orders: {
    where: { status: 'COMPLETED' as const },
    include: { sale: { include: { payments: true, returns: true } } },
  },
  payments: true,
  group: true,
};

type Account = Prisma.CustomerGetPayload<{ include: typeof ACCOUNT_INCLUDE }>;

@Injectable()
export class CustomersService {
  constructor(private prisma: PrismaService) {}

  async create(user: AuthUser, dto: CreateCustomerDto) {
    const { businessId } = user;
    checkTerms(user, dto);
    await this.checkGroup(businessId, dto.groupId);
    // The same customer arriving again (a till catching up after a lost reply) is the one already made.
    if (dto.clientRef) {
      const made = await this.prisma.customer.findFirst({ where: { businessId, clientRef: dto.clientRef }, include: ACCOUNT_INCLUDE });
      if (made) return this.summary(made);
    }
    return this.prisma.customer.create({ data: { ...dto, businessId } });
  }

  async update(user: AuthUser, id: string, dto: UpdateCustomerDto) {
    const { businessId } = user;
    checkTerms(user, dto);
    await this.find(this.prisma, businessId, id);
    await this.checkGroup(businessId, dto.groupId);
    return this.prisma.customer.update({ where: { id }, data: dto });
  }

  /** Adds customers, or updates the one with the same phone number (or name, without one). */
  async import(user: AuthUser, dto: ImportCustomersDto) {
    const { businessId } = user;
    const errors: { row: number; message: string }[] = [];
    let created = 0;
    let updated = 0;
    for (const [index, data] of dto.rows.entries()) {
      try {
        const existing = await this.prisma.customer.findFirst({
          where: data.phone
            ? { businessId, phone: data.phone }
            : { businessId, name: { equals: data.name, mode: 'insensitive' } },
        });
        if (existing) {
          await this.prisma.customer.update({ where: { id: existing.id }, data });
          updated++;
        } else {
          await this.prisma.customer.create({ data: { ...data, businessId } });
          created++;
        }
      } catch (err) {
        errors.push({ row: index + 1, message: (err as Error).message });
      }
    }
    await audit(this.prisma, user, 'IMPORT', `${created} customers added, ${updated} updated, ${errors.length} rejected`);
    return { created, updated, errors };
  }

  async findAll(businessId: string) {
    const customers = await this.prisma.customer.findMany({
      where: { businessId },
      include: ACCOUNT_INCLUDE,
      orderBy: { name: 'asc' },
    });
    return customers.map((c) => this.summary(c));
  }

  /** One customer with their statement: every entry and the balance after it. */
  async findOne(businessId: string, id: string) {
    const customer = await this.find(this.prisma, businessId, id);
    let balance = 0;
    const statement = entries(customer)
      .sort((a, b) => a.date.getTime() - b.date.getTime())
      .map((e) => ({ ...e, balance: (balance = money(balance + e.change)) }))
      .reverse();
    return { ...this.summary(customer), statement };
  }

  async pay(user: AuthUser, id: string, dto: CustomerPaymentDto) {
    const { businessId } = user;
    return this.prisma.$transaction(async (tx) => {
      // One payment at a time per customer, so a balance can't be paid twice.
      await tx.$queryRaw`SELECT id FROM "Customer" WHERE id = ${id} FOR UPDATE`;
      const customer = await this.find(tx, businessId, id);
      if (!customer.payments.some((p) => p.clientRef === dto.clientRef)) {
        const { balance } = this.summary(customer);
        if (dto.amount > balance) throw new BadRequestException(`Only ${balance.toFixed(2)} is owed`);
        await tx.customerPayment.create({ data: { ...dto, businessId, customerId: id, userId: user.userId } });
      }
      return this.summary(await this.find(tx, businessId, id));
    });
  }

  private async checkGroup(businessId: string, id?: string | null) {
    if (id && !(await this.prisma.customerGroup.findFirst({ where: { id, businessId } }))) {
      throw new BadRequestException('Group not found');
    }
  }

  private async find(db: Prisma.TransactionClient, businessId: string, id: string) {
    const customer = await db.customer.findFirst({ where: { id, businessId }, include: ACCOUNT_INCLUDE });
    if (!customer) throw new NotFoundException('Customer not found');
    return customer;
  }

  private summary(customer: Account) {
    const { orders, payments, ...profile } = customer;
    const all = entries(customer);
    const charges = all.filter((e) => e.change > 0).map((e) => ({ date: e.date, amount: e.change }));
    const settled = money(-all.filter((e) => e.change < 0).reduce((n, e) => n + e.change, 0));
    return {
      ...profile,
      ...dues(charges, settled, customer.creditDays),
      balance: money(all.reduce((n, e) => n + e.change, 0)),
      saleCount: orders.length,
    };
  }
}

// Cashiers look after customers, but not how far they may be trusted.
function checkTerms(user: AuthUser, dto: UpdateCustomerDto) {
  if (user.role === 'CASHIER' && (dto.creditLimit !== undefined || dto.creditDays !== undefined)) {
    throw new ForbiddenException('Only a manager can set credit terms');
  }
}

/** What the customer owes right now. */
export async function customerBalance(db: Prisma.TransactionClient, id: string) {
  const customer = await db.customer.findUniqueOrThrow({ where: { id }, include: ACCOUNT_INCLUDE });
  return money(entries(customer).reduce((n, e) => n + e.change, 0));
}

/** Sales, repayments and returns; `change` is what each did to the amount owed. */
function entries(customer: Account) {
  const sales = customer.orders.flatMap((o) => {
    const sale = o.sale;
    if (!sale) return [];
    const onAccount = sum(sale.payments.filter((p) => p.method === 'CREDIT'));
    return [
      { type: 'SALE', date: sale.createdAt, orderId: o.id, amount: Number(sale.total), change: onAccount },
      ...sale.returns.map((r) => ({
        type: 'RETURN',
        date: r.createdAt,
        orderId: o.id,
        amount: Number(r.total),
        change: r.refundMethod === 'CREDIT' ? -Number(r.total) : 0,
      })),
    ];
  });
  const paid = customer.payments.map((p) => ({
    type: 'PAYMENT',
    date: p.createdAt,
    orderId: null as string | null,
    amount: Number(p.amount),
    change: -Number(p.amount),
  }));
  return [...sales, ...paid];
}
