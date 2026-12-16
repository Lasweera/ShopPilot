import { BadRequestException, ConflictException } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { hashPassword } from '../common/passwords';
import { randomBytes, randomUUID } from 'crypto';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { PrismaService } from '../prisma/prisma.service';

type Row = Record<string, any>;

// Every field that points at another record. All of them are rewritten, so a
// file can never attach its rows to anything that is not in the file.
const LINKS = new Set([
  'itemId', 'supplierId', 'purchaseId', 'inventoryId', 'orderId', 'saleId', 'returnId', 'orderItemId',
  'customerId', 'groupId', 'shiftId', 'userId', 'staffId', 'parentId', 'purchaseOrderId', 'transferId',
  'fromBranchId', 'toBranchId', 'branchId', 'sourceId', 'exchangeOfId', 'specialOrderId', 'bundleId', 'locationId',
]);
const SECTIONS = ['staff', 'items', 'inventory', 'suppliers', 'purchases', 'supplierPayments', 'purchaseOrders', 'customers', 'customerGroups', 'customerPayments', 'orders', 'sales', 'returns', 'expenses', 'shifts', 'movements', 'branches', 'transfers', 'serialNumbers', 'audit'];
const CHILDREN: Record<string, string> = { purchases: 'items', purchaseOrders: 'lines', orders: 'items', sales: 'payments', returns: 'lines', shifts: 'movements', transfers: 'lines' };

