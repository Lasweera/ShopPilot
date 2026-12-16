import { money } from './money';

export interface Charge {
  date: Date;
  amount: number;
  /** Pay-by date of this charge, when it has its own. Otherwise the date plus the usual days to pay. */
  due?: Date | null;
  label?: string;
}

export interface OpenCharge {
  label: string;
  date: Date;
  due: Date;
  amount: number;
  open: number;
}

/**
 * What is past its due date, when repayments settle the oldest charges first.
 * `dueDate` is that of the oldest charge not yet settled, `open` lists the charges still unpaid (in part or whole).
 * A charge with no pay-by date and no usual days to pay is never counted as due.
 */
export function dues(charges: Charge[], settled: number, days: number | null, now = new Date()) {
  let overdue = 0;
  let dueDate: Date | null = null;
  const open: OpenCharge[] = [];
  for (const c of [...charges].sort((a, b) => a.date.getTime() - b.date.getTime())) {
    const covered = Math.min(settled, c.amount);
    settled = money(settled - covered);
    const left = money(c.amount - covered);
    if (left <= 0) continue;
    const due = c.due ?? (days === null ? null : new Date(c.date.getTime() + days * 86400000));
    if (!due) continue;
    open.push({ label: c.label ?? '', date: c.date, due, amount: c.amount, open: left });
    if (!dueDate || due < dueDate) dueDate = due;
    if (due < now) overdue = money(overdue + left);
  }
  return { overdue, dueDate, open };
}
