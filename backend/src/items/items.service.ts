import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Item, Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { assertValidImageBase64 } from '../common/image-validation';
import { money } from '../common/money';
import { PrismaService } from '../prisma/prisma.service';
import { recordMovement } from '../stock/movements';
import { BulkPriceDto, CreateItemDto, ImportItemsDto, VariantGridDto } from './dto/create-item.dto';
import { UpdateItemDto } from './dto/update-item.dto';

const PARTS = { components: { select: { itemId: true, quantity: true } }, units: { select: { id: true, name: true, factor: true, price: true } } } as const;

// Blank codes are stored as null so they don't collide with each other.
function clean<T extends { sku?: string | null; barcode?: string | null; extraBarcodes?: string[] }>(dto: T): T {
  const out = { ...dto };
  if (out.sku !== undefined) out.sku = out.sku?.trim() || null;
  if (out.barcode !== undefined) out.barcode = out.barcode?.trim() || null;
  if (out.extraBarcodes) out.extraBarcodes = [...new Set(out.extraBarcodes.map((c) => c.trim()).filter(Boolean))];
  const attrs = (out as { attributes?: Record<string, unknown> }).attributes;
  if (attrs) {
    // Text only, trimmed and bounded: this is for a handful of short details.
    const tidy = Object.entries(attrs).map(([k, v]) => [String(k).trim().slice(0, 40), String(v ?? '').trim().slice(0, 120)]).filter(([k, v]) => k && v);
    (out as { attributes?: Record<string, string> }).attributes = Object.fromEntries(tidy.slice(0, 20));
  }
  return out;
}

/** The fields two devices can clash over, with the name a shop owner knows them by. */
const EDITABLE: Record<string, string> = {
  name: 'name', category: 'category', basePrice: 'selling price', costPrice: 'cost price', wholesalePrice: 'wholesale price',
  taxRate: 'tax rate', minStock: 'low stock level', sku: 'SKU', barcode: 'barcode', brand: 'brand', description: 'description', variantName: 'variant',
};
const comparable = (v: unknown) => (v === null || v === undefined || v === '' ? '' : String(typeof v === 'object' ? Number(v) : v));

/**
 * Field by field: a field this device did not touch keeps whatever is stored now, and a field changed
 * both here and elsewhere (to different values) is refused so a person can choose.
 */
function mergeEdit(data: Record<string, any>, base: Record<string, unknown> | undefined, now: Record<string, any>) {
  if (!base) return;
  const clashes: string[] = [];
  for (const [key, label] of Object.entries(EDITABLE)) {
    if (!(key in data) || !(key in base)) continue;
    const mine = comparable(data[key]), was = comparable(base[key]), current = comparable(now[key]);
    if (mine === was) delete data[key];
    else if (current !== was && current !== mine) clashes.push(`${label} is now ${current || 'empty'}`);
  }
  if (clashes.length) {
    throw new ConflictException({ statusCode: 409, code: 'EDIT_CONFLICT', message: `${now.name} was changed on another device: ${clashes.join(', ')}` });
  }
}

function duplicateCodeError(err: unknown): never {
  if ((err as { code?: string }).code === 'P2002') {
    throw new ConflictException('Another item already uses that SKU or barcode');
  }
  throw err;
}

@Injectable()
export class ItemsService {
  constructor(private prisma: PrismaService) {}

  async create(user: AuthUser, dto: CreateItemDto) {
    const { components, units, ...rest } = clean(dto);
    await this.check(user.businessId, rest);
    await this.checkParts(user.businessId, undefined, rest.isBundle, components);
    this.checkUnits(units, rest);
    return this.prisma
      .$transaction(async (tx) => {
        const item = await tx.item.create({ data: { ...rest, businessId: user.businessId } });
        if (components?.length) await tx.bundleComponent.createMany({ data: components.map((c) => ({ ...c, bundleId: item.id })) });
        if (units?.length) await tx.itemUnit.createMany({ data: units.map((u) => ({ name: u.name.trim(), factor: u.factor, price: u.price ?? null, itemId: item.id })) });
        return tx.item.findUniqueOrThrow({ where: { id: item.id }, include: PARTS });
      })
      .catch(duplicateCodeError);
  }

  findAll(businessId: string, archived = false) {
    return this.prisma.item.findMany({
      where: { businessId, archivedAt: archived ? { not: null } : null },
      include: PARTS,
      orderBy: { createdAt: 'desc' },
    });
  }

