import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { qty } from '../common/money';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from '../stock/movements';
import { ReceiveTransferDto, SendTransferDto } from './transfers.dto';

@Injectable()
export class TransfersService {
  constructor(private prisma: PrismaService) {}

  async list(user: AuthUser) {
    const [transfers, names] = await Promise.all([
      this.prisma.stockTransfer.findMany({
        where: { businessId: user.businessId },
        include: { lines: true },
        orderBy: { createdAt: 'desc' },
        take: 100,
      }),
      this.names(user.businessId),
    ]);
    return transfers.map((t) => ({
      ...t,
      from: names.get(t.fromBranchId),
      to: names.get(t.toBranchId),
      // Only the shop the goods are at can act on them.
      canReceive: t.status === 'SENT' && t.toBranchId === user.branchId,
      canCancel: t.status === 'SENT' && t.fromBranchId === user.branchId,
    }));
  }

  async send(user: AuthUser, dto: SendTransferDto) {
    const { businessId, branchId } = user;
    if (dto.toBranchId === branchId) throw new BadRequestException('Choose a different shop to send to');
    const names = await this.names(businessId);
    if (!names.has(dto.toBranchId)) throw new BadRequestException('Branch not found');
    const existing = await this.prisma.stockTransfer.findUnique({ where: { businessId_clientRef: { businessId, clientRef: dto.clientRef } } });
    if (existing) return existing;
    const me = await this.who(user);

    return this.prisma.$transaction(async (tx) => {
      const transfer = await tx.stockTransfer.create({
        data: { businessId, fromBranchId: branchId, toBranchId: dto.toBranchId, note: dto.note, clientRef: dto.clientRef, sentBy: me },
      });
      for (const line of dto.lines) {
        const batch = await tx.inventory.findFirst({
          where: { id: line.inventoryId, businessId, branchId },
          include: { item: { select: { name: true, trackSerial: true } } },
        });
        if (!batch) throw new NotFoundException('That batch is not at this shop');
        const taken = await tx.inventory.updateMany({
          where: { id: batch.id, stock: { gte: line.quantity } },
          data: { stock: { decrement: line.quantity } },
        });
        if (taken.count === 0) throw new BadRequestException(`Only ${Number(batch.stock)} of ${batch.item.name} here`);
        await recordMovement(tx, { businessId, batch, type: 'TRANSFER_OUT', quantity: -line.quantity, reason: `To ${names.get(dto.toBranchId)}`, reference: transfer.id, userId: user.userId });
        await tx.stockTransferLine.create({
          data: {
            transferId: transfer.id,
            itemId: batch.itemId,
            itemName: batch.item.name,
            sourceId: batch.id,
            batchNumber: batch.batchNumber,
            purchasePrice: batch.purchasePrice,
            salesPrice: batch.salesPrice,
            expireDate: batch.expireDate,
            quantity: line.quantity,
          },
        });
      }
      await audit(tx, user, 'TRANSFER', `Sent ${dto.lines.length} product(s) to ${names.get(dto.toBranchId)}`, transfer.id);
      return tx.stockTransfer.findUniqueOrThrow({ where: { id: transfer.id }, include: { lines: true } });
    });
  }

  /** The destination counts what arrived; anything short is recorded as missing. */
  async receive(user: AuthUser, id: string, dto: ReceiveTransferDto) {
    const me = await this.who(user);
    return this.prisma.$transaction(async (tx) => {
      const transfer = await this.claim(tx, user, id, 'RECEIVED');
      if (transfer.toBranchId !== user.branchId) throw new BadRequestException('These goods are going to another shop');
      const missing: string[] = [];
      for (const line of transfer.lines) {
        const sent = Number(line.quantity);
        const got = dto.lines.find((l) => l.lineId === line.id)?.quantity ?? sent;
        if (got > sent) throw new BadRequestException(`Only ${sent} of ${line.itemName} were sent`);
        if (got > 0) await this.put(tx, user, transfer.id, line, transfer.toBranchId, got, 'Received transfer');
        if (got < sent) missing.push(`${qty(sent - got)} ${line.itemName}`);
        await tx.stockTransferLine.update({ where: { id: line.id }, data: { received: got } });
      }
      await audit(tx, user, 'TRANSFER', missing.length ? `Received transfer, missing: ${missing.join(', ')}` : 'Received transfer in full', id);
      return tx.stockTransfer.update({ where: { id }, data: { receivedBy: me, receivedAt: new Date() }, include: { lines: true } });
    });
  }

  async cancel(user: AuthUser, id: string) {
    return this.prisma.$transaction(async (tx) => {
      const transfer = await this.claim(tx, user, id, 'CANCELLED');
      if (transfer.fromBranchId !== user.branchId) throw new BadRequestException('Only the sending shop can cancel');
      for (const line of transfer.lines) {
        await this.put(tx, user, transfer.id, line, transfer.fromBranchId, Number(line.quantity), 'Transfer cancelled');
      }
      await audit(tx, user, 'TRANSFER', 'Cancelled a transfer', id);
      return transfer;
    });
  }

