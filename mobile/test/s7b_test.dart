import 'package:shoppilot/core/offline/local_database.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/purchasing.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/business/business_provider.dart';
import 'package:shoppilot/features/inventory/inventory_provider.dart';
import 'package:shoppilot/features/items/product_form.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';
import 'package:shoppilot/features/purchases/purchases_provider.dart';
import 'package:shoppilot/features/purchases/receive_screen.dart';
import 'package:shoppilot/features/suppliers/suppliers_provider.dart';

class Api extends ApiClient {
  Map<String, dynamic>? sent;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => switch (path) {
        '/items' => [{'id': 'i', 'name': 'Soap', 'basePrice': 90, 'costPrice': 50, 'unit': 'pc', 'packName': 'box', 'packSize': 24}],
        '/suppliers' => [{'id': 's', 'name': 'Mills'}],
        _ => [],
      };

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    sent = body;
    return {'costChanges': []};
  }

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b', 'role': 'OWNER'};
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = await Directory.systemTemp.createTemp('s7');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  Future<Api> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = Api();
    final net = ConnectivityProvider()..isOnline = true;
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider.value(value: net),
        ChangeNotifierProvider(create: (_) => SyncService(api)),
        ChangeNotifierProvider(create: (_) => AuthProvider(api, net)..currentUser = {'role': 'OWNER'}),
        ChangeNotifierProvider(create: (_) => BusinessProvider(api)),
        ChangeNotifierProvider(create: (_) => PosProvider(api, net)),
        ChangeNotifierProvider(create: (_) => InventoryProvider(api, net)),
        ChangeNotifierProvider(create: (_) => SuppliersProvider(api, net)),
        ChangeNotifierProvider(create: (_) => PurchasesProvider(api, net)),
      ],
      child: MaterialApp(theme: AppTheme.light, home: screen),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return api;
  }

  testWidgets('receiving by the box stocks single pieces', (tester) async {
    final order = PurchaseOrder(id: 'o', number: 1, supplierId: 's', supplierName: 'Mills', status: 'ORDERED', createdAt: DateTime.now(), lines: [OrderLine(itemId: 'i', name: 'Soap', quantity: 48, unitCost: 50)]);
    final api = await show(tester, ReceiveScreen(order: order));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(find.text('2'), findsOneWidget); // 48 pieces = 2 boxes
    expect(find.text('1200.00'), findsOneWidget); // cost of one box
    expect(find.textContaining('48 to stock at 50.00 each'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/packs.png'));
    await tester.tap(find.byType(ElevatedButton));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    final line = (api.sent!['items'] as List).single as Map;
    expect([line['quantity'], line['unitCost'], line['salesPrice']], [48, 50.0, 90.0]);
  });

  testWidgets('a unit of your own fits a small phone', (tester) async {
    await show(tester, const ProductForm());
    final unit = find.byType(DropdownButtonFormField<String>).first;
    await tester.scrollUntilVisible(unit, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(unit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other…').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Can be sold in parts'), 200, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/own_unit.png'));
  });
}
