import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'money_test.dart' show FakeApi;
import 'package:xpertpos/core/api/api_client.dart';
import 'package:xpertpos/core/csv.dart';
import 'package:xpertpos/core/models/item.dart';
import 'package:xpertpos/core/models/tax.dart';
import 'package:xpertpos/core/offline/connectivity_provider.dart';
import 'package:xpertpos/core/theme/app_theme.dart';
import 'package:xpertpos/features/auth/auth_provider.dart';
import 'package:xpertpos/features/business/business_provider.dart';
import 'package:xpertpos/features/items/product_form.dart';
import 'package:xpertpos/features/items/product_tools.dart';
import 'package:xpertpos/features/pos/pos_provider.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });

  test('tax matches the server', () {
    // The same bill as the server test.
    const pricing = Pricing(taxRate: 10, inclusive: false, rounding: 0.5);
    final bill = priceBill([(total: 250, taxRate: 10), (total: 20, taxRate: 0)], 27, pricing);
    expect([bill.tax, bill.total, bill.rounding], [22.5, 265.5, 0.0]);
    final included = priceBill([(total: 110, taxRate: 10)], 0, const Pricing(taxRate: 10));
    expect([included.tax, included.total], [10.0, 110.0]);
  });

  test('pasted spreadsheet rows', () {
    final rows = readImport('Name\tPrice\tStock\n"Tea, black"\t1,200\t3\n\n');
    expect(rows, [
      {'name': 'Tea, black', 'basePrice': 1200.0, 'stock': 3.0}
    ]);
    expect(() => readImport('Price\n1'), throwsFormatException);
    expect(() => readImport('Name,Price\nx,abc'), throwsFormatException);
    expect(toCsv([
      ['a,b', '=1+1', -5]
    ]), '"a,b",\'=1+1,-5');
  });

  testWidgets('product form on a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final net = ConnectivityProvider();
    final api = FakeApi();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider(create: (_) => AuthProvider(api, net)..currentUser = {'role': 'OWNER'}),
        ChangeNotifierProvider(create: (_) => BusinessProvider(api)),
        ChangeNotifierProvider(create: (_) => PosProvider(api, net)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.4)), child: child!),
        home: ProductForm(item: Item(id: '1', name: 'Basmati rice', basePrice: 450, unit: 'kg', category: 'Grocery')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/product_form.png'));
  });
}
