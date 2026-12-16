import { BadRequestException } from '@nestjs/common';
import type { Prisma } from '@prisma/client';

type Db = Prisma.TransactionClient | { item: Prisma.TransactionClient['item'] };

/** Bundles have no stock of their own, so nothing can be bought or counted into one. */
export async function assertNotBundle(db: Db, businessId: string, itemIds: string[]) {
  const bundle = await db.item.findFirst({ where: { businessId, id: { in: itemIds }, isBundle: true }, select: { name: true } });
  if (bundle) throw new BadRequestException(`${bundle.name} is a bundle: its stock comes from the products it is made of`);
}
