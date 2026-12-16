import { openFile } from '../common/files';
import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, UnauthorizedException } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { Prisma } from '@prisma/client';
import { MailService } from '../mail/mail.service';
import { BusinessService } from '../business/business.service';
import { PrismaService } from '../prisma/prisma.service';
import { claimsFor } from '../license/license.service';
import { signLicense } from '../license/keys';
import { checkPassword, checkTotp, hashPassword } from './security';

export interface Admin {
  id: string;
  email: string;
  role: string;
  ip?: string;
}

const LOCK_AFTER = 5;
const LOCK_MINUTES = 15;
// Checked even when the email is unknown, so the time taken gives nothing away.
const DUMMY = hashPassword('not-a-real-password');

@Injectable()
export class AdminService {
  constructor(
    private prisma: PrismaService,
    private jwt: JwtService,
    private mail: MailService,
    private shops: BusinessService,
  ) {}

  async login(email: string, password: string, code: string, ip?: string) {
    const admin = await this.prisma.adminUser.findUnique({ where: { email: email.trim().toLowerCase() } });
    const passwordOk = checkPassword(password, admin?.passwordHash ?? DUMMY);
    if (!admin || !admin.isActive) throw new UnauthorizedException('Wrong email, password or code');
    if (admin.lockedUntil && admin.lockedUntil > new Date()) throw new ForbiddenException('Too many tries. Wait a few minutes.');
    // Password and code are both checked, whichever is wrong, so neither can be guessed alone.
    const codeOk = checkTotp(admin.mfaSecret, code);
    if (!passwordOk || !codeOk) {
      const failed = admin.failedLogins + 1;
      await this.prisma.adminUser.update({
        where: { id: admin.id },
        data: { failedLogins: failed, ...(failed >= LOCK_AFTER ? { lockedUntil: new Date(Date.now() + LOCK_MINUTES * 60000), failedLogins: 0 } : {}) },
      });
      await this.log({ id: admin.id, email: admin.email, role: admin.role, ip }, 'LOGIN_FAILED');
      if (failed >= LOCK_AFTER) await this.alert(admin, ip, 'ACCOUNT_LOCKED', `${LOCK_AFTER} wrong tries in a row. The account is locked for ${LOCK_MINUTES} minutes.`);
      throw new UnauthorizedException('Wrong email, password or code');
    }
    await this.prisma.adminUser.update({ where: { id: admin.id }, data: { failedLogins: 0, lockedUntil: null, lastLoginAt: new Date() } });
    // Unusual: this admin has signed in before, but never from this address.
    const before = await this.prisma.adminAudit.findFirst({ where: { adminId: admin.id, action: 'LOGIN' }, select: { id: true } });
    if (before && ip && !(await this.prisma.adminAudit.findFirst({ where: { adminId: admin.id, action: 'LOGIN', ip }, select: { id: true } }))) {
      await this.alert(admin, ip, 'UNUSUAL_LOGIN', 'A sign-in from an address this account has not used before.');
    }
    await this.log({ id: admin.id, email: admin.email, role: admin.role, ip }, 'LOGIN');
    const token = await this.jwt.signAsync({ sub: admin.id, role: admin.role, email: admin.email, aud: 'admin' });
    return { token, admin: { id: admin.id, email: admin.email, name: admin.name, role: admin.role } };
  }

  /** Writes the event to the audit trail and emails the account holder and every Super Admin. */
  private async alert(admin: { id: string; email: string; role: string }, ip: string | undefined, action: string, what: string) {
    await this.log({ id: admin.id, email: admin.email, role: admin.role, ip }, action, admin.email, what);
    const supers = await this.prisma.adminUser.findMany({ where: { role: 'SUPER_ADMIN', isActive: true }, select: { email: true } });
    const text = `${what}\n\nAccount: ${admin.email}\nAddress: ${ip ?? 'unknown'}\nTime: ${new Date().toISOString()}\n\nIf this was not expected, reset the account on the server: node scripts/admin.js reset-admin ${admin.email}`;
    // Not awaited: a slow mail server must not hold up the sign-in.
    for (const to of new Set([admin.email, ...supers.map((s) => s.email)])) void this.mail.send(to, `ShopPilot admin: ${action === 'ACCOUNT_LOCKED' ? 'account locked' : 'new sign-in location'}`, text);
  }

