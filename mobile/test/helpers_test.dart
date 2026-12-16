import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/features/helpers/product_card.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';

class FakeApi extends ApiClient {
  Map<String, dynamic> card = {};
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    if (path.endsWith('/card')) return card;
    return [];
  }
}

void main() {
  testWidgets('the product card shows stock, sales and, for managers, cost and supplier', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi()
      ..card = {
        'id': 'i', 'name': 'Tea', 'price': 100, 'stock': 39, 'reserved': 4, 'onOrder': 10, 'sold7': 11, 'sold30': 40, 'lastSoldAt': '2026-12-14T10:00:00Z',
        'batches': [{'batchNumber': 'A', 'stock': 39, 'expireDate': null}], 'cost': 55, 'margin': 45,
        'lastPurchase': {'date': '2026-12-01T00:00:00Z', 'supplier': 'Mills', 'unitCost': 55, 'quantity': 50}, 'suppliers': ['Mills', 'Ceylon Co'],
      };
    final net = ConnectivityProvider()..isOnline = true;
    final item = Item(id: 'i', name: 'Tea', basePrice: 100);
    await tester.pumpWidget(MultiProvider(
      providers: [Provider<ApiClient>.value(value: api), ChangeNotifierProvider(create: (_) => PosProvider(api, net))],
      child: MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => showProductCard(c, item), child: const Text('open'))))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Available to sell'), findsOneWidget);
    expect(find.text('35'), findsOneWidget); // 39 in stock less 4 promised
    expect(find.text('45%'), findsOneWidget);
    expect(find.text('Mills'), findsWidgets);
    expect(find.text('Ceylon Co'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
