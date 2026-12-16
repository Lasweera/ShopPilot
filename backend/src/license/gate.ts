import { ForbiddenException } from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service';

/** On when the server should refuse shop work without a live licence. Off while developing. */
export const licenseRequired = () => process.env.LICENSE_ENFORCEMENT === 'on';

// What an unlicensed or locked business can still reach: signing in, seeing and
// paying for the order, and its own profile.
const OPEN = [/^\/api\/v1\/auth\//, /^\/api\/v1\/support$/, /^\/api\/v1\/license(\/|$)/, /^\/api\/v1\/business\/me$/];

/**
 * Called for every signed-in request. Throws with a code the app understands.
 * Devices over the plan's allowance (oldest first) are the ones turned away.
 */
export async function checkLicense(prisma: PrismaService, req: { method: string; originalUrl?: string; url: string }, businessId: string, deviceId?: string) {
  if (!licenseRequired()) return;
  const path = (req.originalUrl ?? req.url).split('?')[0];
  if (OPEN.some((r) => r.test(path))) return;

  const license = await prisma.license.findUnique({ where: { businessId }, include: { plan: true } });
  if (!license) throw new ForbiddenException({ statusCode: 403, code: 'LICENSE_REQUIRED', message: 'This shop needs a ShopPilot licence. Open Licence to buy or activate one.' });
  if (license.status !== 'ACTIVE') {
    throw new ForbiddenException({
      statusCode: 403,
      code: license.status === 'SUSPENDED' ? 'LICENSE_SUSPENDED' : 'LICENSE_REVOKED',
      message: `This licence is ${license.status.toLowerCase()}${license.reason ? `: ${license.reason}` : ''}. Contact ShopPilot support.`,
    });
  }
  if (deviceId) {
    const devices = await prisma.device.findMany({ where: { businessId, revokedAt: null }, orderBy: { createdAt: 'asc' }, select: { id: true } });
    const place = devices.findIndex((d) => d.id === deviceId);
    // A device we haven't seen takes the next place, if there is one.
    const over = place === -1 ? devices.length >= license.plan.maxDevices : place >= license.plan.maxDevices;
    if (over) {
      throw new ForbiddenException({ statusCode: 403, code: 'DEVICE_LIMIT', message: `This plan allows ${license.plan.maxDevices} device(s). Ask the owner to release one in Licence.` });
    }
  }
}
