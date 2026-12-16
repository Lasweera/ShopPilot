import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/pdf.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/reports/report_data.dart';
import 'package:shoppilot/features/reports/reports_screen.dart';

final analysis = <String, dynamic>{
  'overview': {'sales': 64, 'total': 48250, 'average': 753.9, 'discounts': 1120, 'refunds': 250, 'previous': {'count': 50, 'total': 40000}},
  'profit': {'revenue': 45000, 'cost': 30000, 'grossProfit': 15000, 'margin': 33.33, 'expenses': 5000, 'netProfit': 10000, 'uncosted': 100},
  'products': [{'name': 'Basmati rice premium long grain 5kg bag', 'category': 'Grocery', 'quantity': 12.5, 'revenue': 12000, 'cost': 9000, 'margin': 3000}],
  'categories': [{'name': 'Grocery', 'quantity': 12.5, 'revenue': 12000, 'margin': 3000}],
  'tax': [{'rate': 10, 'taxable': 270, 'tax': 27}],
  'cash': {'sales': 196, 'customerPayments': 0, 'paidIn': 0, 'refunds': 99, 'expenses': 30, 'supplierPayments': 0, 'paidOut': 0},
  'methods': {'CASH': 31000, 'CARD': 100},
  'staff': [{'name': 'Nimal', 'sales': 3, 'total': 900, 'discounts': 10, 'refunds': 0}],
  'shifts': [{'name': 'Nimal', 'openedAt': '2026-12-13T02:00:00Z', 'closedAt': null, 'expected': null, 'counted': null}],
  'customers': [{'name': 'Amara', 'total': 396}],
  'suppliers': [{'name': 'Mills', 'count': 2, 'total': 1200}],
  'bought': [{'name': 'Tea', 'quantity': 20, 'cost': 1200}],
  'days': [{'date': '2026-12-13', 'count': 1, 'total': 396}],
  'hours': [{'hour': 9, 'count': 1, 'total': 396}],
  'stockMovements': [{'type': 'SALE', 'count': 2, 'quantity': -5}],
  'branches': [{'name': 'Main shop', 'count': 1, 'total': 396}],
};
const extra = {'receivable': [{'name': 'Amara', 'balance': 200}], 'payable': [{'name': 'Mills', 'balance': 1200}], 'receivableTotal': 200, 'payableTotal': 1200};

class Api extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => switch (path) {
        '/reports/analysis' => analysis,
        '/reports/balances' => extra,
        '/reports/valuation' => {'cost': 750, 'retail': 1250, 'items': []},
        '/reports/low-stock' => [{'itemId': 'i', 'item': {'name': 'Tea'}, 'stock': 2, 'minStock': 10}],
        _ => [],
      };
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });

  test('every report has something in it and exports to a sound PDF', () {
    for (final key in reportNames.keys) {
      final r = buildReport(key, analysis, key == 'balances' ? extra : {'value': {'cost': 1}, 'low': [{'item': {'name': 'x'}, 'stock': 1, 'minStock': 2}]});
      expect(r.sheet, isNotEmpty, reason: key);
      for (final row in r.rows) {
        expect(row.length, r.header.length, reason: key);
      }
    }
    final many = [for (var i = 0; i < 130; i++) ['Item $i (large) \\ රු', '${i * 10}.00']];
    final bytes = tablePdf('Products report', ['All time'], ['Product', 'Sales'], many);
    final text = String.fromCharCodes(bytes);
    expect(text, startsWith('%PDF-1.4'));
    expect(text, contains('/Count 3'));
    final xref = int.parse(text.split('startxref\n')[1].split('\n').first);
    expect(text.substring(xref, xref + 4), 'xref');
    File('test/shots/report.pdf').writeAsBytesSync(bytes);
  });

  for (final width in [320.0, 1100.0]) {
    testWidgets('each report fits at $width wide', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = Api();
      final net = ConnectivityProvider();
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider.value(value: net),
          ChangeNotifierProvider(create: (_) => SyncService(api)),
          ChangeNotifierProvider(create: (_) => AuthProvider(api, net)..currentUser = {'name': 'Owner', 'role': 'OWNER'}),
        ],
        child: MaterialApp(theme: AppTheme.light, builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!), home: const ReportsScreen()),
      ));
      await tester.pumpAndSettle();
      Future<void> pick(String name) async {
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        final menu = find.byType(Scrollable).last;
        tester.state<ScrollableState>(menu).position.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text(name).hitTestable(), 60, scrollable: menu);
        final option = find.text(name).last;
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
      }

      for (final name in reportNames.values) {
        await pick(name);
        expect(tester.takeException(), isNull, reason: name);
      }
      await pick('Profit');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/report_${width.toInt()}.png'));
    });
  }
}
