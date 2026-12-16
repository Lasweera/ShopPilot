import { ForbiddenException } from '@nestjs/common';
import { ApprovalType, Prisma } from '@prisma/client';
import type { AuthUser } from '../auth/strategies/jwt.strategy';
import { money } from './money';

// An approval is for now, not for next week.
const VALID_MS = 30 * 60 * 1000;

/**
 * Lets a cashier do something restricted if a manager has approved at least this
 * much of it. `consume` spends the approval, so call that inside the same
 * transaction as the action. Otherwise the refusal tells the app what to ask for.
 */
export async function requireApproval(
  db: Prisma.TransactionClient,
  user: AuthUser,
  ids: string[] | undefined,
  type: ApprovalType,
  amount: number,
  message: string,
  consume: boolean,
) {
  const found = ids?.length
    ? await db.approvalRequest.findFirst({
        where: {
          id: { in: ids },
          businessId: user.businessId,
          requestedById: user.userId,
          type,
          status: 'APPROVED',
          decidedAt: { gte: new Date(Date.now() - VALID_MS) },
          amount: { gte: money(amount - 0.001) },
        },
      })
    : null;
  if (found && consume) {
    const spent = await db.approvalRequest.updateMany({ where: { id: found.id, status: 'APPROVED' }, data: { status: 'USED' } });
    if (spent.count === 1) return;
  } else if (found) {
    return;
  }
  throw new ForbiddenException({ statusCode: 403, message, approvalType: type, approvalAmount: money(amount) });
}