  /**
   * Moves stock from shops that have more than they will sell to shops running out.
   * Demand is the last 30 days of sales at each shop.
   */
  async suggestions(businessId: string) {
    const since = new Date(Date.now() - 30 * 86400000);
    const [names, items, sold] = await Promise.all([
      this.names(businessId),
      this.prisma.item.findMany({
        where: { businessId, archivedAt: null },
        select: { id: true, name: true, minStock: true, basePrice: true, costPrice: true, inventory: { select: { stock: true, branchId: true } } },
      }),
      this.prisma.orderItem.findMany({
        where: { itemId: { not: null }, order: { businessId, sale: { createdAt: { gte: since } } } },
        select: { itemId: true, quantity: true, order: { select: { sale: { select: { branchId: true } } } } },
      }),
    ]);
    if (names.size < 2) return [];
    const demand = new Map<string, number>();
    for (const l of sold) {
      const key = `${l.itemId}|${l.order.sale!.branchId}`;
      demand.set(key, (demand.get(key) ?? 0) + Number(l.quantity));
    }

    const out: { itemId: string; itemName: string; fromId: string; from: string; toId: string; to: string; quantity: number; reason: string; profit: number; tripCost: number; worthIt: boolean }[] = [];
    for (const item of items) {
      const stock = new Map<string, number>();
      for (const b of item.inventory) stock.set(b.branchId, (stock.get(b.branchId) ?? 0) + Number(b.stock));
      const rows = [...names.keys()].map((id) => {
        const have = stock.get(id) ?? 0;
        const monthly = demand.get(`${item.id}|${id}`) ?? 0;
        const carried = stock.has(id) || monthly > 0;
        // Keep at least six weeks' cover, or the minimum, where the goods are.
        const keep = Math.max(Number(item.minStock), monthly * 1.5);
        const want = carried ? Math.max(Number(item.minStock), monthly / 2) : 0;
        return { id, have, monthly, spare: have - keep, short: want - have };
      });
      for (const to of rows.filter((r) => r.short > 0 && r.monthly > 0).sort((a, b) => b.short - a.short)) {
        const from = rows.filter((r) => r.id !== to.id && r.spare >= 1).sort((a, b) => b.spare - a.spare)[0];
        if (!from) break;
        const quantity = Math.floor(Math.min(from.spare, Math.max(to.short, to.monthly - to.have)));
        if (quantity < 1) continue;
        from.spare -= quantity;
        out.push({
          itemId: item.id,
          itemName: item.name,
          fromId: from.id,
          from: names.get(from.id)!,
          toId: to.id,
          to: names.get(to.id)!,
          quantity,
          // What selling the moved goods would earn; unknown cost counts as none.
          profit: quantity * Math.max(0, Number(item.basePrice) - Number(item.costPrice ?? 0)),
          tripCost: 0,
          worthIt: true,
          reason: `${names.get(to.id)} has ${qty(to.have)} and sold ${qty(to.monthly)} in 30 days; ${names.get(from.id)} has ${qty(from.have)} and sold ${qty(from.monthly)}`,
        });
      }
    }
    // One trip carries everything on the same route, so weigh it against all of it.
    const costs = new Map((await this.prisma.branch.findMany({ where: { businessId } })).map((b) => [b.id, Number(b.transferCost)]));
    const routes = new Map<string, typeof out>();
    for (const s of out) {
      const key = `${s.fromId}|${s.toId}`;
      routes.set(key, [...(routes.get(key) ?? []), s]);
    }
    for (const load of routes.values()) {
      const tripCost = Math.max(costs.get(load[0].fromId) ?? 0, costs.get(load[0].toId) ?? 0);
      const profit = load.reduce((n, s) => n + s.profit, 0);
      for (const s of load) {
        s.tripCost = tripCost;
        s.worthIt = profit >= tripCost;
      }
    }
    return out.sort((a, b) => Number(b.worthIt) - Number(a.worthIt));
  }

  private put(
    tx: Prisma.TransactionClient,
    user: AuthUser,
    transferId: string,
    line: { itemId: string; batchNumber: string; purchasePrice: Prisma.Decimal; salesPrice: Prisma.Decimal; expireDate: Date | null },
    branchId: string,
    quantity: number,
    reason: string,
  ) {
    const { businessId } = user;
    const { itemId, batchNumber, purchasePrice, salesPrice, expireDate } = line;
    return tx.inventory
      .upsert({
        where: { itemId_batchNumber_branchId: { itemId, batchNumber, branchId } },
        update: { stock: { increment: quantity } },
        create: { businessId, itemId, batchNumber, branchId, purchasePrice, salesPrice, expireDate, stock: quantity },
      })
      .then((batch) => recordMovement(tx, { businessId, batch, type: 'TRANSFER_IN', quantity, reason, reference: transferId, userId: user.userId }));
  }

  // Only one of receive and cancel can win.
  private async claim(tx: Prisma.TransactionClient, user: AuthUser, id: string, status: 'RECEIVED' | 'CANCELLED') {
    const done = await tx.stockTransfer.updateMany({ where: { id, businessId: user.businessId, status: 'SENT' }, data: { status } });
    if (done.count === 0) throw new BadRequestException('This transfer is no longer on its way');
    return tx.stockTransfer.findUniqueOrThrow({ where: { id }, include: { lines: true } });
  }

  private async names(businessId: string) {
    const branches = await this.prisma.branch.findMany({ where: { businessId } });
    return new Map<string, string>([['', 'Main shop'], ...branches.map((b) => [b.id, b.name] as [string, string])]);
  }

  private async who(user: AuthUser) {
    const me = await this.prisma.user.findUniqueOrThrow({ where: { id: user.userId }, select: { name: true } });
    return me.name;
  }
}
