import 'dart:convert';
import 'package:shoppilot/core/license/license_provider.dart';
import 'lic.dart';
import 'package:shoppilot/core/api/api_exception.dart';
import 'package:shoppilot/features/dashboard/dashboard_provider.dart';
import 'package:shoppilot/core/models/order.dart';
import 'package:shoppilot/features/home/home_shell.dart';
import 'package:shoppilot/features/auth/login_screen.dart';
import 'package:shoppilot/features/settings/settings_screen.dart';
import 'package:shoppilot/features/orders/order_history_provider.dart';
import 'package:shoppilot/features/inventory/inventory_provider.dart';
import 'package:shoppilot/core/models/inventory_batch.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/business.dart';
import 'package:shoppilot/core/models/cart.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/models/sale.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/business/business_provider.dart';
import 'package:shoppilot/features/orders/receipt_screen.dart';
import 'package:shoppilot/features/pos/checkout_dialog.dart';
import 'package:shoppilot/features/pos/pos_dialogs.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';
import 'package:shoppilot/features/pos/pos_screen.dart';

class Pos extends PosProvider {
  Pos(super.a, super.c);
  @override
  Future<void> loadItems() async {}
  @override
  Future<void> loadHeldSales() async {}
}

class Biz extends BusinessProvider {
  Biz(super.a);
  @override
  Future<void> load() async {}
}

class History extends OrderHistoryProvider {
  History(super.a, super.c) {
    orders = [
      OrderSummary(id: 'a', total: 554, createdAt: DateTime(2026, 12, 13, 10, 5), tableLabel: '4', itemCount: 3),
      OrderSummary(id: 'b', total: 190, createdAt: DateTime(2026, 12, 13, 9, 42), itemCount: 1),
    ];
  }
  @override
  Future<void> loadCompleted() async {}
}

class Inv extends InventoryProvider {
  Inv(super.a, super.c) {
    batches = [
      for (final (i, n) in ['Fish bun', 'Ceylon tea 200g', 'Milk 1L'].indexed)
        InventoryBatch(id: 'b$i', itemId: 'i$i', itemName: n, batchNumber: 'B0$i', stock: i == 0 ? 3 : 40, purchasePrice: 1, salesPrice: 2, expireDate: DateTime(2027, 3, 1)),
    ];
  }
  @override
  Future<void> loadAll() async {}
}

/// What the screens that call the server directly see in these tests.
class Offline extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => throw ApiException(0, 'No connection');
}

Future<ByteData> f2(String path) async => ByteData.view(Uint8List.fromList(File(path).readAsBytesSync()).buffer);

class Dash extends DashboardProvider {
  Dash(super.a) {
    week = [
      for (final (i, v) in [21000.0, 34000.0, 28000.0, 40000.0, 36000.0, 43000.0, 48250.0].indexed)
        DaySales(day: DateTime(2026, 12, 7 + i), count: 40 + i * 4, revenue: v, discount: 1120, byMethod: {'CASH': v * 0.6, 'CARD': v * 0.4}),
    ];
    lowStock = [InventoryBatch(id: 'x', itemId: 'i1', itemName: 'Fish bun', batchNumber: 'B01', stock: 3, purchasePrice: 1, salesPrice: 2)];
  }
  @override
  Future<void> load() async {}
}

/// Loads real fonts, because the test engine has none of its own. Finds them from the Flutter
/// install and the project's packages, so it works on any machine.
Future<void> fonts() async {
  ByteData bytes(String path) => ByteData.view(Uint8List.fromList(File(path).readAsBytesSync()).buffer);
  final flutter = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final material = '$flutter/bin/cache/artifacts/material_fonts';
  for (final family in ['Roboto', 'Segoe UI']) {
    await (FontLoader(family)..addFont(Future.value(bytes('$material/roboto-regular.ttf')))..addFont(Future.value(bytes('$material/roboto-bold.ttf')))).load();
  }
  // The package's own folder, from the list the tools keep of where every package lives.
  final config = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map;
  final entry = (config['packages'] as List).firstWhere((p) => p['name'] == 'lucide_icons_flutter');
  final root = Directory.fromUri(Uri.file(File('.dart_tool/package_config.json').absolute.path).resolve(entry['rootUri'] as String));
  await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(Future.value(bytes('${root.path}/assets/lucide.ttf')))).load();
  await (FontLoader('Inter')..addFont(Future.value(bytes('assets/fonts/Inter.ttf')))).load();
  await (FontLoader('MaterialIcons')..addFont(Future.value(bytes('$material/materialicons-regular.otf')))).load();
}

