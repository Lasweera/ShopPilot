import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { audit } from '../common/audit';
import { Prisma, Shift } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';
import { money, sum } from '../common/money';
import { CashMovementDto, CloseShiftDto, OpenShiftDto } from './shifts.dto';

const amount = (v: Prisma.Decimal | null) => (v === null ? null : Number(v));

function storedTenders(s: Shift) {
  return {
    CARD: { expected: amount(s.expectedCard) ?? 0, counted: amount(s.countedCard) },
    BANK_TRANSFER: { expected: amount(s.expectedBank) ?? 0, counted: amount(s.countedBank) },
    OTHER: { expected: amount(s.expectedOther) ?? 0, counted: amount(s.countedOther) },
  };
}

@Injectable()
export class ShiftsService {
  constructor(private prisma: PrismaService) {}

  /** The signed-in user's open shift, with the cash that should be in the drawer. */
  async current(user: AuthUser) {
    const shift = await this.prisma.shift.findUnique({ where: { openKey: user.userId } });
    return { shift: shift && (await this.view(this.prisma, shift)) };
  }

  async open(user: AuthUser, dto: OpenShiftDto) {
    // The same open arriving again (a lost reply, or a till catching up) returns the shift it made.
    if (dto.clientRef) {
      const made = await this.prisma.shift.findFirst({ where: { businessId: user.businessId, userId: user.userId, openRef: dto.clientRef } });
      if (made) return { shift: await this.view(this.prisma, made) };
    }
    try {
      // openKey is unique, so a person can only have one shift open.
      const shift = await this.prisma.shift.create({
        data: { businessId: user.businessId, userId: user.userId, openKey: user.userId, openingCash: dto.openingCash, openRef: dto.clientRef },
      });
      return { shift: await this.view(this.prisma, shift) };
    } catch (err) {
      if ((err as { code?: string }).code === 'P2002') throw new ConflictException('You already have a shift open');
      throw err;
    }
  }

  async move(user: AuthUser, dto: CashMovementDto) {
    const shift = await this.mustBeOpen(this.prisma, user);
    const seen = await this.prisma.cashMovement.findUnique({
      where: { shiftId_clientRef: { shiftId: shift.id, clientRef: dto.clientRef } },
    });
    if (!seen) await this.prisma.cashMovement.create({ data: { ...dto, shiftId: shift.id } });
    return { shift: await this.view(this.prisma, shift) };
  }

  async close(user: AuthUser, dto: CloseShiftDto) {
    if (dto.clientRef) {
      const done = await this.prisma.shift.findFirst({ where: { businessId: user.businessId, userId: user.userId, closeRef: dto.clientRef } });
      if (done) return { shift: await this.view(this.prisma, done) };
    }
    return this.prisma.$transaction(async (tx) => {
      const shift = await this.mustBeOpen(tx, user);
      const closedAt = new Date();
      const { expectedCash, tenders } = await this.view(tx, { ...shift, closedAt });
      const counted: [number | undefined, number][] = [
        [dto.countedCash, expectedCash],
        [dto.countedCard, tenders.CARD.expected],
        [dto.countedBank, tenders.BANK_TRANSFER.expected],
        [dto.countedOther, tenders.OTHER.expected],
      ];
      const off = counted.some(([got, want]) => got !== undefined && Math.abs(got - want) > 0.005);
      if (off && !dto.varianceReason) throw new BadRequestException('Say why the drawer is over or short');
      if (off && dto.varianceReason === 'OTHER' && !dto.note?.trim()) throw new BadRequestException('Write a short note for "something else"');
      const closed = await tx.shift.update({
        where: { id: shift.id },
        data: {
          openKey: null,
          closedAt,
          countedCash: dto.countedCash,
          expectedCash,
          note: dto.note,
          varianceReason: off ? dto.varianceReason : null,
          closeRef: dto.clientRef,
          countedCard: dto.countedCard,
          countedBank: dto.countedBank,
          countedOther: dto.countedOther,
          expectedCard: tenders.CARD.expected,
          expectedBank: tenders.BANK_TRANSFER.expected,
          expectedOther: tenders.OTHER.expected,
        },
      });
      return { shift: await this.view(tx, closed) };
    });
  }

  /** Past shifts. Cashiers only see their own. */
  async history(user: AuthUser) {
    const shifts = await this.prisma.shift.findMany({
      where: { businessId: user.businessId, ...(user.role === 'CASHIER' ? { userId: user.userId } : {}) },
      include: { user: { select: { name: true } } },
      orderBy: { openedAt: 'desc' },
      take: 60,
    });
    return shifts.map((s) => ({
      id: s.id,
      userName: s.user.name,
      openedAt: s.openedAt,
      closedAt: s.closedAt,
      openingCash: Number(s.openingCash),
      expectedCash: s.expectedCash === null ? null : Number(s.expectedCash),
      countedCash: s.countedCash === null ? null : Number(s.countedCash),
      note: s.note,
      varianceReason: s.varianceReason,
      tenders: storedTenders(s),
      reviewedBy: s.reviewedBy,
      reviewedAt: s.reviewedAt,
      reviewOutcome: s.reviewOutcome,
      reviewNote: s.reviewNote,
    }));
  }