  /** Each request re-reads the admin, so disabling one takes effect at once. */
  async verify(token: string): Promise<Admin> {
    let payload: { sub: string; aud?: string };
    try {
      payload = await this.jwt.verifyAsync(token);
    } catch {
      throw new UnauthorizedException('Sign in again');
    }
    if (payload.aud !== 'admin') throw new UnauthorizedException('Sign in again');
    const admin = await this.prisma.adminUser.findUnique({ where: { id: payload.sub } });
    if (!admin?.isActive) throw new UnauthorizedException('Sign in again');
    return { id: admin.id, email: admin.email, role: admin.role };
  }

  log(admin: Admin, action: string, target?: string, detail?: string) {
    return this.prisma.adminAudit.create({ data: { adminId: admin.id, adminEmail: admin.email, action, target, detail, ip: admin.ip } });
  }

  async dashboard() {
    const [businesses, active, pending, submitted] = await Promise.all([
      this.prisma.business.count(),
      this.prisma.license.count({ where: { status: 'ACTIVE' } }),
      this.prisma.licenseOrder.count({ where: { status: 'PENDING_PAYMENT' } }),
      this.prisma.licenseOrder.count({ where: { status: 'PAYMENT_SUBMITTED' } }),
    ]);
    const recent = await this.prisma.license.findMany({ orderBy: { issuedAt: 'desc' }, take: 5, include: { business: { select: { name: true } }, plan: { select: { name: true } } } });
    return { businesses, activeLicenses: active, pendingPayments: pending, paymentsToCheck: submitted, recent: recent.map((l) => ({ business: l.business.name, plan: l.plan.name, issuedAt: l.issuedAt })) };
  }

  // ---- payments ----

  async payments(status?: string) {
    const rows = await this.prisma.paymentSubmission.findMany({
      where: status ? { status: status as 'SUBMITTED' } : {},
      orderBy: { createdAt: 'desc' },
      take: 200,
      include: { order: { include: { plan: true, business: { select: { id: true, name: true } } } } },
    });
    const refs = rows.map((r) => r.bankReference);
    const same = await this.prisma.paymentSubmission.groupBy({ by: ['bankReference'], where: { bankReference: { in: refs } }, _count: true });
    const counts = new Map(same.map((s) => [s.bankReference, s._count]));
    return rows.map((r) => ({
      id: r.id,
      status: r.status,
      createdAt: r.createdAt,
      transferDate: r.transferDate,
      amount: Number(r.amount),
      expectedAmount: Number(r.order.amount),
      currency: r.order.currency,
      bankReference: r.bankReference,
      duplicateReference: (counts.get(r.bankReference) ?? 0) > 1,
      hasReceipt: !!r.receiptBase64,
      reason: r.reason,
      orderReference: r.order.reference,
      plan: r.order.plan.name,
      business: r.order.business,
    }));
  }

  async receipt(id: string) {
    const row = await this.prisma.paymentSubmission.findUnique({ where: { id }, select: { receiptBase64: true } });
    if (!row?.receiptBase64) throw new NotFoundException('No slip was attached');
    return { data: await openFile('payment-slips', row.receiptBase64) };
  }

  /** Verified funds only: the admin has seen the credit in the bank. Safe to repeat. */
  async approve(admin: Admin, id: string) {
    const result = await this.decide(admin, id);
    if (!result.repeated) {
      const sub = await this.prisma.paymentSubmission.findUnique({ where: { id }, include: { order: { include: { plan: true, business: true } } } });
      if (sub) {
        await this.tell(
          sub.order.businessId,
          'Your ShopPilot licence is active',
          [
            `Thank you. We have received your payment and your ${sub.order.plan.name} licence for ${sub.order.business.name} is now active.`,
            '',
            'Payment receipt',
            `Order: ${sub.order.reference}`,
            `Plan: ${sub.order.plan.name}`,
            `Amount: ${sub.order.currency} ${Number(sub.amount).toFixed(2)}`,
            `Bank reference: ${sub.bankReference}`,
            `Transfer date: ${sub.transferDate.toISOString().slice(0, 10)}`,
            `Licence ID: ${result.licenseId}`,
            '',
            'Open ShopPilot and go to Settings, then Licence. The shop unlocks by itself when the app next connects. If it does not, use "Check again".',
          ].join('\n'),
        );
      }
    }
    return result;
  }

