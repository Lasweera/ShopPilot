import { money } from './money';

export type TaxLine = { total: number; taxRate: number };

/**
 * Splits the bill discount over the lines and works out each line's tax.
 * The app does the same sum (lib/core/models/tax.dart) so offline totals match.
 */
export function priceBill(lines: TaxLine[], discount: number, inclusive: boolean, rounding: number) {
  const subtotal = money(lines.reduce((n, l) => n + l.total, 0));
  const share = subtotal > 0 ? (subtotal - discount) / subtotal : 0;
  const taxes = lines.map((l) => {
    const net = l.total * share;
    return money(inclusive ? (net * l.taxRate) / (100 + l.taxRate) : (net * l.taxRate) / 100);
  });
  const tax = money(taxes.reduce((n, t) => n + t, 0));
  const exact = money(subtotal - discount + (inclusive ? 0 : tax));
  const total = rounding > 0 ? money(Math.round(exact / rounding) * rounding) : exact;
  return { subtotal, taxes, tax, total, rounding: money(total - exact) };
}

/** The shop's rate on a given day: a scheduled rate takes over from its start date. */
export function currentTaxRate(b: { taxRate: unknown; nextTaxRate?: unknown; nextTaxFrom?: Date | null }, at = new Date()): number {
  return Number(b.nextTaxFrom && b.nextTaxRate !== null && b.nextTaxRate !== undefined && b.nextTaxFrom <= at ? b.nextTaxRate : b.taxRate);
}
