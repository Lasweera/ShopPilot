import { Prisma } from '@prisma/client';

// Decimals go out as JSON numbers, so whole quantities stay whole numbers for older apps.
(Prisma.Decimal.prototype as unknown as { toJSON: () => number }).toJSON = function (this: Prisma.Decimal) {
  return this.toNumber();
};
