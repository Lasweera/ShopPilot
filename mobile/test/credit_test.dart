import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/features/pos/checkout_dialog.dart';
import 'package:shoppilot/features/widgets/import_contacts_screen.dart';

void main() {
  test('contact rows are read by their headings', () {
    expect(readContacts('Name\tPhone\tCredit limit\nKamal\t0771\t1,500', {'Name': 'name', 'Phone': 'phone', 'Credit limit': 'creditLimit'}), [
      {'name': 'Kamal', 'phone': '0771', 'creditLimit': 1500.0},
    ]);
    expect(() => readContacts('Phone\n1', {'Name': 'name', 'Phone': 'phone'}), throwsFormatException);
  });

  testWidgets('selling over the credit limit is warned about', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CheckoutDialog(total: 200, creditCustomer: 'Kamal', creditLeft: 150)));
    expect(find.text('This goes over their credit limit.'), findsNothing);
    await tester.tap(find.text('On account'));
    await tester.pumpAndSettle();
    expect(find.text('This goes over their credit limit.'), findsOneWidget);
  });
}