  /** A manager confirms they have seen a closed shift and its differences. */
  async review(user: AuthUser, id: string, dto: { outcome?: 'OK' | 'FOLLOW_UP'; note?: string } = {}) {
    const shift = await this.prisma.shift.findFirst({ where: { id, businessId: user.businessId } });
    if (!shift) throw new NotFoundException('Shift not found');
    if (!shift.closedAt) throw new BadRequestException('Close the shift first');
    if (shift.userId === user.userId && user.role !== 'OWNER') {
      throw new ForbiddenException('Someone else has to check your shift');
    }
    if (!shift.reviewedAt) {
      const me = await this.prisma.user.findUniqueOrThrow({ where: { id: user.userId } });
      const outcome = dto.outcome ?? 'OK';
      const note = dto.note?.trim() || null;
      await this.prisma.shift.update({ where: { id }, data: { reviewedBy: me.name, reviewedAt: new Date(), reviewOutcome: outcome, reviewNote: note } });
      await audit(this.prisma, user, 'SHIFT_REVIEW', outcome === 'OK' ? 'Checked a shift' : `Checked a shift, needs follow-up${note ? `: ${note}` : ''}`, id);
    }
    return this.history(user);
  }

  private async mustBeOpen(db: Prisma.TransactionClient, user: AuthUser) {
    const shift = await db.shift.findUnique({ where: { openKey: user.userId } });
    if (!shift) throw new BadRequestException('No shift is open');
    return shift;
  }

  /** Adds up the cash this person took and paid out while the shift was open. */
  private async view(db: Prisma.TransactionClient, shift: Shift) {
    const { businessId, userId } = shift;
    const during = { gte: shift.openedAt, ...(shift.closedAt ? { lte: shift.closedAt } : {}) };
    const sales = await db.sale.findMany({
      where: { businessId, createdAt: during, order: { staffId: userId } },
      include: { payments: true },
    });
    const cashSales = money(
      sales.reduce((n, s) => {
        const cash = sum(s.payments.filter((p) => p.method === 'CASH'));
        // The change went straight back out of the drawer.
        return n + cash - Number(s.balance);
      }, 0),
    );
    const returns = await db.saleReturn.findMany({ where: { businessId, userId, createdAt: during } });
    const refunded = (method: string) => money(returns.filter((r) => r.refundMethod === method).reduce((n, r) => n + Number(r.total), 0));
    const cashRefunds = refunded('CASH');
    const repaid = await db.customerPayment.findMany({ where: { businessId, userId, createdAt: during } });
    const creditPayments = sum(repaid.filter((p) => p.method === 'CASH'));
    const deposits = await db.specialOrderPayment.findMany({ where: { businessId, userId, createdAt: during } });
    const cashDeposits = sum(deposits.filter((p) => p.method === 'CASH'));
    // What the card machine, bank and so on should show for this shift.
    const taken = (method: 'CARD' | 'BANK_TRANSFER' | 'OTHER') =>
      money(sum(sales.flatMap((s) => s.payments).filter((p) => p.method === method)) + sum(repaid.filter((p) => p.method === method)) + sum(deposits.filter((p) => p.method === method)) - refunded(method));
    const expenses = sum(await db.expense.findMany({ where: { businessId, userId, createdAt: during, fromDrawer: true } }));
    const movements = await db.cashMovement.findMany({ where: { shiftId: shift.id }, orderBy: { createdAt: 'desc' } });
    const cashIn = sum(movements.filter((m) => m.type === 'IN'));
    const cashOut = sum(movements.filter((m) => m.type === 'OUT'));
    const openingCash = Number(shift.openingCash);
    const expected = money(openingCash + cashSales + creditPayments + cashDeposits + cashIn - cashRefunds - cashOut - expenses);

    return {
      id: shift.id,
      openedAt: shift.openedAt,
      closedAt: shift.closedAt,
      openingCash,
      cashSales,
      creditPayments,
      deposits: cashDeposits,
      cashIn,
      cashOut,
      cashRefunds,
      expenses,
      // A closed shift keeps the figure it was closed against.
      expectedCash: shift.expectedCash === null ? expected : Number(shift.expectedCash),
      countedCash: shift.countedCash === null ? null : Number(shift.countedCash),
      // A closed shift keeps what it was closed against, like the cash.
      tenders: shift.closedAt && shift.expectedCard !== null
        ? storedTenders(shift)
        : {
            CARD: { expected: taken('CARD'), counted: null },
            BANK_TRANSFER: { expected: taken('BANK_TRANSFER'), counted: null },
            OTHER: { expected: taken('OTHER'), counted: null },
          },
      movements: movements.map((m) => ({ type: m.type, amount: Number(m.amount), reason: m.reason, createdAt: m.createdAt })),
    };
  }
}