void main() {
  final api = ApiClient();
  final net = ConnectivityProvider()..isOnline = true;
  late Pos pos;
  late Biz biz;
  late AuthProvider auth;

  setUpAll(fonts);
  setUp(() {
    pos = Pos(api, net);
    pos.items = [
      for (final (i, n) in ['Ceylon tea 200g', 'Fish bun', 'Extra large family pack of cream crackers', 'Milk 1L', 'Sugar 1kg', 'Soap'].indexed)
        Item(id: 'i$i', name: n, category: i < 2 ? 'Food' : 'Grocery', basePrice: 120.0 + i * 1000.5),
    ];
    pos.stock = {'i0': 12, 'i1': 3, 'i2': 250};
    pos.addToCart(pos.items[0]);
    pos.addToCart(pos.items[0]);
    pos.addToCart(pos.items[2]);
    pos.setLineDiscount(pos.cartLines.first, const Discount(isPercent: true, value: 10));
    pos.setBillDiscount(const Discount(isPercent: false, value: 25));
    biz = Biz(api)..business = Business(id: 'b', name: 'Lanka Stores', address: '12 Main Street, Kandy', phone: '081 000 0000', receiptFooter: 'Thank you, come again');
    auth = AuthProvider(api, net)..currentUser = {'id': 'u', 'name': 'Owner', 'role': 'OWNER'};
  });

  Future<void> show(WidgetTester tester, Size size, Widget home) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: Offline()),
        ChangeNotifierProvider<PosProvider>.value(value: pos),
        ChangeNotifierProvider<BusinessProvider>.value(value: biz),
        ChangeNotifierProvider<LicenseProvider>(create: (_) => Lic(api)),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<ConnectivityProvider>.value(value: net),
        ChangeNotifierProvider<SyncService>(create: (_) => SyncService(api)),
        ChangeNotifierProvider<OrderHistoryProvider>(create: (_) => History(api, net)),
        ChangeNotifierProvider<InventoryProvider>(create: (_) => Inv(api, net)),
        ChangeNotifierProvider<DashboardProvider>(create: (_) => Dash(api)),
      ],
      child: MaterialApp(theme: AppTheme.light, debugShowCheckedModeBanner: false, home: home),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> shot(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));

  testWidgets('sales screen on a phone, with cart sheet and dialogs', (tester) async {
    await show(tester, const Size(390, 800), const HomeShell());
    await shot('home');
    await tester.tap(find.text('Sell'));
    await tester.pumpAndSettle();
    await shot('phone');
    await tester.tap(find.byTooltip('Cart'));
    await tester.pumpAndSettle();
    await shot('cart');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Discount'));
    await tester.pumpAndSettle();
    await shot('discount');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Charge '));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split: add another payment'));
    await tester.tap(find.text('Card'));
    await tester.pumpAndSettle();
    await shot('checkout');
  });

  testWidgets('sales screen on a small phone and a desktop', (tester) async {
    await show(tester, const Size(320, 640), const PosScreen());
    await shot('small');
    await show(tester, const Size(1280, 720), const PosScreen());
    await shot('desktop');
  });

  testWidgets('enter in the search box adds the matching item', (tester) async {
    await show(tester, const Size(1280, 720), const PosScreen());
    await tester.enterText(find.byType(TextField).first, 'milk');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(pos.cartLines.map((l) => l.item.name), contains('Milk 1L'));
  });

  testWidgets('a cashier over the limit is stopped before payment when offline', (tester) async {
    auth.currentUser = {'id': 'c', 'name': 'Cashier', 'role': 'CASHIER'};
    net.isOnline = false;
    addTearDown(() => net.isOnline = true);
    await show(tester, const Size(1280, 720), const PosScreen());
    expect(find.byTooltip('Add custom item'), findsNothing);
    await tester.tap(find.textContaining('Charge '));
    await tester.pumpAndSettle();
    expect(find.byType(CheckoutDialog), findsNothing);
    expect(find.textContaining('over your limit'), findsOneWidget);
  });

  testWidgets('receipt', (tester) async {
    await show(
      tester,
      const Size(390, 800),
      ReceiptScreen(
        sale: Sale(
          id: 'a1b2c3d4-0000', subtotal: 2337, discount: 25, total: 2312, paidAmount: 2500, balance: 188, createdAt: DateTime(2026, 12, 13, 10, 5), orderType: 'TAKEAWAY', cashierName: 'Owner',
          items: [SaleLineItem(name: 'Ceylon tea 200g', quantity: 2, unitPrice: 120, total: 216, discount: 24)],
          payments: [SalePayment(method: 'BANK_TRANSFER', amount: 500), SalePayment(method: 'CASH', amount: 2000)],
        ),
      ),
    );
    await shot('receipt');
  });

  testWidgets('phone tabs and the screens under More', (tester) async {
    await show(tester, const Size(390, 800), const HomeShell());
    for (final (tab, name) in [('Products', 'items'), ('Stock', 'inventory'), ('More', 'more')]) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      await shot(name);
    }
    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    await shot('history');
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    await shot('reports');
  });

  testWidgets('desktop sidebar pages', (tester) async {
    await show(tester, const Size(1280, 800), const HomeShell());
    await shot('d_dashboard');
    for (final (label, name) in [('Point of Sale', 'd_pos'), ('Products', 'd_products'), ('Inventory', 'd_inventory'), ('Transactions', 'd_history'), ('Reports', 'd_reports')]) {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
      await shot(name);
    }
    await tester.tap(find.text('Collapse menu'));
    await tester.pumpAndSettle();
    await show(tester, const Size(820, 700), const HomeShell());
    await shot('tablet');
  });

  testWidgets('a cashier starts on the till and sees no owner pages', (tester) async {
    auth.currentUser = {'id': 'c', 'name': 'Cashier', 'role': 'CASHIER'};
    await show(tester, const Size(1280, 800), const HomeShell());
    expect(find.byType(PosScreen), findsOneWidget);
    for (final hidden in ['Dashboard', 'Reports', 'Employees', 'Suppliers', 'Purchases']) {
      expect(find.text(hidden), findsNothing);
    }
  });

  testWidgets('log in and settings', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (_) async => null);
    await show(tester, const Size(390, 800), const LoginScreen());
    await shot('login');
    await show(tester, const Size(390, 800), const SettingsScreen());
    await shot('settings');
  });

  testWidgets('large text on a small phone does not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester, const Size(320, 640), const HomeShell());
    await tester.tap(find.text('Sell'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cart'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    for (final tab in ['Home', 'Products', 'Stock', 'More']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
    }
  });
}