  /** Tells the shop's owner, if email is set up. Never stops the work it follows. */
  private async tell(businessId: string, subject: string, text: string) {
    try {
      const owners = await this.prisma.user.findMany({ where: { businessId, role: 'OWNER', isActive: true }, select: { email: true } });
      for (const o of owners) await this.mail.send(o.email, subject, text);
    } catch {
      // the app shows the new state anyway
    }
  }

  private async decide(admin: Admin, id: string) {
    return this.prisma.$transaction(async (tx) => {
      const sub = await tx.paymentSubmission.findUnique({ where: { id }, include: { order: true } });
      if (!sub) throw new NotFoundException('Payment not found');
      await tx.$queryRaw`SELECT id FROM "LicenseOrder" WHERE id = ${sub.orderId} FOR UPDATE`;
      const order = await tx.licenseOrder.findUniqueOrThrow({ where: { id: sub.orderId } });
      const existing = await tx.license.findUnique({ where: { orderId: order.id } });
      if (order.status === 'VERIFIED' && existing) return { licenseId: existing.id, repeated: true };
      if (sub.status !== 'SUBMITTED' || order.status !== 'PAYMENT_SUBMITTED') throw new BadRequestException('This payment is not waiting to be checked');
      if (Number(sub.amount).toFixed(2) !== Number(order.amount).toFixed(2)) {
        throw new BadRequestException(`The amount (${Number(sub.amount).toFixed(2)}) is not the price (${Number(order.amount).toFixed(2)}). Reject it, or ask the customer to pay the difference.`);
      }
      const clash = await tx.paymentSubmission.findFirst({ where: { bankReference: sub.bankReference, status: 'APPROVED', id: { not: sub.id } } });
      if (clash) throw new ConflictException('That bank reference was already used for another approved payment.');
      if (await tx.license.findUnique({ where: { businessId: order.businessId } })) throw new ConflictException('This business already has a licence');

      const license = await tx.license.create({ data: { businessId: order.businessId, planId: order.planId, orderId: order.id } });
      await tx.paymentSubmission.update({ where: { id }, data: { status: 'APPROVED', reviewedBy: admin.email, reviewedAt: new Date() } });
      await tx.licenseOrder.update({ where: { id: order.id }, data: { status: 'VERIFIED' } });
      await tx.licenseEvent.create({ data: { licenseId: license.id, type: 'ISSUED', actor: admin.email } });
      await tx.adminAudit.create({ data: { adminId: admin.id, adminEmail: admin.email, action: 'PAYMENT_APPROVED', target: order.reference, ip: admin.ip } });
      return { licenseId: license.id, repeated: false };
    });
  }

  async reject(admin: Admin, id: string, reason: string) {
    const result = await this.refuse(admin, id, reason);
    const sub = await this.prisma.paymentSubmission.findUnique({ where: { id }, include: { order: true } });
    if (sub) {
      await this.tell(
        sub.order.businessId,
        'We could not accept your ShopPilot payment',
        [`We checked your transfer for order ${sub.order.reference} and could not accept it.`, '', `Reason: ${reason}`, '', 'Open ShopPilot, go to Settings, then Licence, and send the payment details again. If you think this is a mistake, reply to this email.'].join('\n'),
      );
    }
    return result;
  }

  private async refuse(admin: Admin, id: string, reason: string) {
    return this.prisma.$transaction(async (tx) => {
      const sub = await tx.paymentSubmission.findUnique({ where: { id } });
      if (!sub) throw new NotFoundException('Payment not found');
      if (sub.status !== 'SUBMITTED') throw new BadRequestException('This payment was already decided');
      await tx.paymentSubmission.update({ where: { id }, data: { status: 'REJECTED', reason, reviewedBy: admin.email, reviewedAt: new Date() } });
      const order = await tx.licenseOrder.update({ where: { id: sub.orderId }, data: { status: 'REJECTED' } });
      await tx.adminAudit.create({ data: { adminId: admin.id, adminEmail: admin.email, action: 'PAYMENT_REJECTED', target: order.reference, detail: reason, ip: admin.ip } });
      return { ok: true };
    });
  }

  // ---- businesses, licences, devices ----

