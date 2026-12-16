import { keepFile } from '../common/files';
import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { randomBytes } from 'crypto';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { audit } from '../common/audit';
import { requireVerified } from '../auth/verified';
import { PrismaService } from '../prisma/prisma.service';
import { licenseRequired } from './gate';
import { LicenseClaims, publicKeyRaw, readLicense, signLicense } from './keys';
import { ActivateDto, SubmitPaymentDto } from './license.dto';

const JPEG = [0xff, 0xd8, 0xff];
const PNG = [0x89, 0x50, 0x4e, 0x47];

/** The bank account customers pay into, from the server's settings. */
export function bankDetails() {
  return {
    bankName: process.env.BANK_NAME ?? '',
    accountName: process.env.BANK_ACCOUNT_NAME ?? '',
    accountNumber: process.env.BANK_ACCOUNT_NUMBER ?? '',
    branch: process.env.BANK_BRANCH ?? '',
  };
}

export function claimsFor(license: { id: string; businessId: string; plan: { code: string; maxDevices: number; maxUsers: number; maxBranches: number } }): LicenseClaims {
  return { v: 1, id: license.id, biz: license.businessId, plan: license.plan.code, dev: license.plan.maxDevices, usr: license.plan.maxUsers, brn: license.plan.maxBranches, iat: Math.floor(Date.now() / 1000) };
}

@Injectable()
export class LicenseService {
  constructor(private prisma: PrismaService) {}

  plans() {
    return this.prisma.licensePlan.findMany({ where: { active: true }, orderBy: { amount: 'asc' } });
  }

  /** Where the business stands, and the signed key once it has one. */
  async status(businessId: string) {
    const [license, order] = await Promise.all([
      this.prisma.license.findUnique({ where: { businessId }, include: { plan: true } }),
      this.prisma.licenseOrder.findFirst({
        where: { businessId, status: { in: ['PENDING_PAYMENT', 'PAYMENT_SUBMITTED', 'REJECTED'] } },
        include: { plan: true, submissions: { orderBy: { createdAt: 'desc' }, take: 1 } },
        orderBy: { createdAt: 'desc' },
      }),
    ]);
    const devices = await this.prisma.device.findMany({ where: { businessId, revokedAt: null }, orderBy: { createdAt: 'asc' }, select: { id: true, name: true, lastSeenAt: true, lastUser: true } });
    const state = license ? license.status : (order?.status ?? 'NONE');
    return {
      required: licenseRequired(),
      state,
      publicKey: publicKeyRaw(),
      bank: bankDetails(),
      license: license
        ? {
            id: license.id,
            status: license.status,
            reason: license.reason,
            plan: { code: license.plan.code, name: license.plan.name, maxDevices: license.plan.maxDevices, maxUsers: license.plan.maxUsers, maxBranches: license.plan.maxBranches },
            // Suspended or revoked licences carry no key: the app must not keep running on it.
            key: license.status === 'ACTIVE' ? signLicense(claimsFor(license)) : null,
          }
        : null,
      order: order
        ? {
            id: order.id,
            reference: order.reference,
            status: order.status,
            amount: Number(order.amount),
            currency: order.currency,
            plan: { code: order.plan.code, name: order.plan.name },
            lastSubmission: order.submissions[0]
              ? { status: order.submissions[0].status, reason: order.submissions[0].reason, bankReference: order.submissions[0].bankReference }
              : null,
          }
        : null,
      devices,
    };
  }

  async createOrder(user: AuthUser, planCode: string) {
    const { businessId } = user;
    await requireVerified(this.prisma, user.userId);
    if (await this.prisma.license.findUnique({ where: { businessId } })) throw new ConflictException('This business already has a licence');
    const plan = await this.prisma.licensePlan.findFirst({ where: { code: planCode, active: true } });
    if (!plan) throw new NotFoundException('That plan is not available');
    // One open order at a time; picking another plan changes it while nothing was paid.
    const open = await this.prisma.licenseOrder.findFirst({ where: { businessId, status: { in: ['PENDING_PAYMENT', 'REJECTED'] } } });
    if (open) {
      await this.prisma.licenseOrder.update({ where: { id: open.id }, data: { planId: plan.id, amount: plan.amount, currency: plan.currency, status: 'PENDING_PAYMENT' } });
    } else if (await this.prisma.licenseOrder.findFirst({ where: { businessId, status: 'PAYMENT_SUBMITTED' } })) {
      throw new ConflictException('A payment is already waiting to be checked');
    } else {
      await this.prisma.licenseOrder.create({
        data: { businessId, planId: plan.id, amount: plan.amount, currency: plan.currency, userId: user.userId, reference: await this.newReference() },
      });
    }
    await audit(this.prisma, user, 'LICENSE_ORDER', `Ordered the ${plan.name} licence`);
    return this.status(businessId);
  }

