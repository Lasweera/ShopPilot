import 'package:shoppilot/features/business/business_provider.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts, Inv;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/returns.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/dashboard/dashboard_provider.dart';
import 'package:shoppilot/features/inventory/inventory_provider.dart';
import 'package:shoppilot/features/inventory/inventory_screen.dart';
import 'package:shoppilot/features/orders/order_history_provider.dart';
import 'package:shoppilot/features/returns/return_screen.dart';
import 'package:shoppilot/features/stock/stock_count_screen.dart';
import 'package:shoppilot/features/stock/stock_history_screen.dart';

class FakeApi extends ApiClient {
  final posts = <(String, Map<String, dynamic>)>[];

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    if (path.startsWith('/returns/order/')) {
      return {
        'total': 56.99,
        'refunded': 0,
        'lines': [
          {'orderItemId': 'a', 'name': 'Ceylon tea 200g', 'quantity': 5, 'returned': 0, 'refundableAmount': 47.33, 'stocked': true},
          {'orderItemId': 'b', 'name': 'Carrier bag', 'quantity': 3, 'returned': 0, 'refundableAmount': 9.66, 'stocked': false},
        ],
        'returns': [],
      };
    }
    if (path == '/inventory') {
      return [
        {'id': 'b1', 'itemId': 'i0', 'item': {'name': 'Ceylon tea 200g'}, 'batchNumber': 'B1', 'purchasePrice': 5, 'salesPrice': 10, 'stock': 12},
        {'id': 'b2', 'itemId': 'i1', 'item': {'name': 'Fish bun'}, 'batchNumber': 'B2', 'purchasePrice': 5, 'salesPrice': 10, 'stock': 3},
      ];
    }
    if (path == '/stock/movements') {
      return [
        for (final (type, q, why) in [('RETURN', 1, 'Changed mind'), ('DAMAGE', -2, 'Torn pack'), ('SALE', -5, null)])
          {'itemName': 'Ceylon tea 200g', 'batchNumber': 'B1', 'type': type, 'quantity': q, 'reason': why, 'userName': 'Owner', 'createdAt': '2026-12-13T09:00:00Z'},
      ];
    }
    return [];
  }

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    posts.add((path, body!));
    return {};
  }
}

void main() {
  final net = ConnectivityProvider();
  late FakeApi api;
  late AuthProvider auth;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });
  setUp(() {
    api = FakeApi();
    auth = AuthProvider(api, net)..currentUser = {'id': 'u', 'name': 'Owner', 'role': 'OWNER'};
  });

  Future<void> show(WidgetTester tester, Size size, Widget home, {double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<ConnectivityProvider>.value(value: net),
        ChangeNotifierProvider<SyncService>(create: (_) => SyncService(api)),
        ChangeNotifierProvider<BusinessProvider>(create: (_) => BusinessProvider(api)),
        ChangeNotifierProvider<InventoryProvider>(create: (_) => Inv(api, net)),
        ChangeNotifierProvider<OrderHistoryProvider>(create: (_) => OrderHistoryProvider(api, net)),
        ChangeNotifierProvider<DashboardProvider>(create: (_) => DashboardProvider(api)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
        home: home,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> shot(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));

  test('refund amounts match the server', () {
    final sale = ReturnableSale(total: 56.99, refunded: 0, returns: [], lines: [
      ReturnableLine(orderItemId: 'a', name: 'Tea', quantity: 5, returned: 0, refundableAmount: 47.33),
      ReturnableLine(orderItemId: 'b', name: 'Bag', quantity: 3, returned: 0, refundableAmount: 9.66),
    ]);
    expect(sale.refundFor({'a': 4}), 37.86);
    expect(sale.refundFor({'a': 5, 'b': 3}), 56.99);
  });

  testWidgets('return some of a sale', (tester) async {
    await show(tester, const Size(390, 800), const ReturnScreen(orderId: 'o1'));
    expect(find.text('Choose what came back'), findsOneWidget);
    await tester.tap(find.byTooltip('Return one more Ceylon tea 200g'));
    await tester.pump();
    await tester.tap(find.byTooltip('Return one more Ceylon tea 200g'));
    await tester.tap(find.byTooltip('Return one more Carrier bag'));
    await tester.tap(find.text('Damaged'));
    await tester.pumpAndSettle();
    // Damaged goods are not restocked unless ticked; a custom item has no stock.
    expect(find.byType(CheckboxListTile), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, false);
    await shot('return');
    await tester.tap(find.text('Refund 22.15'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Refund'));
    await tester.pumpAndSettle();
    final (path, body) = api.posts.single;
    expect(path, '/returns');
    expect(body['reason'], 'Damaged');
    expect(body['lines'], [
      {'orderItemId': 'a', 'quantity': 2, 'restock': false, 'disposition': 'DAMAGED'},
      {'orderItemId': 'b', 'quantity': 1, 'restock': false},
    ]);
  });

  testWidgets('adjust a batch from the inventory list', (tester) async {
    await show(tester, const Size(390, 800), const InventoryScreen());
    await shot('stock_inventory');
    await tester.tap(find.text('Fish bun'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity to remove'), '9');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Only 3 in stock'), findsOneWidget);
    expect(find.text('Say why, so it can be checked later'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity to remove'), '2');
    await tester.enterText(find.widgetWithText(TextFormField, 'Reason'), 'Squashed');
    await shot('adjust');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final (path, body) = api.posts.single;
    expect(path, '/stock/adjust');
    expect([body['inventoryId'], body['type'], body['quantity'], body['reason']], ['b0', 'DAMAGE', 2, 'Squashed']);
  });

  testWidgets('a cashier cannot change stock', (tester) async {
    auth.currentUser = {'id': 'c', 'name': 'Cash', 'role': 'CASHIER'};
    await show(tester, const Size(390, 800), const InventoryScreen());
    expect(find.byTooltip('Count stock'), findsNothing);
    await tester.tap(find.text('Fish bun'));
    await tester.pumpAndSettle();
    expect(find.text('Adjust stock'), findsNothing);
  });

  testWidgets('count stock and save only the differences', (tester) async {
    await show(tester, const Size(390, 800), const StockCountScreen());
    expect(find.text('Count what is on the shelf'), findsOneWidget);
    expect(find.textContaining('system'), findsNothing);
    await tester.enterText(find.byType(TextFormField).at(0), '12');
    await tester.enterText(find.byType(TextFormField).at(1), '1');
    await tester.pumpAndSettle();
    expect(find.text('2 missing'), findsNothing);
    await tester.tap(find.text('Check 2 counted'));
    await tester.pumpAndSettle();
    expect(find.text('2 missing'), findsOneWidget);
    await shot('count');
    await tester.tap(find.text('Save 1 difference'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Save count'));
    await tester.pumpAndSettle();
    expect(api.posts.single.$2['lines'], [
      {'inventoryId': 'b2', 'expected': 3, 'counted': 1},
    ]);
  });

  testWidgets('stock history, desktop and phone', (tester) async {
    await show(tester, const Size(1100, 500), const StockHistoryScreen());
    expect(find.text('Torn pack'), findsOneWidget);
    await shot('ledger');
  });

  testWidgets('new screens with large text on a small phone', (tester) async {
    for (final screen in const [ReturnScreen(orderId: 'o1'), StockCountScreen(), StockHistoryScreen(), InventoryScreen()]) {
      await show(tester, const Size(320, 640), screen, textScale: 1.5);
      expect(tester.takeException(), isNull, reason: '$screen');
      await tester.pumpWidget(const SizedBox());
    }
  });
}
