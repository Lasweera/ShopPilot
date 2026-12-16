/** Money is compared and stored to 2 decimals. */
/** Quantities are kept to 3 decimals (grams of a kilogram). */
export const qty = (n: number) => Math.round(n * 1000) / 1000;
export const money = (n: number) => Math.round(n * 100) / 100;

export const sum = (rows: { amount: unknown }[]) => money(rows.reduce((n, r) => n + Number(r.amount), 0));