  async submitPayment(user: AuthUser, orderId: string, dto: SubmitPaymentDto) {
    const { businessId } = user;
    const order = await this.prisma.licenseOrder.findFirst({ where: { id: orderId, businessId } });
    if (!order) throw new NotFoundException('Order not found');
    if (order.status !== 'PENDING_PAYMENT' && order.status !== 'REJECTED') throw new BadRequestException('This order is not waiting for a payment');
    const when = new Date(dto.transferDate);
    if (when.getTime() > Date.now() + 86400000) throw new BadRequestException('The transfer date is in the future');
    if (dto.receiptBase64) this.checkReceipt(dto.receiptBase64);
    await this.prisma.$transaction(async (tx) => {
      await tx.paymentSubmission.create({
        data: { orderId, transferDate: when, amount: dto.amount, bankReference: dto.bankReference.trim(), receiptBase64: await keepFile('payment-slips', dto.receiptBase64) },
      });
      await tx.licenseOrder.update({ where: { id: orderId }, data: { status: 'PAYMENT_SUBMITTED' } });
      await audit(tx, user, 'LICENSE_PAYMENT', `Submitted a transfer for order ${order.reference}`);
    });
    return this.status(businessId);
  }

  /** Manual entry of a key: it must be ours, for this business, and still live. */
  async activate(user: AuthUser, dto: ActivateDto) {
    const claims = readLicense(dto.key);
    if (!claims) throw new BadRequestException('That key is not valid. Check it and try again.');
    if (claims.biz !== user.businessId) throw new BadRequestException('That key belongs to a different business.');
    const license = await this.prisma.license.findUnique({ where: { businessId: user.businessId } });
    if (!license || license.id !== claims.id) throw new BadRequestException('That key is not valid. Check it and try again.');
    if (license.status !== 'ACTIVE') throw new ForbiddenException(`This licence is ${license.status.toLowerCase()}. Contact ShopPilot support.`);
    return this.status(user.businessId);
  }

  /** The owner frees a device so another can take its place. */
  async releaseDevice(user: AuthUser, deviceId: string) {
    const device = await this.prisma.device.findUnique({ where: { businessId_id: { businessId: user.businessId, id: deviceId } } });
    if (!device) throw new NotFoundException('Device not found');
    await this.prisma.device.update({ where: { businessId_id: { businessId: user.businessId, id: deviceId } }, data: { revokedAt: new Date() } });
    await this.prisma.session.updateMany({ where: { businessId: user.businessId, deviceId, revokedAt: null }, data: { revokedAt: new Date() } });
    await audit(this.prisma, user, 'DEVICE_RELEASED', `Released ${device.name}`);
    return this.status(user.businessId);
  }

  private checkReceipt(data: string) {
    const bytes = Buffer.from(data, 'base64');
    const ok = JPEG.every((b, i) => bytes[i] === b) || PNG.every((b, i) => bytes[i] === b);
    if (!ok) throw new BadRequestException('The slip must be a JPEG or PNG picture');
  }

  private async newReference() {
    for (let i = 0; i < 5; i++) {
      // No 0, O, 1 or I: easy to copy onto a bank form.
      const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      const bytes = randomBytes(8);
      const ref = 'SP-' + [...bytes].map((b) => alphabet[b % alphabet.length]).join('');
      if (!(await this.prisma.licenseOrder.findUnique({ where: { reference: ref } }))) return ref;
    }
    throw new ConflictException('Could not make an order reference. Try again.');
  }
}