  async businesses(q?: string) {
    const rows = await this.prisma.business.findMany({
      where: q ? { OR: [{ name: { contains: q, mode: 'insensitive' } }, { users: { some: { email: { contains: q, mode: 'insensitive' } } } }] } : {},
      orderBy: { createdAt: 'desc' },
      take: 100,
      include: { license: { include: { plan: true } }, users: { where: { role: 'OWNER' }, select: { name: true, email: true } }, _count: { select: { devices: true } } },
    });
    return rows.map((b) => ({ id: b.id, name: b.name, createdAt: b.createdAt, owner: b.users[0] ?? null, licenseStatus: b.license?.status ?? 'NONE', plan: b.license?.plan.name ?? null, licenseId: b.license?.id ?? null, devices: b._count.devices }));
  }

  async licenses() {
    const rows = await this.prisma.license.findMany({ orderBy: { issuedAt: 'desc' }, take: 200, include: { plan: true, business: { select: { id: true, name: true } } } });
    return rows.map((l) => ({ id: l.id, status: l.status, reason: l.reason, issuedAt: l.issuedAt, plan: l.plan.name, business: l.business }));
  }

  // ---- refunds: the record, not the money ----

  async recordRefund(admin: Admin, orderId: string, amount: number, reason: string, reference?: string) {
    return this.prisma.$transaction(async (tx) => {
      const order = await tx.licenseOrder.findUnique({ where: { id: orderId } });
      if (!order) throw new NotFoundException('Order not found');
      if (order.status !== 'VERIFIED') throw new BadRequestException('Only a paid order can be refunded');
      const done = await tx.licenseRefund.aggregate({ _sum: { amount: true }, where: { orderId } });
      const left = Number(order.amount) - Number(done._sum.amount ?? 0);
      if (amount > left + 0.001) throw new BadRequestException(`Only ${left.toFixed(2)} of this payment is left to refund`);
      const row = await tx.licenseRefund.create({ data: { orderId, businessId: order.businessId, amount, currency: order.currency, reason, reference, adminEmail: admin.email } });
      await tx.adminAudit.create({ data: { adminId: admin.id, adminEmail: admin.email, action: 'REFUND_RECORDED', target: order.reference, detail: `${order.currency} ${amount.toFixed(2)}: ${reason}`, ip: admin.ip } });
      return { id: row.id, left: Math.round((left - amount) * 100) / 100 };
    });
  }

  async refunds(licenseId: string) {
    const license = await this.prisma.license.findUnique({ where: { id: licenseId }, select: { orderId: true } });
    if (!license) throw new NotFoundException('Licence not found');
    const rows = await this.prisma.licenseRefund.findMany({ where: { orderId: license.orderId }, orderBy: { createdAt: 'desc' } });
    return rows.map((r) => ({ id: r.id, amount: Number(r.amount), currency: r.currency, reason: r.reason, reference: r.reference, adminEmail: r.adminEmail, createdAt: r.createdAt }));
  }

  // ---- support requests ----

  async supportList(status?: string) {
    const rows = await this.prisma.supportRequest.findMany({ where: status ? { status } : {}, orderBy: { createdAt: 'desc' }, take: 200 });
    const businesses = await this.prisma.business.findMany({ where: { id: { in: rows.map((r) => r.businessId).filter((x): x is string => !!x) } }, select: { id: true, name: true } });
    const names = new Map(businesses.map((b) => [b.id, b.name]));
    return rows.map((r) => ({ ...r, business: r.businessId ? (names.get(r.businessId) ?? null) : null }));
  }

  async supportUpdate(admin: Admin, id: string, status: string, note?: string) {
    const row = await this.prisma.supportRequest.findUnique({ where: { id } });
    if (!row) throw new NotFoundException('Request not found');
    await this.prisma.supportRequest.update({ where: { id }, data: { status, note: note ?? row.note, handledBy: admin.email } });
    await this.log(admin, 'SUPPORT_' + status, id, note);
    return { ok: true };
  }

  /** Business and owner details as a table, for the operator's own records. Every export is logged. */
  async exportBusinesses(admin: Admin) {
    const rows = await this.prisma.business.findMany({ orderBy: { createdAt: 'asc' }, include: { license: { include: { plan: true } }, users: { where: { role: 'OWNER' }, select: { name: true, email: true } } } });
    await this.log(admin, 'CUSTOMER_DATA_EXPORT', undefined, `${rows.length} businesses`);
    return rows.map((b) => ({ business: b.name, owner: b.users[0]?.name ?? '', email: b.users[0]?.email ?? '', registered: b.createdAt.toISOString().slice(0, 10), licence: b.license?.status ?? 'NONE', plan: b.license?.plan.name ?? '' }));
  }

