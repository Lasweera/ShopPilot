import { Injectable, NotFoundException } from '@nestjs/common';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';
import { CreateExpenseDto } from './expenses.dto';
import { dropFile, keepFile, openFile } from '../common/files';

// Lists say whether there is a photo, without carrying it.
function brief<T extends { attachmentBase64: string | null }>({ attachmentBase64, ...expense }: T) {
  return { ...expense, hasAttachment: attachmentBase64 !== null };
}

@Injectable()
export class ExpensesService {
  constructor(private prisma: PrismaService) {}

  async create(user: AuthUser, dto: CreateExpenseDto) {
    const { businessId } = user;
    const existing = await this.prisma.expense.findUnique({
      where: { businessId_clientRef: { businessId, clientRef: dto.clientRef } },
    });
    if (existing) return brief(existing);
    return brief(await this.prisma.expense.create({
      data: {
        ...dto,
        attachmentBase64: await keepFile(businessId, dto.attachmentBase64),
        date: new Date(dto.date),
        fromDrawer: dto.paymentMethod === 'CASH' && (dto.fromDrawer ?? false),
        businessId,
        userId: user.userId,
      },
    }));
  }

  async findAll(businessId: string, from?: string, to?: string) {
    const rows = await this.prisma.expense.findMany({
      where: {
        businessId,
        ...(from || to ? { date: { ...(from ? { gte: new Date(from) } : {}), ...(to ? { lte: new Date(to) } : {}) } } : {}),
      },
      orderBy: [{ date: 'desc' }, { createdAt: 'desc' }],
    });
    return rows.map(brief);
  }

  async attachment(businessId: string, id: string) {
    const expense = await this.prisma.expense.findFirst({ where: { id, businessId }, select: { attachmentBase64: true } });
    if (!expense?.attachmentBase64) throw new NotFoundException('No receipt is attached');
    return { attachmentBase64: await openFile(businessId, expense.attachmentBase64) };
  }

  async remove(businessId: string, id: string) {
    const kept = await this.prisma.expense.findFirst({ where: { id, businessId }, select: { attachmentBase64: true } });
    const removed = await this.prisma.expense.deleteMany({ where: { id, businessId } });
    if (removed.count === 0) throw new NotFoundException('Expense not found');
    await dropFile(businessId, kept?.attachmentBase64);
    return { deleted: true };
  }
}
