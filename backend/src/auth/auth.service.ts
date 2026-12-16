import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, UnauthorizedException } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { createHash, randomBytes, randomInt, timingSafeEqual } from 'crypto';
import { PrismaService } from '../prisma/prisma.service';
import { MailService } from '../mail/mail.service';
import { RegisterDto } from './dto/register.dto';
import { LoginDto } from './dto/login.dto';
import { UpdateProfileDto, ChangePasswordDto, DeleteAccountDto } from './dto/profile.dto';
import { assertValidImageBase64 } from '../common/image-validation';
import { checkPassword, hashPassword, needsRehash } from '../common/passwords';
import { checkTotp, newTotpSecret } from '../admin/security';

const SAFE_USER_SELECT = { id: true, email: true, name: true, avatarBase64: true, role: true, businessId: true, createdAt: true, emailVerifiedAt: true, mfaEnabledAt: true };

const REFRESH_DAYS = 30;
const LOCK_AFTER = 5;
const LOCK_MINUTES = 5;
const CODE_MINUTES = 15;
const CODE_TRIES = 5;

const sha = (text: string) => createHash('sha256').update(text).digest('hex');
const same = (a: string, b: string) => a.length === b.length && timingSafeEqual(Buffer.from(a), Buffer.from(b));

// A password is checked against something even for an unknown email, so the time taken gives nothing away.
let dummy: Promise<string> | null = null;

// Emails are matched case-insensitively at the application layer - "the
// column is case-sensitive by default" is a classic source of "my
// password isn't working" reports when someone's keyboard
// auto-capitalized the first letter, or they registered as
// Name@Example.com and later typed name@example.com.
function normalizeEmail(email: string): string {
  return email.trim().toLowerCase();
}

export interface Client {
  ip?: string;
  deviceId?: string;
  deviceName?: string;
}

@Injectable()
export class AuthService {
  constructor(
    private prisma: PrismaService,
    private jwt: JwtService,
    private mail: MailService,
  ) {}

  async register(dto: RegisterDto, client: Client = {}) {
    const email = normalizeEmail(dto.email);
    const existing = await this.prisma.user.findUnique({ where: { email } });
    if (existing) {
      throw new ConflictException('An account with this email already exists');
    }

    if (dto.logoBase64) {
      assertValidImageBase64(dto.logoBase64, 'Business logo');
    }

    const hashed = await hashPassword(dto.password);

    // Business + first User (OWNER) are created together in one transaction
    // so you never end up with a business that has no owner, or vice versa.
    const business = await this.prisma.business.create({
      data: {
        name: dto.businessName,
        logoBase64: dto.logoBase64,
        users: {
          create: { name: dto.name, email, password: hashed, role: 'OWNER' },
        },
      },
      include: { users: true },
    });

    const owner = business.users[0];
    await this.sendCode(owner.id, owner.email, 'VERIFY_EMAIL').catch(() => undefined);
    return this.buildAuthResponse(owner, business.id, business.name, business.logoBase64, client);
  }

  async login(dto: LoginDto, client: Client = {}) {
    const email = normalizeEmail(dto.email);
    const user = await this.prisma.user.findUnique({ where: { email }, include: { business: true } });
    dummy ??= hashPassword('not-a-real-password');
    const matches = await checkPassword(dto.password, user?.password ?? (await dummy));
    if (!user || !user.isActive) {
      throw new UnauthorizedException(user ? 'This account has been deactivated' : 'Invalid email or password');
    }
    if (user.lockedUntil && user.lockedUntil > new Date()) {
      throw new ForbiddenException('Too many tries. Wait a few minutes and try again.');
    }
    if (!matches) {
      const failed = user.failedLogins + 1;
      await this.prisma.user.update({
        where: { id: user.id },
        data: failed >= LOCK_AFTER ? { failedLogins: 0, lockedUntil: new Date(Date.now() + LOCK_MINUTES * 60000) } : { failedLogins: failed },
      });
      throw new UnauthorizedException('Invalid email or password');
    }
    // Two-step sign-in, when the person turned it on. A wrong code counts like a wrong password.
    if (user.mfaEnabledAt && user.mfaSecret) {
      if (!dto.code) throw new UnauthorizedException({ statusCode: 401, code: 'MFA_REQUIRED', message: 'Enter the six-digit code from your authenticator app' });
      if (!checkTotp(user.mfaSecret, dto.code)) {
        const failed = user.failedLogins + 1;
        await this.prisma.user.update({ where: { id: user.id }, data: failed >= LOCK_AFTER ? { failedLogins: 0, lockedUntil: new Date(Date.now() + LOCK_MINUTES * 60000) } : { failedLogins: failed } });
        throw new UnauthorizedException({ statusCode: 401, code: 'MFA_REQUIRED', message: 'That code is not right' });
      }
    }
    await this.prisma.user.update({
      where: { id: user.id },
      data: { failedLogins: 0, lockedUntil: null, ...(needsRehash(user.password) ? { password: await hashPassword(dto.password) } : {}) },
    });

    if (dto.deviceId) {
      const where = { businessId_id: { businessId: user.businessId, id: dto.deviceId } };
      const device = await this.prisma.device.upsert({
        where,
        update: { lastSeenAt: new Date(), lastUser: user.name },
        create: { businessId: user.businessId, id: dto.deviceId, name: dto.deviceName ?? 'Device', lastUser: user.name },
      });
      if (device.revokedAt) throw new UnauthorizedException('This device has been blocked');
    }
    return this.buildAuthResponse(user, user.businessId, user.business.name, user.business.logoBase64, { ...client, deviceId: dto.deviceId, deviceName: dto.deviceName });
  }

