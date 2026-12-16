import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts, Biz;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/sale.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/business/business_provider.dart';
import 'package:shoppilot/features/orders/receipt_screen.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });
  testWidgets('receipt with a return button on a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient();
    final auth = AuthProvider(api, ConnectivityProvider())..currentUser = {'role': 'OWNER'};
    final sale = Sale(id: 'abc-1', orderId: 'o', subtotal: 10, discount: 0, total: 10, paidAmount: 10, balance: 0, createdAt: DateTime(2026, 12, 13), orderType: 'DINE_IN', items: [], payments: []);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<BusinessProvider>(create: (_) => Biz(api)),
      ],
      child: MaterialApp(theme: AppTheme.light, debugShowCheckedModeBanner: false, home: ReceiptScreen(sale: sale)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Return'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/receipt_return.png'));
  });

  testWidgets('a gift receipt shows items but no prices or payments', (tester) async {
    final api = ApiClient();
    final auth = AuthProvider(api, ConnectivityProvider())..currentUser = {'role': 'OWNER'};
    final sale = Sale(id: 'abc-1', orderId: 'o', subtotal: 10, discount: 0, total: 10, paidAmount: 10, balance: 0, createdAt: DateTime(2026, 12, 13), orderType: 'DINE_IN', items: [], payments: []);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<BusinessProvider>(create: (_) => Biz(api)),
      ],
      child: MaterialApp(theme: AppTheme.light, debugShowCheckedModeBanner: false, home: ReceiptScreen(sale: sale, gift: true)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Gift receipt'), findsOneWidget);
    expect(find.text('Subtotal'), findsNothing);
    expect(find.text('Total'), findsNothing);
    expect(find.text('Return'), findsNothing);
  });
}
