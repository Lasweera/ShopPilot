import { assertNotBundle } from '../items/bundles';
import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from '../stock/movements';
import { receiveSerials } from '../stock/serials';
import { money } from '../common/money';
import { CreatePurchaseDto } from './dto/create-purchase.dto';

@Injectable()
export class PurchasesService {
  constructor(private prisma: PrismaService) {}

  async create(businessId: string, dto: CreatePurchaseDto, userId?: string, branchId = '') {
    const supplier = await this.prisma.supplier.findUnique({ where: { id: dto.supplierId } });
    if (!supplier) throw new BadRequestException('Supplier not found');
    if (supplier.businessId !== businessId) throw new ForbiddenException();
    await assertNotBundle(this.prisma, businessId, dto.items.map((l) => l.itemId));

    if (dto.clientRef) {
      const seen = await this.prisma.purchase.findUnique({
        where: { businessId_clientRef: { businessId, clientRef: dto.clientRef } },
        include: { items: { include: { inventory: true } }, supplier: true },
      });
      if (seen) return { ...seen, costChanges: [] };
    }

    return this.prisma.$transaction(async (tx) => {
      const order = dto.purchaseOrderId
        ? await tx.purchaseOrder.findFirst({
            where: { id: dto.purchaseOrderId, businessId, supplierId: dto.supplierId },
            include: { lines: true },
          })
        : null;
      if (dto.purchaseOrderId && (!order || !['ORDERED', 'PARTIALLY_RECEIVED'].includes(order.status))) {
        throw new BadRequestException('That purchase order is not waiting for goods');
      }

      let totalAmount = 0;
      const costChanges: { itemName: string; previous: number; now: number; percent: number }[] = [];
      const purchase = await tx.purchase.create({
        data: {
          supplierId: dto.supplierId,
          businessId,
          totalAmount: 0,
          tax: dto.tax ?? 0,
          invoiceNumber: dto.invoiceNumber,
          invoiceDate: dto.invoiceDate ? new Date(dto.invoiceDate) : undefined,
          dueDate: dto.dueDate ? new Date(dto.dueDate) : undefined,
          note: dto.note,
          purchaseOrderId: order?.id,
          clientRef: dto.clientRef,
        },
      });

      for (const line of dto.items) {
        const item = await tx.item.findUnique({ where: { id: line.itemId } });
        if (!item || item.businessId !== businessId) {
          throw new BadRequestException(`Item ${line.itemId} not found for this business`);
        }

        const last = await tx.purchaseItem.findFirst({
          where: { inventory: { itemId: line.itemId }, purchaseId: { not: purchase.id } },
          orderBy: { createdAt: 'desc' },
        });
        const previous = Number(last?.unitCost ?? item.costPrice ?? 0);
        // A rise of 5% or more is worth a look before the selling price is left as it is.
        if (previous > 0 && line.unitCost >= previous * 1.05) {
          costChanges.push({ itemName: item.name, previous, now: line.unitCost, percent: money((line.unitCost / previous - 1) * 100) });
        }

        const where = { itemId_batchNumber_branchId: { itemId: line.itemId, batchNumber: line.batchNumber, branchId } };
        const existingBatch = await tx.inventory.findUnique({ where });
        const prices = { purchasePrice: line.unitCost, salesPrice: line.salesPrice };
        const expireDate = line.expireDate ? new Date(line.expireDate) : undefined;
        const inventory = existingBatch
          ? await tx.inventory.update({
              where: { id: existingBatch.id },
              data: { ...prices, expireDate, stock: { increment: line.quantity } },
            })
          : await tx.inventory.create({
              data: { ...prices, expireDate, itemId: line.itemId, batchNumber: line.batchNumber, stock: line.quantity, businessId, branchId },
            });

        await receiveSerials(tx, businessId, item, line.quantity, line.serials);

        await tx.purchaseItem.create({
          data: {
            purchaseId: purchase.id,
            inventoryId: inventory.id,
            quantity: line.quantity,
            unitCost: line.unitCost,
            damaged: line.damaged ?? 0,
          },
        });

        if (line.quantity > 0) {
          await recordMovement(tx, { businessId, batch: inventory, type: 'PURCHASE', quantity: line.quantity, reference: purchase.id, userId });
          await tx.item.update({ where: { id: item.id }, data: { costPrice: line.unitCost } });
        }
        totalAmount += line.quantity * line.unitCost;

        const ordered = order?.lines.find((l) => l.itemId === line.itemId);
        if (ordered) {
          await tx.purchaseOrderLine.update({ where: { id: ordered.id }, data: { received: { increment: line.quantity } } });
        }
      }

      totalAmount = money(totalAmount + (dto.tax ?? 0));
      if (order) {
        const lines = await tx.purchaseOrderLine.findMany({ where: { orderId: order.id } });
        const complete = lines.every((l) => Number(l.received) >= Number(l.quantity));
        await tx.purchaseOrder.update({ where: { id: order.id }, data: { status: complete ? 'RECEIVED' : 'PARTIALLY_RECEIVED' } });
      }
      if (dto.paid) {
        if (dto.paid > totalAmount) throw new BadRequestException('Paid more than the invoice comes to');
        await tx.supplierPayment.create({
          data: {
            businessId,
            supplierId: dto.supplierId,
            amount: dto.paid,
            method: dto.paidBy ?? 'CASH',
            note: dto.invoiceNumber ? `Invoice ${dto.invoiceNumber}` : 'Paid on purchase',
            clientRef: purchase.id,
          },
        });
      }

      const saved = await tx.purchase.update({
        where: { id: purchase.id },
        data: { totalAmount },
        include: { items: { include: { inventory: true } }, supplier: true },
      });
      return { ...saved, costChanges };
    });
  }

  findAll(businessId: string) {
    return this.prisma.purchase.findMany({
      where: { businessId },
      include: { supplier: true, items: { include: { inventory: { include: { item: { select: { name: true } } } } } } },
      orderBy: { createdAt: 'desc' },
    });
  }

  async findOne(businessId: string, id: string) {
    const purchase = await this.prisma.purchase.findUnique({
      where: { id },
      include: { supplier: true, items: { include: { inventory: { include: { item: true } } } } },
    });
    if (!purchase) throw new NotFoundException('Purchase not found');
    if (purchase.businessId !== businessId) throw new ForbiddenException();
    return purchase;
  }
}
