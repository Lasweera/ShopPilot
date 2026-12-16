import { Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';

/** Records who did what. Pass the transaction client so it is saved with the change. */
export function audit(db: Prisma.TransactionClient, user: AuthUser, action: string, summary: string, entityId?: string) {
  return db.auditLog.create({
    data: { businessId: user.businessId, userId: user.userId, action, summary, entityId, deviceName: user.deviceName },
  });
}
