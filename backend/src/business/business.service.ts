import { openFile } from '../common/files';
import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { UpdateBusinessDto } from './dto';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { requireVerified } from '../auth/verified';
import { addSamples, removeSamples } from './sample-data';
import { decryptBackup, encryptBackup, isEncryptedBackup } from '../common/backup-crypto';
import { restore } from './restore';
import { assertValidImageBase64 } from '../common/image-validation';

const BUSINESS_SELECT = { publicReceipts: true, receiptHeader: true, receiptShowLogo: true, receiptShowCashier: true,
  id: true,
  name: true,
  logoBase64: true,
  address: true,
  phone: true,
  receiptFooter: true,
  cashierMaxDiscountPercent: true,
  cashierCanAddCustomItem: true,
  cashierCanRefund: true,
  cashierCanSellOnCredit: true,
  cashierCanOverridePrice: true,
  loyaltyEnabled: true,
  advancedMode: true,
  shopCategory: true,
  timezone: true,
  locale: true,
  allowNegativeStock: true,
  oversellPolicy: true,
  aiFeatures: true,
  pointsPerAmount: true,
  pointValue: true,
  currencySymbol: true,
  taxName: true,
  taxRate: true,
  taxInclusive: true,
  cashRounding: true,
  invoicePrefix: true,
  invoiceDigits: true,
  nextInvoiceNumber: true,
  paymentTypes: true,
  features: true,
  nextTaxRate: true,
  nextTaxFrom: true,
  dateFormat: true,
  numberFormat: true,
};

@Injectable()
export class BusinessService {
  constructor(private prisma: PrismaService) {}

  async me(businessId: string) {
    const business = await this.prisma.business.findUnique({
      where: { id: businessId },
      select: { ...BUSINESS_SELECT, createdAt: true },
    });
    if (!business) throw new NotFoundException('Business not found');
    // How many tills share the stock: each may sell its share while offline under "reserve per device".
    const devices = await this.prisma.device.count({ where: { businessId, revokedAt: null, lastSeenAt: { gte: new Date(Date.now() - 30 * 86400000) } } });
    return { ...business, activeDevices: Math.max(1, devices) };
  }

  /** Everything the shop has recorded, for safe keeping or moving elsewhere. No passwords. */
  async restore(user: AuthUser, file: Record<string, unknown>) {
    await requireVerified(this.prisma, user.userId);
    if (isEncryptedBackup(file)) {
      const passphrase = String((file as unknown as { passphrase?: string }).passphrase ?? '');
      return restore(this.prisma, user, decryptBackup(file, passphrase));
    }
    return restore(this.prisma, user, file);
  }

  addSamples(user: AuthUser) {
    return addSamples(this.prisma, user);
  }

  removeSamples(user: AuthUser) {
    return removeSamples(this.prisma, user);
  }

  /** The same backup, locked with a passphrase the owner chooses. */
  async exportEncrypted(user: AuthUser, passphrase: string) {
    const backup = await this.exportData(user.businessId, user.userId);
    await audit(this.prisma, user, 'BACKUP', 'Downloaded an encrypted backup');
    return encryptBackup(backup, passphrase);
  }

