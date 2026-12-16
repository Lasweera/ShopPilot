import { assertNotBundle } from '../items/bundles';
import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from '../stock/movements';
import { receiveSerials } from '../stock/serials';
import { qty } from '../common/money';
import { CreateInventoryDto } from './dto/create-inventory.dto';
import { UpdateInventoryDto } from './dto/update-inventory.dto';

@Injectable()
export class InventoryService {
  constructor(private prisma: PrismaService) {}

  async create(businessId: string, dto: CreateInventoryDto, userId?: string, branchId = '') {
    await this.assertItemBelongsToBusiness(businessId, dto.itemId);
    await assertNotBundle(this.prisma, businessId, [dto.itemId]);

    return this.prisma.$transaction(async (tx) => {
      const existing = await tx.inventory.findUnique({
        where: { itemId_batchNumber_branchId: { itemId: dto.itemId, batchNumber: dto.batchNumber, branchId } },
      });
      const prices = { purchasePrice: dto.purchasePrice, salesPrice: dto.salesPrice };
      const expireDate = dto.expireDate ? new Date(dto.expireDate) : undefined;
      const batch = existing
        ? await tx.inventory.update({
            where: { id: existing.id },
            data: { ...prices, expireDate, stock: { increment: dto.stock } },
          })
        : await tx.inventory.create({
            data: { ...prices, expireDate, itemId: dto.itemId, batchNumber: dto.batchNumber, stock: dto.stock, businessId, branchId },
          });
      const item = await tx.item.findUniqueOrThrow({ where: { id: dto.itemId } });
      await receiveSerials(tx, businessId, item, dto.stock, dto.serials);
      if (dto.stock) await recordMovement(tx, { businessId, batch, type: 'OPENING', quantity: dto.stock, userId });
      return batch;
    });
  }

  findAll(businessId: string, itemId?: string, branchId = '') {
    return this.prisma.inventory.findMany({
      where: { businessId, branchId, ...(itemId ? { itemId } : {}) },
      include: { item: { select: { name: true } }, location: { select: { id: true, name: true } } },
      orderBy: { createdAt: 'desc' },
    });
  }

  async findOne(businessId: string, id: string) {
    const batch = await this.prisma.inventory.findUnique({ where: { id }, include: { item: { select: { name: true } } } });
    if (!batch) throw new NotFoundException('Inventory batch not found');
    if (batch.businessId !== businessId) throw new ForbiddenException();
    return batch;
  }

  async update(businessId: string, id: string, dto: UpdateInventoryDto, userId?: string) {
    const before = await this.findOne(businessId, id);
    return this.prisma.$transaction(async (tx) => {
      const batch = await tx.inventory.update({
        where: { id },
        data: { ...dto, expireDate: dto.expireDate ? new Date(dto.expireDate) : undefined },
      });
      const change = qty(Number(batch.stock) - Number(before.stock));
      if (change) {
        await recordMovement(tx, { businessId, batch, type: 'ADJUSTMENT', quantity: change, reason: 'Batch edited', userId });
      }
      return batch;
    });
  }

  async remove(businessId: string, id: string, userId?: string) {
    const batch = await this.findOne(businessId, id);
    return this.prisma.$transaction(async (tx) => {
      if (Number(batch.stock)) {
        await recordMovement(tx, { businessId, batch, type: 'ADJUSTMENT', quantity: -Number(batch.stock), reason: 'Batch deleted', userId });
      }
      return tx.inventory.delete({ where: { id } });
    });
  }

  private async assertItemBelongsToBusiness(businessId: string, itemId: string) {
    const item = await this.prisma.item.findUnique({ where: { id: itemId } });
    if (!item) throw new BadRequestException('Item not found');
    if (item.businessId !== businessId) throw new ForbiddenException();
  }
}
