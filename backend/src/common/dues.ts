import { money } from './money';

/**
 * What is past its due date, when repayments settle the oldest charges first.
 * `dueDate` is that of the oldest charge not yet settled.
 */
export function dues(charges: { date: Date; amount: number }[], settled: number, days: number | null, now = new Date()) {
  let overdue = 0;
  let dueDate: Date | null = null;
  if (days === null) return { overdue, dueDate };
  for (const c of [...charges].sort((a, b) => a.date.getTime() - b.date.getTime())) {
    const covered = Math.min(settled, c.amount);
    settled = money(settled - covered);
    const open = money(c.amount - covered);
    if (open <= 0) continue;
    const due = new Date(c.date.getTime() + days * 86400000);
    dueDate ??= due;
    if (due < now) overdue = money(overdue + open);
  }
  return { overdue, dueDate };
}
