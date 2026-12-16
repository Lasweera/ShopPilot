import { Injectable, UnauthorizedException } from '@nestjs/common';
import { PassportStrategy } from '@nestjs/passport';
import { ExtractJwt, Strategy } from 'passport-jwt';
import { ConfigService } from '@nestjs/config';
import type { Request } from 'express';
import { PrismaService } from '../../prisma/prisma.service';
import { checkLicense } from '../../license/gate';

export interface JwtPayload {
  sub: string;
  businessId: string;
  role: string;
  email: string;
  deviceId?: string;
  sid?: string;
}

export interface AuthUser {
  userId: string;
  businessId: string;
  role: string;
  email: string;
  /** The shop the caller's device works at; "" is the main one. */
  branchId: string;
  deviceId?: string;
  deviceName?: string;
  sessionId?: string;
  /** The limits of the owner-made role this person has, when they have one. */
  roleLimits?: { maxDiscountPercent: number; canRefund: boolean; canSellOnCredit: boolean; canAddCustomItem: boolean; canOverridePrice: boolean };
}

@Injectable()
export class JwtStrategy extends PassportStrategy(Strategy) {
  constructor(
    config: ConfigService,
    private prisma: PrismaService,
  ) {
    super({
      jwtFromRequest: ExtractJwt.fromAuthHeaderAsBearerToken(),
      ignoreExpiration: false,
      secretOrKey: config.getOrThrow<string>('JWT_SECRET'),
      passReqToCallback: true,
    });
  }

  async validate(req: Request, payload: JwtPayload): Promise<AuthUser> {
    // Read each time, so suspending someone or changing their role takes effect at once.
    const user = await this.prisma.user.findUnique({
      where: { id: payload.sub },
      select: { isActive: true, role: true, name: true, staffRole: { select: { maxDiscountPercent: true, canRefund: true, canSellOnCredit: true, canAddCustomItem: true, canOverridePrice: true } } },
    });
    if (!user?.isActive) throw new UnauthorizedException('This account has been deactivated');

    // A signed-out or ended session stops working at once, not when its token runs out.
    if (payload.sid) {
      const session = await this.prisma.session.findUnique({ where: { id: payload.sid }, select: { revokedAt: true, expiresAt: true } });
      if (!session || session.revokedAt || session.expiresAt < new Date()) throw new UnauthorizedException('Sign in again');
    }
    const { businessId } = payload;
    await checkLicense(this.prisma, req, businessId, payload.deviceId ?? (String(req.headers['x-device-id'] ?? '').slice(0, 64) || undefined));
    const auth: AuthUser = { userId: payload.sub, businessId, role: user.role, email: payload.email, branchId: '', sessionId: payload.sid, roleLimits: user.staffRole ?? undefined };
    // The id signed into the token wins, so a blocked device can't just stop sending it.
    const deviceId = payload.deviceId ?? String(req.headers['x-device-id'] ?? '').slice(0, 64);
    if (!deviceId) return auth;

    const where = { businessId_id: { businessId, id: deviceId } };
    let device = await this.prisma.device.findUnique({ where });
    if (!device) {
      const name = String(req.headers['x-device-name'] ?? 'Device').slice(0, 60);
      device = await this.prisma.device.upsert({ where, update: {}, create: { businessId, id: deviceId, name, lastUser: user.name } });
    }
    if (device.revokedAt) throw new UnauthorizedException('This device has been blocked');
    // The device's own clock, as it sent it. Kept beside the server's so a wrong clock is seen, not hidden.
    const sent = Number(req.headers['x-device-time']);
    const skew = Number.isFinite(sent) && sent > 0 ? Math.round((sent - Date.now()) / 1000) : null;
    if (skew !== null && Math.abs(skew) > 300 && Math.abs((device.clockSkewSec ?? 0) - skew) > 60) {
      await this.prisma.auditLog.create({ data: { businessId, userId: payload.sub, action: 'CLOCK_DRIFT', summary: `${device.name}: clock is ${Math.abs(skew)} seconds ${skew > 0 ? 'ahead of' : 'behind'} the server`, entityId: deviceId, deviceName: device.name } }).catch(() => undefined);
    }
    if (Date.now() - device.lastSeenAt.getTime() > 10 * 60 * 1000 || (skew !== null && skew !== device.clockSkewSec && Math.abs((device.clockSkewSec ?? 0) - skew) > 60)) {
      await this.prisma.device.update({ where, data: { lastSeenAt: new Date(), lastUser: user.name, ...(skew !== null ? { clockSkewSec: skew } : {}) } });
    }
    return { ...auth, branchId: device.branchId, deviceId, deviceName: device.name };
  }
}