  /** Makes every size and colour of a product at once, each its own item with its own stock. */
  async variantGrid(user: AuthUser, id: string, dto: VariantGridDto) {
    const parent = await this.findOne(user.businessId, id);
    if (parent.parentId) throw new BadRequestException('Add sizes and colours to the main product, not to one of its variants');
    if (parent.isBundle) throw new BadRequestException('A bundle cannot have sizes or colours');
    const sizes = (dto.sizes ?? []).map((s) => s.trim()).filter(Boolean);
    const colours = (dto.colours ?? []).map((s) => s.trim()).filter(Boolean);
    if (!sizes.length && !colours.length) throw new BadRequestException('Give at least one size or colour');
    const labels = [...new Set((sizes.length ? sizes : [null]).flatMap((s) => (colours.length ? colours : [null]).map((c) => [s, c].filter(Boolean).join(' / '))))];
    if (labels.length > 100) throw new BadRequestException('That is more than 100 variants. Split it into smaller sets.');
    const taken = new Set((await this.prisma.item.findMany({ where: { businessId: user.businessId, parentId: id }, select: { variantName: true } })).map((v) => v.variantName?.toLowerCase()));
    const fresh = labels.filter((l) => !taken.has(l.toLowerCase()));
    const code = (label: string) => label.toUpperCase().replace(/[^A-Z0-9]+/g, '-').replace(/^-|-$/g, '');
    const made = await this.prisma.$transaction(async (tx) => {
      for (const label of fresh) {
        const sku = parent.sku ? `${parent.sku}-${code(label)}` : null;
        if (sku && (await tx.item.findFirst({ where: { businessId: user.businessId, sku } }))) throw new ConflictException(`The code ${sku} is already used`);
        const variant = await tx.item.create({
          data: {
            businessId: user.businessId,
            parentId: id,
            variantName: label,
            name: `${parent.name} ${label}`,
            sku,
            category: parent.category,
            brand: parent.brand,
            unit: parent.unit,
            basePrice: parent.basePrice,
            costPrice: parent.costPrice,
            wholesalePrice: parent.wholesalePrice,
            taxRate: parent.taxRate,
            minStock: parent.minStock,
          },
        });
        if (dto.stock && dto.stock > 0) {
          const batch = await tx.inventory.create({
            data: { businessId: user.businessId, itemId: variant.id, batchNumber: 'OPENING', branchId: user.branchId, purchasePrice: parent.costPrice ?? 0, salesPrice: parent.basePrice, stock: dto.stock },
          });
          await recordMovement(tx, { businessId: user.businessId, batch, type: 'OPENING', quantity: dto.stock, userId: user.userId });
        }
      }
      await audit(tx, user, 'VARIANTS', `${fresh.length} variants added to ${parent.name}`, id);
      return fresh.length;
    });
    return { created: made, skipped: labels.length - made };
  }

  /** Other units need different names, a size above one, and cannot go on bundles or serial-numbered goods. */
  private checkUnits(units: { name: string; factor: number }[] | undefined, item: { isBundle?: boolean; trackSerial?: boolean; unit?: string }) {
    if (!units?.length) return;
    if (item.isBundle) throw new BadRequestException('A bundle is sold as it is: it cannot have other units');
    if (item.trackSerial) throw new BadRequestException('Products with serial numbers are sold one at a time: they cannot have other units');
    const names = units.map((u) => u.name.trim().toLowerCase());
    if (new Set(names).size !== names.length || names.includes((item.unit ?? 'pc').toLowerCase())) throw new BadRequestException('Each unit needs a different name');
    if (units.some((u) => u.factor <= 0)) throw new BadRequestException('A unit must hold more than zero');
  }

  /** A bundle's parts must be ordinary products of this business, never itself or another bundle. */
  private async checkParts(businessId: string, bundleId: string | undefined, isBundle: boolean | undefined, components?: { itemId: string; quantity: number }[]) {
    if (!isBundle && !components?.length) return;
    if (isBundle === false && components?.length) throw new BadRequestException('Only a bundle has parts');
    if (!components?.length) throw new BadRequestException('A bundle needs at least one product in it');
    const ids = components.map((c) => c.itemId);
    if (new Set(ids).size !== ids.length) throw new BadRequestException('A product is listed twice in this bundle');
    if (bundleId && ids.includes(bundleId)) throw new BadRequestException('A bundle cannot contain itself');
    const found = await this.prisma.item.findMany({ where: { businessId, id: { in: ids } }, select: { name: true, isBundle: true, trackSerial: true } });
    if (found.length !== ids.length) throw new BadRequestException('A product in this bundle was not found');
    const bad = found.find((f) => f.isBundle || f.trackSerial);
    if (bad) throw new BadRequestException(`${bad.name} cannot go in a bundle${bad.isBundle ? ' because it is a bundle itself' : ' because it needs serial numbers'}`);
  }

