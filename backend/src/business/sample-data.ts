import { BadRequestException } from '@nestjs/common';
import { audit } from '../common/audit';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from '../stock/movements';
import type { AuthUser } from '../auth/strategies/jwt.strategy';

const SAMPLES: Record<string, { name: string; price: number; cost: number; unit?: string }[]> = {
  GROCERY: [
    { name: 'Sample: Rice 1kg', price: 260, cost: 220 }, { name: 'Sample: Sugar 1kg', price: 250, cost: 215 }, { name: 'Sample: Tea 200g', price: 520, cost: 430 },
    { name: 'Sample: Milk powder 400g', price: 1250, cost: 1100 }, { name: 'Sample: Bread', price: 150, cost: 120 }, { name: 'Sample: Eggs (each)', price: 45, cost: 38 },
  ],
  CLOTHING: [
    { name: 'Sample: T-shirt', price: 1800, cost: 1100 }, { name: 'Sample: Jeans', price: 4500, cost: 3000 }, { name: 'Sample: Socks pair', price: 450, cost: 250 },
    { name: 'Sample: Cap', price: 900, cost: 500 }, { name: 'Sample: Belt', price: 1500, cost: 900 }, { name: 'Sample: Sandals', price: 2500, cost: 1600 },
  ],
  ELECTRONICS: [
    { name: 'Sample: USB cable', price: 650, cost: 380 }, { name: 'Sample: Phone charger', price: 1800, cost: 1100 }, { name: 'Sample: Earphones', price: 1500, cost: 800 },
    { name: 'Sample: Power bank', price: 5500, cost: 4000 }, { name: 'Sample: Memory card 64GB', price: 3200, cost: 2400 }, { name: 'Sample: Phone cover', price: 900, cost: 450 },
  ],
};
SAMPLES.HARDWARE = [
  { name: 'Sample: Nails 1kg', price: 480, cost: 360 }, { name: 'Sample: Hammer', price: 1800, cost: 1200 }, { name: 'Sample: Paint 1L', price: 2400, cost: 1800 },
  { name: 'Sample: Screwdriver set', price: 1600, cost: 1000 }, { name: 'Sample: Cement bag', price: 1900, cost: 1700 }, { name: 'Sample: Tape measure', price: 650, cost: 400 },
];
SAMPLES.COSMETICS = [
  { name: 'Sample: Face cream', price: 1800, cost: 1100 }, { name: 'Sample: Shampoo', price: 950, cost: 650 }, { name: 'Sample: Soap', price: 180, cost: 120 },
  { name: 'Sample: Lip balm', price: 450, cost: 250 }, { name: 'Sample: Perfume', price: 4500, cost: 3000 }, { name: 'Sample: Hair oil', price: 700, cost: 450 },
];
SAMPLES.STATIONERY = [
  { name: 'Sample: Exercise book', price: 140, cost: 90 }, { name: 'Sample: Pen', price: 40, cost: 25 }, { name: 'Sample: Pencil box', price: 600, cost: 380 },
  { name: 'Sample: Gift wrap', price: 120, cost: 60 }, { name: 'Sample: Scissors', price: 350, cost: 200 }, { name: 'Sample: Marker set', price: 800, cost: 520 },
];
SAMPLES.GENERAL = SAMPLES.GROCERY;

/** Adds a few made-up products with stock, so a new owner can try selling. Marked, so they can go in one step. */
export async function addSamples(db: PrismaService, user: AuthUser) {
  const business = await db.business.findUniqueOrThrow({ where: { id: user.businessId }, select: { shopCategory: true } });
  if (await db.item.count({ where: { businessId: user.businessId, isSample: true } })) throw new BadRequestException('Sample products are already added');
  const list = SAMPLES[business.shopCategory ?? 'GENERAL'] ?? SAMPLES.GENERAL;
  await db.$transaction(async (tx) => {
    for (const s of list) {
      const item = await tx.item.create({ data: { businessId: user.businessId, name: s.name, basePrice: s.price, costPrice: s.cost, category: 'Sample', isSample: true } });
      const batch = await tx.inventory.create({ data: { businessId: user.businessId, itemId: item.id, batchNumber: 'SAMPLE', branchId: user.branchId, purchasePrice: s.cost, salesPrice: s.price, stock: 20 } });
      await recordMovement(tx, { businessId: user.businessId, batch, type: 'OPENING', quantity: 20, userId: user.userId, reason: 'Sample product' });
    }
    await audit(tx, user, 'SAMPLE_DATA', `Added ${list.length} sample products`);
  });
  return { added: list.length };
}

/** Takes the sample products away. Ones already sold are archived instead, so sales history stays whole. */
export async function removeSamples(db: PrismaService, user: AuthUser) {
  const samples = await db.item.findMany({ where: { businessId: user.businessId, isSample: true }, select: { id: true } });
  let removed = 0;
  let archived = 0;
  for (const { id } of samples) {
    const sold = await db.orderItem.count({ where: { itemId: id } });
    if (sold) {
      await db.item.update({ where: { id }, data: { archivedAt: new Date() } });
      archived++;
      continue;
    }
    await db.$transaction([db.stockMovement.deleteMany({ where: { itemId: id } }), db.inventory.deleteMany({ where: { itemId: id } }), db.item.delete({ where: { id } })]);
    removed++;
  }
  await audit(db, user, 'SAMPLE_DATA', `Removed ${removed} sample products, archived ${archived}`);
  return { removed, archived };
}
