import { BadRequestException } from '@nestjs/common';
import { Prisma } from '@prisma/client';

/** Puts newly received units on record. The count must match what was received. */
export async function receiveSerials(
  tx: Prisma.TransactionClient,
  businessId: string,
  item: { id: string; name: string; trackSerial: boolean },
  quantity: number,
  serials: string[] | undefined,
) {
  if (!item.trackSerial) return;
  const list = [...new Set((serials ?? []).map((s) => s.trim()).filter(Boolean))];
  if (list.length !== quantity) throw new BadRequestException(`${item.name} needs ${quantity} different serial numbers`);
  for (const serial of list) {
    const where = { itemId_serial: { itemId: item.id, serial } };
    const existing = await tx.serialNumber.findUnique({ where });
    if (existing?.status === 'IN_STOCK') throw new BadRequestException(`Serial ${serial} is already in stock`);
    await tx.serialNumber.upsert({
      where,
      create: { businessId, itemId: item.id, serial },
      update: { status: 'IN_STOCK', orderItemId: null },
    });
  }
}