  async usual(user: AuthUser) {
    const since = new Date(Date.now() - 60 * 86400000);
    const lines = await this.prisma.orderItem.findMany({
      where: { itemId: { not: null }, order: { businessId: user.businessId, status: 'COMPLETED', sale: { createdAt: { gte: since }, branchId: user.branchId } }, item: { archivedAt: null } },
      select: { itemId: true, quantity: true, item: { select: { name: true, fractional: true } } },
      take: 5000,
      orderBy: { order: { createdAt: 'desc' } },
    });
    const byItem = new Map<string, { name: string; fractional: boolean; times: number; amounts: Map<number, number> }>();
    for (const l of lines) {
      const row = byItem.get(l.itemId!) ?? { name: l.item!.name, fractional: !!l.item!.fractional, times: 0, amounts: new Map() };
      const q = Number(l.quantity);
      row.times++;
      row.amounts.set(q, (row.amounts.get(q) ?? 0) + 1);
      byItem.set(l.itemId!, row);
    }
    return [...byItem.entries()]
      .filter(([, r]) => r.times >= 3)
      .sort((a, b) => b[1].times - a[1].times)
      .slice(0, 12)
      // The amount most often bought at once.
      .map(([itemId, r]) => ({ itemId, name: r.name, times: r.times, usualQuantity: [...r.amounts.entries()].sort((a, b) => b[1] - a[1] || a[0] - b[0])[0][0] }));
  }

  async card(user: AuthUser, id: string) {
    const { businessId } = user;
    const item = await this.findOne(businessId, id);
    const manager = ['OWNER', 'ADMIN', 'MANAGER'].includes(user.role);
    const day = (n: number) => new Date(Date.now() - n * 86400000);
    const sold = (since: Date) =>
      this.prisma.orderItem.aggregate({ _sum: { quantity: true }, where: { itemId: id, order: { businessId, status: 'COMPLETED', sale: { createdAt: { gte: since }, branchId: user.branchId } } } });
    const [batches, sold7, sold30, last, reserved, onOrder] = await Promise.all([
      this.prisma.inventory.findMany({ where: { businessId, itemId: id, branchId: user.branchId }, orderBy: [{ expireDate: 'asc' }, { createdAt: 'asc' }] }),
      sold(day(7)),
      sold(day(30)),
      this.prisma.sale.findFirst({ where: { businessId, order: { items: { some: { itemId: id } } } }, orderBy: { createdAt: 'desc' }, select: { createdAt: true } }),
      this.prisma.specialOrderLine.aggregate({ _sum: { quantity: true }, where: { itemId: id, specialOrder: { businessId, status: { in: ['OPEN', 'ORDERED', 'READY'] } } } }),
      this.prisma.purchaseOrderLine.findMany({ where: { itemId: id, order: { businessId, status: { in: ['ORDERED', 'PARTIALLY_RECEIVED'] } } }, select: { quantity: true, received: true } }),
    ]);
    const stock = batches.reduce((n, b) => n + Number(b.stock), 0);
    const card: Record<string, unknown> = {
      id: item.id,
      name: item.name,
      sku: item.sku,
      barcode: item.barcode,
      category: item.category,
      unit: item.unit,
      price: Number(item.basePrice),
      wholesalePrice: item.wholesalePrice === null ? null : Number(item.wholesalePrice),
      stock: Math.round(stock * 1000) / 1000,
      reserved: Number(reserved._sum.quantity ?? 0),
      onOrder: onOrder.reduce((n, l) => n + Number(l.quantity) - Number(l.received), 0),
      batches: batches.filter((b) => Number(b.stock) !== 0).map((b) => ({ batchNumber: b.batchNumber, stock: Number(b.stock), expireDate: b.expireDate })),
      sold7: Number(sold7._sum.quantity ?? 0),
      sold30: Number(sold30._sum.quantity ?? 0),
      lastSoldAt: last?.createdAt ?? null,
    };
    if (manager) {
      const purchases = await this.prisma.purchaseItem.findMany({
        where: { inventory: { itemId: id }, purchase: { businessId } },
        include: { purchase: { include: { supplier: { select: { name: true } } } } },
        orderBy: { createdAt: 'desc' },
        take: 20,
      });
      card.cost = item.costPrice === null ? null : Number(item.costPrice);
      card.margin = item.costPrice === null || Number(item.basePrice) <= 0 ? null : Math.round(((Number(item.basePrice) - Number(item.costPrice)) / Number(item.basePrice)) * 100);
      card.lastPurchase = purchases[0] ? { date: purchases[0].createdAt, supplier: purchases[0].purchase.supplier.name, unitCost: Number(purchases[0].unitCost), quantity: Number(purchases[0].quantity) } : null;
      card.suppliers = [...new Set(purchases.map((p) => p.purchase.supplier.name))].slice(0, 4);
    }
    return card;
  }

