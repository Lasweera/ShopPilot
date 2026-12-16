import type { AuthUser } from '../auth/strategies/jwt.strategy';

type Limits = {
  cashierMaxDiscountPercent: number;
  cashierCanRefund: boolean;
  cashierCanSellOnCredit: boolean;
  cashierCanAddCustomItem: boolean;
  cashierCanOverridePrice: boolean;
};

/** The shop's limits for cashiers, replaced by the person's own role's limits when they have one. */
export function withRoleLimits<B extends Limits>(user: Pick<AuthUser, 'roleLimits'>, business: B): B {
  const r = user.roleLimits;
  if (!r) return business;
  return {
    ...business,
    cashierMaxDiscountPercent: r.maxDiscountPercent,
    cashierCanRefund: r.canRefund,
    cashierCanSellOnCredit: r.canSellOnCredit,
    cashierCanAddCustomItem: r.canAddCustomItem,
    cashierCanOverridePrice: r.canOverridePrice,
  };
}