/** Puts a downloaded copy into an empty business. Nothing existing is overwritten. */
export async function restore(prisma: PrismaService, user: AuthUser, file: Row) {
  const { businessId } = user;
  if (!file || typeof file.business?.id !== 'string' || SECTIONS.some((s) => !Array.isArray(file[s]))) {
    throw new BadRequestException('This is not a ShopPilot backup file.');
  }
  const where = { businessId };
  const counts = await Promise.all([
    prisma.item.count({ where }),
    prisma.order.count({ where }),
    prisma.customer.count({ where }),
    prisma.supplier.count({ where }),
    prisma.expense.count({ where }),
  ]);
  if (counts.some((n) => n > 0)) {
    throw new ConflictException('A backup can only be restored into a new, empty shop. This one already has records.');
  }

  const me = await prisma.user.findUniqueOrThrow({ where: { id: user.userId } });
  const staff: Row[] = file.staff;
  // The signed-in owner takes the place of the owner in the file.
  const oldOwner = staff.find((s) => s.role === 'OWNER');

  // New ids throughout, so it also works where the original still exists.
  const ids = new Map<string, string>([['', ''], [file.business.id, businessId]]);
  const rowsIn = (section: string): Row[] => [...file[section], ...(CHILDREN[section] ? file[section].flatMap((r: Row) => r[CHILDREN[section]] ?? []) : [])];
  for (const section of [...SECTIONS, 'purchaseReturns', 'specialOrders', 'specialOrderLines', 'specialOrderPayments', 'bundleComponents', 'itemUnits', 'storageLocations']) {
    if (!Array.isArray(file[section])) continue;
    for (const row of rowsIn(section)) if (typeof row.id === 'string') ids.set(row.id, randomUUID());
  }
  if (oldOwner) ids.set(oldOwner.id, user.userId);

  const id = (old: unknown) => {
    if (typeof old !== 'string') return old;
    // Something since deleted: a fresh id, which the database refuses if it matters.
    if (!ids.has(old)) ids.set(old, randomUUID());
    return ids.get(old)!;
  };
  const clean = (row: Row, child?: string): Row => {
    const out: Row = {};
    for (const [key, value] of Object.entries(row)) {
      if (key === child) continue;
      if (key === 'id') out[key] = id(value);
      else if (key === 'businessId') out[key] = businessId;
      else if (LINKS.has(key)) out[key] = id(value);
      else if (key === 'entityId') out[key] = typeof value === 'string' ? (ids.get(value) ?? value) : value;
      else out[key] = value;
    }
    return out;
  };
  const list = (section: string) => (file[section] ?? []).map((r: Row) => clean(r, CHILDREN[section]));
  const children = (section: string) => (file[section] ?? []).flatMap((r: Row) => (r[CHILDREN[section]] ?? []).map((c: Row) => clean(c)));

  // Staff come back with new passwords; the old ones are never in the file.
  const passwords: { name: string; email: string; password: string }[] = [];
  const users: Prisma.UserCreateManyInput[] = [];
  for (const s of staff) {
    if (s === oldOwner) continue;
    let email = String(s.email).toLowerCase();
    if (email === me.email) {
      ids.set(s.id, user.userId);
      continue;
    }
    // Sign-in addresses are unique across all shops.
    if (await prisma.user.findUnique({ where: { email } })) email = email.replace('@', `+restored${randomBytes(3).toString('hex')}@`);
    const password = randomBytes(9).toString('base64url');
    passwords.push({ name: s.name, email, password });
    users.push({
      id: id(s.id) as string,
      businessId,
      name: s.name,
      email,
      role: s.role === 'OWNER' ? 'ADMIN' : s.role,
      isActive: s.isActive,
      password: await hashPassword(password),
      createdAt: s.createdAt,
    });
  }

  const { id: _old, createdAt: _made, ...settings } = file.business;
  const items: Row[] = list('items');
  const sales: Row[] = list('sales');
  // A receipt link stays only if the original is gone.
  for (const s of sales) {
    if (s.shareToken && (await prisma.sale.findUnique({ where: { shareToken: s.shareToken }, select: { id: true } }))) s.shareToken = null;
  }

  try {
    await prisma.$transaction(
      async (tx) => {
        const add = async (model: any, data: Row[]) => {
          for (let i = 0; i < data.length; i += 500) await model.createMany({ data: data.slice(i, i + 500) });
        };
        await tx.business.update({ where: { id: businessId }, data: settings });
        await add(tx.branch, list('branches'));
        await add(tx.user, users);
        await add(tx.customerGroup, list('customerGroups'));
        await add(tx.customer, list('customers'));
        await add(tx.supplier, list('suppliers'));
        await add(tx.item, items.map((i) => ({ ...i, parentId: null })));
        for (const i of items.filter((i) => i.parentId)) await tx.item.update({ where: { id: i.id }, data: { parentId: i.parentId, updatedAt: i.updatedAt } });
        await add(tx.bundleComponent, list('bundleComponents'));
        await add(tx.itemUnit, list('itemUnits'));
        await add(tx.storageLocation, list('storageLocations'));
        await add(tx.inventory, list('inventory'));
        await add(tx.purchaseOrder, list('purchaseOrders'));
        await add(tx.purchaseOrderLine, children('purchaseOrders'));
        await add(tx.purchase, list('purchases'));
        await add(tx.purchaseItem, children('purchases'));
        await add(tx.supplierPayment, list('supplierPayments'));
        await add(tx.purchaseReturn, list('purchaseReturns'));
        await add(tx.order, list('orders'));
        await add(tx.orderItem, children('orders'));
        await add(tx.sale, sales);
        await add(tx.payment, children('sales'));
        await add(tx.saleReturn, list('returns'));
        await add(tx.returnLine, children('returns'));
        await add(tx.customerPayment, list('customerPayments'));
        await add(tx.shift, list('shifts').map((s: Row) => ({ ...s, openKey: s.closedAt ? null : s.userId })));
        await add(tx.cashMovement, children('shifts'));
        await add(tx.expense, list('expenses'));
        await add(tx.stockMovement, list('movements'));
        await add(tx.serialNumber, list('serialNumbers'));
        await add(tx.stockTransfer, list('transfers'));
        await add(tx.stockTransferLine, children('transfers'));
        await add(tx.specialOrder, list('specialOrders'));
        await add(tx.specialOrderLine, list('specialOrderLines'));
        await add(tx.specialOrderPayment, list('specialOrderPayments'));
        await add(tx.auditLog, list('audit'));
        await audit(tx, user, 'RESTORE', `Restored a backup made ${String(file.exportedAt).slice(0, 10)}`);
      },
      { timeout: 120000, maxWait: 10000 },
    );
  } catch (e) {
    if (e instanceof Prisma.PrismaClientKnownRequestError || e instanceof Prisma.PrismaClientValidationError) {
      console.error(e);
      throw new BadRequestException('The backup file is damaged or from a different version. Nothing was restored.');
    }
    throw e;
  }
  return { products: items.length, sales: sales.length, customers: file.customers.length, staff: passwords };
}
