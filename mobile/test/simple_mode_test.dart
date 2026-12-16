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
import 'package:shoppilot/features/items/quick_add.dart';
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
    final dir = await Directory.systemTemp.createTemp('simple');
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

  testWidgets('Simple mode keeps optional product fields behind More options', (tester) async {
    await show(tester, const ProductForm());
    expect(find.text('Item name'), findsOneWidget);
    expect(find.text('More options'), findsOneWidget);
    expect(find.text('Wholesale price (optional)'), findsNothing);
    expect(find.text('Brand (optional)'), findsNothing);
    await tester.scrollUntilVisible(find.text('More options'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('More options'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Brand (optional)'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Brand (optional)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Quick add takes a name, a price and a barcode', (tester) async {
    await show(tester, Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => showQuickAdd(c), child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Quick add'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(3));
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('Required'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'Tea 100g');
    await tester.enterText(find.byType(TextFormField).at(1), '250');
    await tester.tap(find.text('Add'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Quick add'), findsNothing);
  });
}