  /** Everything one shop has stored, in the same shape as the owner's own backup: no passwords, sessions or keys. */
  async exportBusiness(admin: Admin, id: string, reason: string) {
    if (!(await this.prisma.business.findUnique({ where: { id }, select: { id: true } }))) throw new NotFoundException('Business not found');
    const data = await this.shops.exportData(id);
    // Logged before anything is handed over: if it can't be recorded, it doesn't leave.
    await this.log(admin, 'BUSINESS_DATA_EXPORT', id, reason);
    return data;
  }

  async licenseDetail(id: string) {
    const license = await this.prisma.license.findUnique({ where: { id }, include: { plan: true, business: { select: { id: true, name: true } }, events: { orderBy: { createdAt: 'desc' } } } });
    if (!license) throw new NotFoundException('Licence not found');
    const devices = await this.prisma.device.findMany({ where: { businessId: license.businessId }, orderBy: { createdAt: 'asc' } });
    return { id: license.id, orderId: license.orderId, status: license.status, reason: license.reason, plan: license.plan, business: license.business, events: license.events, devices };
  }

  /** The key again, for resending to the owner. Revoked and suspended licences have none. */
  async resend(admin: Admin, id: string) {
    const license = await this.prisma.license.findUnique({ where: { id }, include: { plan: true } });
    if (!license) throw new NotFoundException('Licence not found');
    if (license.status !== 'ACTIVE') throw new BadRequestException('Only an active licence has a key to send');
    await this.prisma.licenseEvent.create({ data: { licenseId: id, type: 'KEY_SHOWN', actor: admin.email } });
    await this.log(admin, 'LICENSE_KEY_SHOWN', id);
    return { key: signLicense(claimsFor(license)) };
  }

  async setStatus(admin: Admin, id: string, to: 'ACTIVE' | 'SUSPENDED' | 'REVOKED', reason: string) {
    return this.prisma.$transaction(async (tx) => {
      const license = await tx.license.findUnique({ where: { id } });
      if (!license) throw new NotFoundException('Licence not found');
      if (license.status === 'REVOKED') throw new BadRequestException('A revoked licence cannot be changed');
      if (license.status === to) return { status: to };
      await tx.license.update({ where: { id }, data: { status: to, reason: to === 'ACTIVE' ? null : reason } });
      await tx.licenseEvent.create({ data: { licenseId: id, type: to === 'ACTIVE' ? 'REACTIVATED' : to, actor: admin.email, reason } });
      await tx.adminAudit.create({ data: { adminId: admin.id, adminEmail: admin.email, action: `LICENSE_${to}`, target: id, detail: reason, ip: admin.ip } });
      return { status: to };
    });
  }

  async deactivateDevice(admin: Admin, businessId: string, deviceId: string, reason: string) {
    const where = { businessId_id: { businessId, id: deviceId } };
    const device = await this.prisma.device.findUnique({ where });
    if (!device) throw new NotFoundException('Device not found');
    await this.prisma.device.update({ where, data: { revokedAt: new Date() } });
    await this.prisma.session.updateMany({ where: { businessId, deviceId, revokedAt: null }, data: { revokedAt: new Date() } });
    await this.log(admin, 'DEVICE_DEACTIVATED', `${businessId}/${deviceId}`, reason);
    return { ok: true };
  }

  async audit(q?: string) {
    return this.prisma.adminAudit.findMany({ where: q ? { OR: [{ action: { contains: q, mode: 'insensitive' } }, { adminEmail: { contains: q, mode: 'insensitive' } }] } : {}, orderBy: { createdAt: 'desc' }, take: 200 });
  }

  // ---- plans ----

  plans() {
    return this.prisma.licensePlan.findMany({ orderBy: { amount: 'asc' } });
  }

  async savePlan(admin: Admin, data: { code: string; name: string; amount: number; currency?: string; maxDevices: number; maxUsers: number; maxBranches: number; active?: boolean }) {
    try {
      const plan = await this.prisma.licensePlan.upsert({ where: { code: data.code }, create: data, update: data });
      await this.log(admin, 'PLAN_SAVED', data.code, `${data.amount} ${data.currency ?? 'LKR'}`);
      return plan;
    } catch (e) {
      if (e instanceof Prisma.PrismaClientKnownRequestError) throw new BadRequestException('Could not save the plan');
      throw e;
    }
  }
}

export { hashPassword };
