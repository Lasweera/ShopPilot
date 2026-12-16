import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/dashboard/setup_card.dart';
import 'package:shoppilot/features/insights/insight_pages.dart';
import 'package:shoppilot/features/insights/insights_screen.dart';

const long = 'Basmati rice premium long grain 5kg bag';
final now = DateTime.now().toIso8601String();
final day = {'sales': 64, 'total': 148250.5, 'grossProfit': 45120, 'margin': 30, 'expenses': 5000, 'refunds': 250, 'best': long};

class Api extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => switch (path) {
        '/insights/briefing' => {'today': day, 'yesterday': day, 'reorder': [long, 'Tea'], 'reorderCount': 2, 'expiring': 1, 'unusual': ['40% discount on INV000012']},
        '/insights/health' => [
            {'name': 'Stock availability', 'status': 'act', 'reason': '9 product(s) need ordering.', 'check': 'Open the reorder list.'},
            {'name': 'Sales trend', 'status': 'unknown', 'reason': 'Not enough history.', 'check': 'Look again next month.'},
          ],
        '/insights/reorder' => [{'itemId': 'i', 'itemName': long, 'unit': 'pc', 'stock': 4, 'onOrder': 2, 'sold30': 36, 'perDay': 1.2, 'leadDays': 7, 'leadKnown': false, 'safety': 5, 'suggested': 24, 'supplierName': 'Ceylon Wholesale Distributors (Private) Limited'}],
        '/insights/slow' => {'days': 60, 'value': 6000, 'items': [{'itemId': 'i', 'itemName': long, 'stock': 50, 'sold': 0, 'value': 6000, 'dead': true}]},
        '/insights/expiry' => [{'itemName': long, 'batchNumber': '20261213', 'expireDate': now, 'stock': 50, 'atRisk': 48, 'value': 5760, 'daysLeft': 3}],
        '/insights/alerts' => [{'type': 'CASH', 'severity': 'high', 'title': 'Drawer short by 600.00', 'detail': "Nimal's shift", 'at': now}],
        '/insights/day-close' => {'checks': [{'label': 'Cash shifts closed', 'done': false, 'detail': 'Still open: Nimal'}], 'summary': {'sales': 3, 'total': 1800, 'grossProfit': 300, 'expenses': 30, 'refunds': 0, 'methods': {'CASH': 1000, 'BANK_TRANSFER': 800}}},
        '/insights/items/i/trail' => {'days': 30, 'totals': {'PURCHASE_RETURN': -2, 'SALE': -36}, 'movements': [{'type': 'PURCHASE_RETURN', 'quantity': -2, 'batchNumber': '20261213', 'reason': 'Damaged in delivery and returned to the supplier', 'userName': 'Owner', 'createdAt': now}]},
        '/insights/setup' => [{'key': 'details', 'label': 'Add your address and phone for receipts', 'done': false}, {'key': 'money', 'label': 'Set your currency and tax', 'done': true}],
        _ => [],
      };

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async => {
        'answer': '$long had the highest gross profit.',
        'period': 'last month',
        'definition': 'Gross profit: sales before tax, after discounts, less what those units cost.',
        'figures': [{'label': long, 'value': '45120.00'}],
        'source': 'ai',
      };
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });

  final screens = <String, Widget Function()>{
    'assistant': () => const InsightsScreen(),
    'reorder': () => const ReorderPage(),
    'slow': () => const SlowStockPage(),
    'expiry': () => const ExpiryPage(),
    'alerts': () => const AlertsPage(),
    'close': () => const DayClosePage(),
    'trail': () => const TrailPage(itemId: 'i', name: long),
    'setup': () => Scaffold(body: ListView(children: [SetupCard(open: (_) {})])),
  };
  for (final MapEntry(:key, :value) in screens.entries) {
    testWidgets('$key fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = Api();
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider(create: (_) => ConnectivityProvider()),
          ChangeNotifierProvider(create: (_) => SyncService(api)),
          ChangeNotifierProvider(create: (_) => AuthProvider(api, ConnectivityProvider())..currentUser = {'name': 'Owner', 'role': 'OWNER'}),
        ],
        child: MaterialApp(theme: AppTheme.light, builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!), home: value()),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$key.png'));
      // scroll to the end, so nothing further down is broken either
      for (var i = 0; i < 6; i++) {
        final list = find.byType(Scrollable);
        if (list.evaluate().isEmpty) break;
        await tester.drag(list.first, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      if (key == 'assistant') {
        for (var i = 0; i < 8; i++) {
          await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byType(ActionChip).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/answer.png'));
      }
    });
  }
}