  async findOne(businessId: string, id: string) {
    // Another business's product answers exactly like one that does not exist.
    const item = await this.prisma.item.findFirst({ where: { id, businessId }, include: PARTS });
    if (!item) throw new NotFoundException('Item not found');
    return item;
  }

  async update(user: AuthUser, id: string, dto: UpdateItemDto) {
    const before = await this.findOne(user.businessId, id);
    const { components, units, base, ...data } = clean(dto);
    mergeEdit(data, base, before);
    await this.check(user.businessId, data, id);
    if (units !== undefined) this.checkUnits(units, { isBundle: data.isBundle ?? before.isBundle, trackSerial: data.trackSerial ?? before.trackSerial, unit: data.unit ?? before.unit });
    if (data.isBundle !== undefined && data.isBundle !== before.isBundle) {
      const sold = await this.prisma.inventory.count({ where: { itemId: id } });
      if (sold > 0) throw new BadRequestException('This product already has stock of its own, so it cannot be made a bundle');
    }
    // Turning a bundle back into a plain product drops its parts.
    const parts = data.isBundle === false ? [] : components;
    if (parts !== undefined || (data.isBundle !== undefined && data.isBundle !== before.isBundle)) {
      await this.checkParts(user.businessId, id, data.isBundle ?? before.isBundle, parts);
    }
    const item = await this.prisma
      .$transaction(async (tx) => {
        const updated = await tx.item.update({ where: { id }, data });
        if (units !== undefined) {
          await tx.itemUnit.deleteMany({ where: { itemId: id } });
          if (units.length) await tx.itemUnit.createMany({ data: units.map((u) => ({ name: u.name.trim(), factor: u.factor, price: u.price ?? null, itemId: id })) });
        }
        if (parts) {
          await tx.bundleComponent.deleteMany({ where: { bundleId: id } });
          if (parts.length) await tx.bundleComponent.createMany({ data: parts.map((c) => ({ ...c, bundleId: id })) });
        }
        return updated;
      })
      .catch(duplicateCodeError);
    if (Number(before.basePrice) !== Number(item.basePrice)) await this.auditPrice(user, before, item);
    // With its parts, so the app shows a bundle as it now is.
    return this.findOne(user.businessId, id);
  }

  /** Items that have been sold or stocked are archived, so history stays intact. */
  async archive(user: AuthUser, id: string, archived: boolean) {
    const item = await this.findOne(user.businessId, id);
    await audit(this.prisma, user, archived ? 'ITEM_ARCHIVED' : 'ITEM_RESTORED', item.name, id);
    return this.prisma.item.update({ where: { id }, data: { archivedAt: archived ? new Date() : null } });
  }

  async remove(user: AuthUser, id: string) {
    const item = await this.findOne(user.businessId, id);
    const used =
      (await this.prisma.orderItem.count({ where: { itemId: id } })) +
      (await this.prisma.inventory.count({ where: { itemId: id } }));
    if (used) return this.archive(user, id, true);
    await audit(this.prisma, user, 'ITEM_DELETED', item.name, id);
    return this.prisma.item.delete({ where: { id } });
  }

  async duplicate(user: AuthUser, id: string) {
    const { id: _, createdAt, updatedAt, archivedAt, sku, barcode, extraBarcodes, components, units, attributes, ...copy } = await this.findOne(user.businessId, id);
    return this.prisma.$transaction(async (tx) => {
      const made = await tx.item.create({ data: { ...copy, attributes: attributes ?? undefined, name: `${copy.name} (copy)` } });
      // A copied bundle is made of the same parts.
      if (components.length) await tx.bundleComponent.createMany({ data: components.map((c) => ({ itemId: c.itemId, quantity: c.quantity, bundleId: made.id })) });
      if (units.length) await tx.itemUnit.createMany({ data: units.map((u) => ({ name: u.name, factor: u.factor, price: u.price, itemId: made.id })) });
      return made;
    });
  }

