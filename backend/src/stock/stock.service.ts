import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { MovementType, Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from './movements';
import { qty } from '../common/money';
import { audit } from '../common/audit';
import { AdjustStockDto, StockCountDto } from './stock.dto';

@Injectable()
export class StockService {
  constructor(private prisma: PrismaService) {}

  async adjust(user: AuthUser, dto: AdjustStockDto) {
    const quantity = dto.type === 'ADJUSTMENT' ? dto.quantity : -Math.abs(dto.quantity);
    if (dto.clientRef && (await this.seen(user.businessId, dto.clientRef))) return { applied: 0 };
    await this.prisma.$transaction((tx) =>
      this.change(tx, user, dto.inventoryId, quantity, dto.type, dto.reason, dto.clientRef),
    );
    return { applied: 1 };
  }

  async count(user: AuthUser, dto: StockCountDto) {
    const lines = dto.lines.filter((l) => l.counted !== l.expected);
    const ref = (inventoryId: string) => `${dto.clientRef}:${inventoryId}`;
    if (lines.length && (await this.seen(user.businessId, ref(lines[0].inventoryId)))) return { applied: 0 };
    await this.prisma.$transaction(async (tx) => {
      for (const l of lines) {
        await this.change(tx, user, l.inventoryId, qty(l.counted - l.expected), 'COUNT', dto.note || 'Stock count', ref(l.inventoryId));
      }
    });
    return { applied: lines.length };
  }

  async movements(businessId: string, itemId?: string, all = false) {
    const rows = await this.prisma.stockMovement.findMany({
      where: { businessId, ...(itemId ? { itemId } : {}) },
      include: { item: { select: { name: true } }, user: { select: { name: true } } },
      orderBy: { createdAt: 'desc' },
      // An export wants the whole history; the screen wants the recent part.
      take: all ? 50000 : 200,
    });
    const devices = await this.prisma.device.findMany({ where: { businessId, id: { in: [...new Set(rows.flatMap((r) => r.deviceId ?? []))] } }, select: { id: true, name: true } });
    const names = new Map(devices.map((d) => [d.id, d.name]));
    return rows.map(({ item, user, ...m }) => ({ ...m, itemName: item.name, userName: user?.name ?? null, deviceName: m.deviceId ? (names.get(m.deviceId) ?? null) : null }));
  }

  private seen(businessId: string, clientRef: string) {
    return this.prisma.stockMovement.findUnique({ where: { businessId_clientRef: { businessId, clientRef } } });
  }

  private async change(
    tx: Prisma.TransactionClient,
    user: AuthUser,
    inventoryId: string,
    quantity: number,
    type: MovementType,
    reason: string,
    clientRef?: string,
  ) {
    const batch = await tx.inventory.findFirst({
      where: { id: inventoryId, businessId: user.businessId },
      include: { item: { select: { name: true } } },
    });
    if (!batch) throw new NotFoundException('Inventory batch not found');
    // Guarded in the database: stock can never go below zero.
    const changed = await tx.inventory.updateMany({
      where: { id: batch.id, ...(quantity < 0 ? { stock: { gte: -quantity } } : {}) },
      data: { stock: { increment: quantity } },
    });
    if (changed.count === 0) {
      throw new BadRequestException(`Only ${batch.stock} of ${batch.item.name} left in batch ${batch.batchNumber}`);
    }
    await recordMovement(tx, { businessId: user.businessId, batch, type, quantity, reason, clientRef, userId: user.userId });
    await audit(tx, user, 'STOCK_' + type, `${batch.item.name}: ${quantity > 0 ? '+' : ''}${quantity} (${reason})`, batch.itemId);
  }
}
