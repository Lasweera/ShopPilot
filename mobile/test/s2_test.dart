import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/inventory/value_screen.dart';
import 'package:shoppilot/features/items/cost_history_screen.dart';
import 'package:shoppilot/features/suppliers/supplier_screen.dart';

final _now = DateTime.now().toUtc().toIso8601String();

class Api extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => path.contains('suppliers')
      ? {'id': 's', 'name': 'Central Mills (Private) Limited', 'phone': '077 000 0002', 'terms': '30 days', 'leadDays': 3, 'balance': 4820, 'statement': [{'type': 'RETURN', 'date': _now, 'detail': '5 x Rice 5kg', 'change': -300, 'balance': 4820}]}
      : path.contains('valuation')
          ? {'cost': 1234567.5, 'retail': 1800000, 'items': [{'name': 'Basmati rice premium long grain', 'category': 'Grocery', 'stock': 12.5, 'cost': 750, 'retail': 1250}]}
          : {'history': [{'supplierName': 'Mills', 'date': _now, 'quantity': 40, 'unitCost': 60}], 'suppliers': [{'supplierName': 'Mills', 'lastCost': 60, 'lowestCost': 58, 'averageCost': 59.4, 'purchases': 3, 'leadDays': 3, 'terms': '30 days'}]};
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });
  testWidgets('purchasing views fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (screen, find1) in [(const SupplierScreen(id: 's'), 'You owe'), (const StockValueScreen(), 'At cost'), (const CostHistoryScreen(itemId: 'i', itemName: 'Rice'), 'Every purchase')]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(Provider<ApiClient>.value(
        value: Api(),
        child: MaterialApp(theme: AppTheme.light, builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.4)), child: child!), home: screen),
      ));
      await tester.pumpAndSettle();
      expect(find.text(find1), findsOneWidget);
    }
  });
}
