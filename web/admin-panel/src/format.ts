export const money = (n: number, currency = 'LKR') =>
  `${currency} ${Number(n).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

export const when = (d?: string | null) => (d ? new Date(d).toLocaleString() : '');
export const day = (d?: string | null) => (d ? new Date(d).toLocaleDateString() : '');

/** "PAYMENT_SUBMITTED" -> "payment submitted" */
export const words = (s: string) => s.replace(/_/g, ' ').toLowerCase();
export const sentence = (s: string) => words(s).replace(/^./, (c) => c.toUpperCase());

const cell = (v: unknown) => `"${String(v ?? '').replace(/"/g, '""')}"`;
/** Excel-friendly CSV (BOM first so non-English names open correctly). */
export function toCsv(head: string[], rows: Record<string, unknown>[]) {
  return '﻿' + [head.join(','), ...rows.map((r) => head.map((k) => cell(r[k])).join(','))].join('\r\n');
}