  // ---- two-step sign-in ----

  /** Starts set-up: a secret for the authenticator app. Nothing is switched on until a code from it is checked. */
  async mfaSetup(userId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    if (user.mfaEnabledAt) throw new BadRequestException('Two-step sign-in is already on');
    const secret = newTotpSecret();
    await this.prisma.user.update({ where: { id: userId }, data: { mfaSecret: secret } });
    return { secret, url: `otpauth://totp/ShopPilot:${encodeURIComponent(user.email)}?secret=${secret}&issuer=ShopPilot` };
  }

  async mfaEnable(userId: string, code: string) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    if (!user.mfaSecret) throw new BadRequestException('Start set-up first');
    if (!checkTotp(user.mfaSecret, code)) throw new BadRequestException('That code is not right');
    await this.prisma.user.update({ where: { id: userId }, data: { mfaEnabledAt: new Date() } });
    return { enabled: true };
  }

  async mfaDisable(userId: string, password: string, code: string) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    if (!(await checkPassword(password, user.password))) throw new UnauthorizedException('Password is incorrect');
    if (user.mfaEnabledAt && !(user.mfaSecret && checkTotp(user.mfaSecret, code))) throw new BadRequestException('That code is not right');
    await this.prisma.user.update({ where: { id: userId }, data: { mfaSecret: null, mfaEnabledAt: null } });
    return { enabled: false };
  }

  // ---- sessions ----

  /** Trades a refresh token for a new pair. A token used twice means it was copied: the session is ended. */
  async refresh(refreshToken: string) {
    const [id, secret] = refreshToken.split('.');
    const session = id && secret ? await this.prisma.session.findUnique({ where: { id } }) : null;
    if (!session || session.revokedAt || session.expiresAt < new Date()) throw new UnauthorizedException('Sign in again');
    const hash = sha(secret);
    if (!same(hash, session.refreshHash)) {
      if (session.previousHash && same(hash, session.previousHash)) {
        await this.prisma.session.update({ where: { id }, data: { revokedAt: new Date() } });
      }
      throw new UnauthorizedException('Sign in again');
    }
    const user = await this.prisma.user.findUnique({ where: { id: session.userId }, include: { business: true } });
    if (!user?.isActive) throw new UnauthorizedException('This account has been deactivated');
    if (session.deviceId) {
      const device = await this.prisma.device.findUnique({ where: { businessId_id: { businessId: session.businessId, id: session.deviceId } } });
      if (device?.revokedAt) throw new UnauthorizedException('This device has been blocked');
    }
    const next = randomBytes(32).toString('base64url');
    // Only one caller can win the swap, so two tabs refreshing at once can't both succeed.
    const won = await this.prisma.session.updateMany({
      where: { id, refreshHash: session.refreshHash },
      data: { refreshHash: sha(next), previousHash: session.refreshHash, lastUsedAt: new Date(), expiresAt: new Date(Date.now() + REFRESH_DAYS * 86400000) },
    });
    if (won.count === 0) throw new UnauthorizedException('Sign in again');
    return { accessToken: this.accessToken(user, session), refreshToken: `${id}.${next}` };
  }

  async sessions(userId: string, currentId?: string) {
    const rows = await this.prisma.session.findMany({ where: { userId, revokedAt: null, expiresAt: { gt: new Date() } }, orderBy: { lastUsedAt: 'desc' } });
    return rows.map((s) => ({ id: s.id, deviceName: s.deviceName ?? 'Unknown device', ip: s.ip, createdAt: s.createdAt, lastUsedAt: s.lastUsedAt, current: s.id === currentId }));
  }

  async revokeSession(userId: string, id: string) {
    const done = await this.prisma.session.updateMany({ where: { id, userId, revokedAt: null }, data: { revokedAt: new Date() } });
    if (done.count === 0) throw new NotFoundException('Session not found');
    return { success: true };
  }

  /** Ends every session of the user, or all but [keep]. */
  async revokeAll(userId: string, keep?: string) {
    await this.prisma.session.updateMany({ where: { userId, revokedAt: null, ...(keep ? { id: { not: keep } } : {}) }, data: { revokedAt: new Date() } });
    return { success: true };
  }

  // ---- one-time codes: email checks and password resets ----

  private async sendCode(userId: string, email: string, purpose: 'VERIFY_EMAIL' | 'RESET_PASSWORD') {
    const recent = await this.prisma.oneTimeCode.findFirst({ where: { userId, purpose, createdAt: { gt: new Date(Date.now() - 60000) } } });
    if (recent) throw new BadRequestException('A code was just sent. Wait a minute before asking for another.');
    const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
    await this.prisma.oneTimeCode.updateMany({ where: { userId, purpose, usedAt: null }, data: { usedAt: new Date() } });
    await this.prisma.oneTimeCode.create({ data: { userId, purpose, codeHash: sha(`${userId}:${code}`), expiresAt: new Date(Date.now() + CODE_MINUTES * 60000) } });
    const text =
      purpose === 'VERIFY_EMAIL'
        ? [`Your ShopPilot email check code is ${code}.`, '', `It works for ${CODE_MINUTES} minutes. If you did not create a ShopPilot account, ignore this email.`]
        : [`Your ShopPilot password reset code is ${code}.`, '', `It works for ${CODE_MINUTES} minutes. If you did not ask for this, ignore this email: your password has not changed.`];
    await this.mail.send(email, purpose === 'VERIFY_EMAIL' ? 'Check your ShopPilot email' : 'Reset your ShopPilot password', text.join('\n'));
  }

  private async useCode(userId: string, purpose: 'VERIFY_EMAIL' | 'RESET_PASSWORD', code: string) {
    const row = await this.prisma.oneTimeCode.findFirst({ where: { userId, purpose, usedAt: null, expiresAt: { gt: new Date() } }, orderBy: { createdAt: 'desc' } });
    if (!row || row.attempts >= CODE_TRIES) throw new BadRequestException('That code has expired. Ask for a new one.');
    if (!same(sha(`${userId}:${code}`), row.codeHash)) {
      await this.prisma.oneTimeCode.update({ where: { id: row.id }, data: { attempts: { increment: 1 } } });
      throw new BadRequestException('That code is not right.');
    }
    await this.prisma.oneTimeCode.update({ where: { id: row.id }, data: { usedAt: new Date() } });
  }

  async resendVerification(userId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    if (user.emailVerifiedAt) return { verified: true };
    await this.sendCode(user.id, user.email, 'VERIFY_EMAIL');
    return { sent: this.mail.isConfigured };
  }

  async verifyEmail(userId: string, code: string) {
    await this.useCode(userId, 'VERIFY_EMAIL', code.trim());
    await this.prisma.user.update({ where: { id: userId }, data: { emailVerifiedAt: new Date() } });
    return { verified: true };
  }

  /** Always answers the same, so it can't be used to find out who has an account. */
  async forgotPassword(emailInput: string) {
    const user = await this.prisma.user.findUnique({ where: { email: normalizeEmail(emailInput) } });
    if (user?.isActive) await this.sendCode(user.id, user.email, 'RESET_PASSWORD').catch(() => undefined);
    return { sent: true };
  }

  async resetPassword(emailInput: string, code: string, newPassword: string) {
    const user = await this.prisma.user.findUnique({ where: { email: normalizeEmail(emailInput) } });
    if (!user?.isActive) throw new BadRequestException('That code is not right.');
    await this.useCode(user.id, 'RESET_PASSWORD', code.trim());
    await this.prisma.user.update({ where: { id: user.id }, data: { password: await hashPassword(newPassword), failedLogins: 0, lockedUntil: null, emailVerifiedAt: user.emailVerifiedAt ?? new Date() } });
    await this.revokeAll(user.id);
    return { success: true };
  }

  async me(userId: string) {
    const user = await this.prisma.user.findUnique({ where: { id: userId }, select: SAFE_USER_SELECT });
    const business = user ? await this.prisma.business.findUnique({ where: { id: user.businessId }, select: { name: true, logoBase64: true } }) : null;
    const { emailVerifiedAt, mfaEnabledAt, ...rest } = user ?? ({} as NonNullable<typeof user>);
    return { ...rest, emailVerified: !!emailVerifiedAt, mfaEnabled: !!mfaEnabledAt, businessName: business?.name, businessLogoBase64: business?.logoBase64 };
  }

  async updateProfile(userId: string, dto: UpdateProfileDto) {
    if (dto.avatarBase64) {
      assertValidImageBase64(dto.avatarBase64, 'Photo');
    }
    const { emailVerifiedAt: _v, mfaEnabledAt: _m, ...safe } = await this.prisma.user.update({
      where: { id: userId },
      data: {
        ...(dto.name !== undefined ? { name: dto.name } : {}),
        ...(dto.avatarBase64 !== undefined ? { avatarBase64: dto.avatarBase64 } : {}),
      },
      select: SAFE_USER_SELECT,
    });
    return safe;
  }

  async changePassword(userId: string, dto: ChangePasswordDto, keepSession?: string) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    const matches = await checkPassword(dto.currentPassword, user.password);
    if (!matches) {
      throw new UnauthorizedException('Current password is incorrect');
    }
    await this.prisma.user.update({ where: { id: userId }, data: { password: await hashPassword(dto.newPassword) } });
    // Anyone else signed in with the old password is signed out.
    await this.revokeAll(userId, keepSession);
    return { success: true };
  }

  // A true row delete would either fail (FK constraints from historical
  // Orders/Sales) or silently corrupt sales history. Instead: verify the
  // password, then deactivate + scrub personally-identifying fields.
  async deleteOwnAccount(userId: string, dto: DeleteAccountDto) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });

    if (user.role === 'OWNER') {
      throw new ForbiddenException(
        'The business owner account cannot be deleted this way. Transfer ownership to another admin first, or contact support to close the business account.',
      );
    }

    const matches = await checkPassword(dto.password, user.password);
    if (!matches) {
      throw new UnauthorizedException('Password is incorrect');
    }

    await this.prisma.user.update({
      where: { id: userId },
      data: { isActive: false, name: 'Deleted User', email: `deleted-${user.id}@shoppilot.invalid`, avatarBase64: null },
    });
    await this.revokeAll(userId);
    return { success: true };
  }

  private accessToken(user: { id: string; role: string; email: string; businessId: string }, session: { id: string; deviceId: string | null }) {
    return this.jwt.sign({ sub: user.id, businessId: user.businessId, role: user.role, email: user.email, sid: session.id, ...(session.deviceId ? { deviceId: session.deviceId } : {}) });
  }

  private async buildAuthResponse(
    user: { id: string; role: string; email: string; name: string; avatarBase64: string | null; emailVerifiedAt?: Date | null; mfaEnabledAt?: Date | null },
    businessId: string,
    businessName: string,
    businessLogoBase64: string | null,
    client: Client,
  ) {
    const secret = randomBytes(32).toString('base64url');
    const session = await this.prisma.session.create({
      data: {
        userId: user.id,
        businessId,
        refreshHash: sha(secret),
        deviceId: client.deviceId,
        deviceName: client.deviceName?.slice(0, 60),
        ip: client.ip,
        expiresAt: new Date(Date.now() + REFRESH_DAYS * 86400000),
      },
    });
    return {
      accessToken: this.accessToken({ ...user, businessId }, session),
      refreshToken: `${session.id}.${secret}`,
      user: {
        id: user.id,
        businessId,
        role: user.role,
        email: user.email,
        name: user.name,
        avatarBase64: user.avatarBase64,
        emailVerified: !!user.emailVerifiedAt,
        mfaEnabled: !!user.mfaEnabledAt,
        businessName,
        businessLogoBase64,
      },
    };
  }
}
