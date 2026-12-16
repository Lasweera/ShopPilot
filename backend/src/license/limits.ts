import { ForbiddenException } from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service';
import { licenseRequired } from './gate';

/**
 * Refuses to add one more user or branch than the plan allows. Only applies once
 * the server requires licences; a business without one is stopped by the gate anyway.
 */
export async function assertRoom(prisma: PrismaService, businessId: string, what: 'users' | 'branches') {
  if (!licenseRequired()) return;
  const license = await prisma.license.findUnique({ where: { businessId }, include: { plan: true } });
  if (!license) return;
  // The main shop counts as a branch, and everyone who can sign in counts as a user.
  const used = what === 'users' ? await prisma.user.count({ where: { businessId, isActive: true } }) : 1 + (await prisma.branch.count({ where: { businessId } }));
  const allowed = what === 'users' ? license.plan.maxUsers : license.plan.maxBranches;
  if (used >= allowed) {
    throw new ForbiddenException({
      statusCode: 403,
      code: 'PLAN_LIMIT',
      message: `Your ${license.plan.name} plan allows ${allowed} ${what === 'users' ? 'user(s)' : 'branch(es)'} and you already have ${used}. ${what === 'users' ? 'Deactivate someone first,' : 'Remove a branch first,'} or ask ShopPilot about a larger plan.`,
    });
  }
}
