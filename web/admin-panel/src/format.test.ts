import { money, sentence, toCsv, words } from './format';

describe('format', () => {
  it('shows money with two decimals', () => {
    expect(money(1500, 'LKR')).toMatch(/^LKR 1.500\.00$/);
  });
  it('turns status codes into words', () => {
    expect(words('PAYMENT_SUBMITTED')).toBe('payment submitted');
    expect(sentence('IN_PROGRESS')).toBe('In progress');
  });
  it('quotes CSV cells and starts with a byte-order mark', () => {
    const csv = toCsv(['a', 'b'], [{ a: 'say "hi"', b: null }]);
    expect(csv.startsWith('﻿')).toBe(true);
    expect(csv).toContain('"say ""hi""",""');
  });
});
