import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/models/accounts.dart';
import 'package:shoppilot/features/pos/checkout_dialog.dart';

void main() {
  test('a shift reads its card and bank totals', () {
    final p = PastShift.fromJson({'id': 's', 'openedAt': '2026-12-14T09:00:00Z', 'tenders': {'CARD': {'expected': 100, 'counted': 90}, 'OTHER': {'expected': 0, 'counted': null}}});
    expect(p.tenders['CARD'], (expected: 100.0, counted: 90.0));
    expect(p.tenders['OTHER']!.counted, isNull);
  });

  testWidgets('store credit is shown when paying on account', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CheckoutDialog(total: 200, creditCustomer: 'Kamal', storeCredit: 100)));
    await tester.tap(find.text('On account'));
    await tester.pumpAndSettle();
    expect(find.text('Kamal has 100.00 store credit.'), findsOneWidget);
  });
}
