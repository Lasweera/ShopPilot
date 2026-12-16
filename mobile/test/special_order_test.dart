import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/special_order.dart';
import 'package:shoppilot/features/special_orders/special_orders_screen.dart';

void main() {
  final json = {
    'id': 'o', 'number': 3, 'status': 'READY', 'customerName': 'Kamal', 'customerPhone': '0771', 'expectedAt': null, 'note': null,
    'lines': [{'name': 'Kettle', 'quantity': 2, 'unitPrice': 100}], 'total': 200, 'deposit': 50, 'due': 150,
  };

  testWidgets('an order shows what is left to pay and can be collected', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Provider<ApiClient>(create: (_) => ApiClient(), child: MaterialApp(home: SpecialOrderScreen(order: SpecialOrder.fromJson(json)))));
    expect(find.text('2 x Kettle'), findsOneWidget);
    expect(find.text('Collect and take 150.00'), findsOneWidget);
    await tester.tap(find.text('Collect and take 150.00'));
    await tester.pumpAndSettle();
    expect(find.text('Hand over order 3'), findsOneWidget);
    expect(find.text('Bank transfer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