  async exportData(businessId: string, userId?: string) {
    if (userId) await requireVerified(this.prisma, userId);
    const where = { businessId };
    const db = this.prisma;
    const [business, staff, items, inventory, suppliers, purchases, supplierPayments, purchaseOrders, customers, customerGroups, customerPayments, orders, sales, returns, expenses, shifts, movements, branches, transfers, serialNumbers, audit, purchaseReturns, specialOrders, specialOrderLines, specialOrderPayments, bundleComponents, itemUnits, storageLocations] = await Promise.all([
      db.business.findUniqueOrThrow({ where: { id: businessId } }),
      db.user.findMany({ where, select: { id: true, name: true, email: true, role: true, isActive: true, createdAt: true } }),
      db.item.findMany({ where }),
      db.inventory.findMany({ where }),
      db.supplier.findMany({ where }),
      db.purchase.findMany({ where, include: { items: true } }),
      db.supplierPayment.findMany({ where }),
      db.purchaseOrder.findMany({ where, include: { lines: true } }),
      db.customer.findMany({ where }),
      db.customerGroup.findMany({ where }),
      db.customerPayment.findMany({ where }),
      db.order.findMany({ where, include: { items: true } }),
      db.sale.findMany({ where, include: { payments: true } }),
      db.saleReturn.findMany({ where, include: { lines: true } }),
      db.expense.findMany({ where }),
      db.shift.findMany({ where, include: { movements: true } }),
      db.stockMovement.findMany({ where }),
      db.branch.findMany({ where }),
      db.stockTransfer.findMany({ where, include: { lines: true } }),
      db.serialNumber.findMany({ where }),
      db.auditLog.findMany({ where }),
      db.purchaseReturn.findMany({ where }),
      db.specialOrder.findMany({ where }),
      db.specialOrderLine.findMany({ where: { specialOrder: { businessId } } }),
      db.specialOrderPayment.findMany({ where }),
      db.bundleComponent.findMany({ where: { bundle: { businessId } } }),
      db.itemUnit.findMany({ where: { item: { businessId } } }),
      db.storageLocation.findMany({ where }),
    ]);
    // A backup carries the pictures themselves, so it still opens on another server.
    for (const e of expenses) {
      if (e.attachmentBase64) e.attachmentBase64 = await openFile(businessId, e.attachmentBase64).catch(() => null);
    }
    return { exportedAt: new Date(), business, staff, items, inventory, suppliers, purchases, supplierPayments, purchaseOrders, customers, customerGroups, customerPayments, orders, sales, returns, expenses, shifts, movements, branches, transfers, serialNumbers, audit, purchaseReturns, specialOrders, specialOrderLines, specialOrderPayments, bundleComponents, itemUnits, storageLocations };
  }

  async update(user: AuthUser, dto: UpdateBusinessDto) {
    const { businessId } = user;
    if (dto.logoBase64) {
      assertValidImageBase64(dto.logoBase64, 'Business logo');
    }
    if (dto.nextInvoiceNumber !== undefined) {
      // Numbers only go up, so a receipt number is never used twice.
      const current = await this.prisma.business.findUnique({ where: { id: businessId }, select: { nextInvoiceNumber: true } });
      if (current && dto.nextInvoiceNumber < current.nextInvoiceNumber) {
        throw new BadRequestException(`The next receipt number cannot go back below ${current.nextInvoiceNumber}`);
      }
    }
    const changed = Object.keys(dto).filter((k) => dto[k as keyof UpdateBusinessDto] !== undefined);
    await audit(this.prisma, user, 'SETTINGS', `Changed ${changed.join(', ')}`);
    return this.prisma.business.update({
      where: { id: businessId },
      data: {
        // The DTO only admits these fields, and Prisma skips undefined ones.
        name: dto.name,
        logoBase64: dto.logoBase64,
        address: dto.address,
        phone: dto.phone,
        receiptFooter: dto.receiptFooter,
        cashierMaxDiscountPercent: dto.cashierMaxDiscountPercent,
        cashierCanAddCustomItem: dto.cashierCanAddCustomItem,
        cashierCanRefund: dto.cashierCanRefund,
        cashierCanSellOnCredit: dto.cashierCanSellOnCredit,
        cashierCanOverridePrice: dto.cashierCanOverridePrice,
        loyaltyEnabled: dto.loyaltyEnabled,
        advancedMode: dto.advancedMode,
        shopCategory: dto.shopCategory,
        timezone: dto.timezone,
        locale: dto.locale,
        allowNegativeStock: dto.allowNegativeStock,
        oversellPolicy: dto.oversellPolicy,
        aiFeatures: dto.aiFeatures,
        pointsPerAmount: dto.pointsPerAmount,
        pointValue: dto.pointValue,
        currencySymbol: dto.currencySymbol,
        taxName: dto.taxName,
        taxRate: dto.taxRate,
        taxInclusive: dto.taxInclusive,
        cashRounding: dto.cashRounding,
        invoicePrefix: dto.invoicePrefix,
        invoiceDigits: dto.invoiceDigits,
        nextInvoiceNumber: dto.nextInvoiceNumber,
        paymentTypes: dto.paymentTypes,
        features: dto.features,
        nextTaxRate: dto.nextTaxRate,
        nextTaxFrom: dto.nextTaxFrom,
        dateFormat: dto.dateFormat,
        numberFormat: dto.numberFormat,
        publicReceipts: dto.publicReceipts,
        receiptHeader: dto.receiptHeader,
        receiptShowLogo: dto.receiptShowLogo,
        receiptShowCashier: dto.receiptShowCashier,
      },
      select: BUSINESS_SELECT,
    });
  }
}