  async bulkPrice(user: AuthUser, dto: BulkPriceDto) {
    const items = await this.prisma.item.findMany({ where: { id: { in: dto.ids }, businessId: user.businessId } });
    const price = (old: number) =>
      money(dto.mode === 'PERCENT' ? old * (1 + dto.value / 100) : dto.mode === 'AMOUNT' ? old + dto.value : dto.value);
    const changes = items.map((i) => ({ item: i, price: price(Number(i.basePrice)) }));
    const bad = changes.find((c) => c.price <= 0);
    if (bad) throw new BadRequestException(`${bad.item.name} would have no price`);
    await this.prisma.$transaction(async (tx) => {
      for (const c of changes) await tx.item.update({ where: { id: c.item.id }, data: { basePrice: c.price } });
      const how = dto.mode === 'PERCENT' ? `${dto.value}%` : dto.mode === 'AMOUNT' ? `by ${dto.value}` : `to ${dto.value}`;
      await audit(tx, user, 'BULK_PRICE', `${changes.length} prices changed ${how}`);
      for (const c of changes) {
        await audit(tx, user, 'PRICE_CHANGED', `${c.item.name}: ${Number(c.item.basePrice)} to ${c.price}`, c.item.id);
      }
    });
    return { updated: changes.length };
  }

  /** Adds new products and updates ones matched by SKU or barcode. Bad rows are reported, not saved. */
  async import(user: AuthUser, dto: ImportItemsDto) {
    const { businessId } = user;
    const errors: { row: number; message: string }[] = [];
    let created = 0;
    let updated = 0;
    for (const [index, raw] of dto.rows.entries()) {
      const { stock, ...data } = clean(raw);
      try {
        const codes = [data.sku ? { sku: data.sku } : null, data.barcode ? { barcode: data.barcode } : null].filter(Boolean);
        const existing = codes.length
          ? await this.prisma.item.findFirst({ where: { businessId, OR: codes as Prisma.ItemWhereInput[] } })
          : null;
        await this.check(businessId, data, existing?.id);
        if (existing) {
          // Blank cells leave what is already there.
          const changes = Object.fromEntries(Object.entries(data).filter(([, v]) => v !== null && v !== undefined));
          await this.prisma.item.update({ where: { id: existing.id }, data: changes });
          updated++;
        } else {
          await this.prisma.$transaction(async (tx) => {
            const item = await tx.item.create({ data: { ...data, businessId } });
            if (stock) {
              const batch = await tx.inventory.create({
                data: {
                  businessId,
                  itemId: item.id,
                  batchNumber: 'OPENING',
                  branchId: user.branchId,
                  purchasePrice: data.costPrice ?? 0,
                  salesPrice: data.basePrice,
                  stock,
                },
              });
              await recordMovement(tx, { businessId, batch, type: 'OPENING', quantity: stock, userId: user.userId });
            }
          });
          created++;
        }
      } catch (err) {
        const message = (err as { code?: string }).code === 'P2002' ? 'SKU or barcode already in use' : (err as Error).message;
        errors.push({ row: index + 1, message });
      }
    }
    await audit(this.prisma, user, 'IMPORT', `${created} products added, ${updated} updated, ${errors.length} rejected`);
    return { created, updated, errors };
  }

  private auditPrice(user: AuthUser, before: Item, after: Item) {
    return audit(this.prisma, user, 'PRICE_CHANGED', `${after.name}: ${Number(before.basePrice)} to ${Number(after.basePrice)}`, after.id);
  }

  /** A barcode must point at one product, whether it is its main or an extra one. */
  private async check(businessId: string, dto: Partial<CreateItemDto>, id?: string) {
    if (dto.imageBase64) assertValidImageBase64(dto.imageBase64, 'Product image');
    const codes = [dto.barcode, ...(dto.extraBarcodes ?? [])].filter((c): c is string => !!c);
    if (codes.length) {
      const taken = await this.prisma.item.findFirst({
        where: {
          businessId,
          ...(id ? { id: { not: id } } : {}),
          OR: [{ barcode: { in: codes } }, { extraBarcodes: { hasSome: codes } }],
        },
      });
      if (taken) throw new ConflictException(`${taken.name} already uses that barcode`);
    }
    if (dto.parentId) {
      const parent = await this.prisma.item.findFirst({ where: { id: dto.parentId, businessId } });
      if (!parent || parent.parentId || parent.id === id) throw new BadRequestException('Choose a main product for this variant');
    }
  }
}
