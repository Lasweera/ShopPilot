import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/features/helpers/shelf_gap_page.dart';
import 'package:shoppilot/features/home/destinations.dart';

void main() {
  final tea = Item(id: 't', name: 'Tea', basePrice: 100, minStock: 5);

  test('a low shelf with stock in storage says how many to bring, never more than there is', () {
    expect(shelfAdvice(tea, 2, 40)!.kind, 'bring');
    expect(shelfAdvice(tea, 2, 40)!.amount, 8); // up to twice the warning level
    expect(shelfAdvice(tea, 2, 4)!.amount, 2); // only 2 more exist
  });

  test('a full shelf needs nothing; a shelf with more than the system has is flagged; nothing anywhere says order', () {
    expect(shelfAdvice(tea, 20, 40), isNull);
    expect(shelfAdvice(tea, 9, 6)!.kind, 'more');
    expect(shelfAdvice(tea, 0, 0)!.kind, 'out');
    // Low on the shelf and nothing in storage: nothing to bring.
    expect(shelfAdvice(tea, 3, 3), isNull);
  });

  test('the accountant sees records and reports but cannot reach selling, buying or staff', () {
    for (final d in [Destination.dashboard, Destination.reports, Destination.history, Destination.customers, Destination.expenses, Destination.inventory]) {
      expect(d.allows('ACCOUNTANT'), isTrue, reason: d.name);
    }
    for (final d in [Destination.pos, Destination.purchases, Destination.employees, Destination.shift, Destination.approvals, Destination.specialOrders]) {
      expect(d.allows('ACCOUNTANT'), isFalse, reason: d.name);
    }
  });
}
