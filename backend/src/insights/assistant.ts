import { PrismaService } from '../prisma/prisma.service';
import { analyse } from '../reports/analysis';
import { ReportsService } from '../reports/reports.service';
import { aiReady, askClaude, shape, text } from './ai';
import { localDay, reorder } from './insights';

type Figure = { label: string; value: string };
export type Answer = { answer: string; period: string; definition: string; figures: Figure[]; source: 'built-in' | 'ai' };

/** The period a question names; the last 30 days if it names none. */
function periodOf(q: string, tz: number) {
  const at = (back: number) => localDay(tz, back);
  const day = new Date(Date.now() + tz * 60000);
  const month = (back: number) => new Date(Date.UTC(day.getUTCFullYear(), day.getUTCMonth() - back, 1) - tz * 60000);
  const weekday = (day.getUTCDay() + 6) % 7; // Monday first
  const before = (d: Date) => new Date(+d - 1);
  const n = /(?:last|past) (\d{1,3}) days/.exec(q);
  if (n) return { label: `last ${n[1]} days`, from: at(Number(n[1]) - 1), to: undefined };
  if (q.includes('yesterday')) return { label: 'yesterday', from: at(1), to: before(at(0)) };
  if (q.includes('today')) return { label: 'today', from: at(0), to: undefined };
  if (q.includes('last week')) return { label: 'last week', from: at(weekday + 7), to: before(at(weekday)) };
  if (q.includes('week')) return { label: 'this week', from: at(weekday), to: undefined };
  if (q.includes('last month')) return { label: 'last month', from: month(1), to: before(month(0)) };
  if (q.includes('month')) return { label: 'this month', from: month(0), to: undefined };
  if (q.includes('year')) return { label: 'last 365 days', from: at(364), to: undefined };
  return { label: 'last 30 days', from: at(29), to: undefined };
}

const m = (n: number) => n.toFixed(2);

export async function ask(db: PrismaService, businessId: string, branchId: string, question: string, tz: number, ai = false): Promise<Answer> {
  const q = question.toLowerCase();
  const period = periodOf(q, tz);
  const report = () => analyse(db, businessId, period.from.toISOString(), period.to?.toISOString(), tz);
  const has = (...words: string[]) => words.some((w) => q.includes(w));
  const reply = (answer: string, definition: string, figures: Figure[], label = period.label): Answer => ({ answer, period: label, definition, figures, source: 'built-in' });
  const why = has('why', 'should', 'compare', 'how can', 'predict', 'forecast');

  // Anything asking for reasons or advice goes to the AI, when there is one.
  if (!(why && ai && aiReady())) {
    if (has('owe')) {
      const balances = await new ReportsService(db).balances(businessId);
      if (has('we owe', 'i owe', 'supplier')) {
        return reply(`You owe suppliers ${m(balances.payableTotal)}.`, 'Purchases less payments and returns to suppliers.', balances.payable.slice(0, 5).map((s) => ({ label: s.name, value: m(s.balance) })), 'as of now');
      }
      return reply(`${balances.receivable.length} customer(s) owe ${m(balances.receivableTotal)}.`, 'Unpaid credit sales less payments received and returns.', balances.receivable.slice(0, 5).map((c) => ({ label: c.name, value: m(c.balance) })), 'as of now');
    }
    if (has('reorder', 'low stock', 'running out', 'run out', 'need to order')) {
      const rows = await reorder(db, businessId, branchId);
      return reply(rows.length ? `${rows.length} product(s) need ordering.` : 'Nothing needs ordering right now.', 'Stock and open orders will not cover supplier delivery time plus the minimum, at the last 30 days’ sales rate.', rows.slice(0, 5).map((r) => ({ label: r.itemName, value: `order ${r.suggested} ${r.unit}` })), 'as of now');
    }
    if (has('product', 'item', 'selling', 'seller', 'sold')) {
      const r = await report();
      const byProfit = has('profit', 'margin', 'earn');
      const byCount = has('quantity', 'units', 'how many', 'most sold');
      const least = has('least', 'worst', 'lowest');
      const key = byProfit ? 'margin' : byCount ? 'quantity' : 'revenue';
      const rows = [...r.products].sort((a, b) => (least ? a[key] - b[key] : b[key] - a[key])).slice(0, 5);
      const what = byProfit ? 'gross profit' : byCount ? 'units sold' : 'sales value';
      return reply(rows.length ? `${rows[0].name} had the ${least ? 'lowest' : 'highest'} ${what}.` : 'No products were sold in that period.', byProfit ? 'Gross profit: sales before tax, after discounts, less what those units cost.' : byCount ? 'Units sold, less returns.' : 'Sales value before tax, after discounts and returns.', rows.map((p) => ({ label: p.name, value: byCount ? String(p.quantity) : m(p[key]) })));
    }
    if (has('profit', 'margin')) {
      const r = await report();
      return reply(`Gross profit was ${m(r.profit.grossProfit)} and net profit ${m(r.profit.netProfit)}.`, 'Gross profit is sales before tax less cost of goods sold. Net profit also takes off recorded expenses.', [
        { label: 'Revenue before tax', value: m(r.profit.revenue) },
        { label: 'Cost of goods', value: m(r.profit.cost) },
        { label: 'Gross profit', value: m(r.profit.grossProfit) },
        { label: 'Expenses', value: m(r.profit.expenses) },
        { label: 'Net profit', value: m(r.profit.netProfit) },
      ]);
    }
    if (has('expense', 'spend', 'spent')) {
      const r = await report();
      return reply(`Expenses were ${m(r.profit.expenses)}.`, 'Recorded expenses dated in the period. Stock purchases are not included.', [{ label: 'Expenses', value: m(r.profit.expenses) }]);
    }
    if (has('sales', 'sale', 'revenue', 'turnover', 'take', 'made')) {
      const r = await report();
      return reply(`${r.overview.sales} sale(s) worth ${m(r.overview.total)}.`, 'Completed sales including tax, after discounts.', [
        { label: 'Sales', value: String(r.overview.sales) },
        { label: 'Total', value: m(r.overview.total) },
        { label: 'Average', value: m(r.overview.average) },
        { label: 'Refunds', value: m(r.overview.refunds) },
      ]);
    }
  }

  if (!(ai && aiReady())) {
    return reply('I can answer about sales, profit, expenses, best and worst products, what to reorder and who owes what. Open questions need the AI helpers switched on in Settings.', '', [], '');
  }
  const r = await report();
  // Totals only: no customer or staff names leave the server.
  const facts = {
    period: period.label,
    overview: r.overview,
    profit: r.profit,
    products: r.products.slice(0, 40),
    categories: r.categories,
    paymentMethods: r.methods,
    days: r.days,
    hours: r.hours,
  };
  const out = await askClaude<{ answer: string; definition: string; figures: Figure[] }>(
    'You help the owner of a small shop understand their figures. Answer only from the data given; if it cannot answer the question, say so. Be brief and plain. State how any metric you use is defined, and list the figures that support the answer.',
    [{ type: 'text', text: `Data for ${period.label}:\n${JSON.stringify(facts)}\n\nQuestion: ${question}` }],
    shape({ answer: text, definition: text, figures: { type: 'array', items: shape({ label: text, value: text }) } }),
  );
  return { ...out, period: period.label, source: 'ai' };
}
