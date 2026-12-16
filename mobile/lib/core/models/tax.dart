import 'business.dart';
import 'cart.dart';

/// The business settings that decide what a bill comes to.
class Pricing {
  final String taxName;
  final double taxRate;
  final bool inclusive;
  final double rounding;
  final String currency;

  const Pricing({this.taxName = 'Tax', this.taxRate = 0, this.inclusive = true, this.rounding = 0, this.currency = ''});

  factory Pricing.of(Business? b) => b == null
      ? const Pricing()
      : Pricing(taxName: b.taxName, taxRate: b.currentTaxRate, inclusive: b.taxInclusive, rounding: b.cashRounding, currency: b.currencySymbol);
}

class Bill {
  final double subtotal;
  final double tax;
  final double total;
  final double rounding;
  const Bill(this.subtotal, this.tax, this.total, this.rounding);
}

/// Splits the bill discount over the lines and works out each line's tax.
/// The server does the same sum (common/tax.ts).
Bill priceBill(List<({double total, double taxRate})> lines, double discount, Pricing pricing) {
  final subtotal = roundMoney(lines.fold(0, (n, l) => n + l.total));
  final share = subtotal > 0 ? (subtotal - discount) / subtotal : 0;
  final tax = roundMoney(lines.fold(0, (n, l) {
    final net = l.total * share;
    return n + roundMoney(pricing.inclusive ? net * l.taxRate / (100 + l.taxRate) : net * l.taxRate / 100);
  }));
  final exact = roundMoney(subtotal - discount + (pricing.inclusive ? 0 : tax));
  final total = pricing.rounding > 0 ? roundMoney((exact / pricing.rounding).round() * pricing.rounding) : exact;
  return Bill(subtotal, tax, total, roundMoney(total - exact));
}
