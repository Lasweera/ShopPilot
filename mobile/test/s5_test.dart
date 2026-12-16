import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/barcode.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/printer.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/items/labels_screen.dart';
import 'package:shoppilot/features/settings/branches_screen.dart';
import 'package:shoppilot/features/settings/connections_screen.dart';
import 'package:shoppilot/features/stock/transfers_screen.dart';

const long = 'Basmati rice premium long grain 5kg bag';

class Api extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => switch (path) {
        '/branches' => {'current': '', 'branches': [{'id': '', 'name': 'Main shop', 'address': null}, {'id': 'k', 'name': 'Kandy city centre branch', 'address': '12 Temple Road'}]},
        '/devices' => [{'id': 'a', 'name': 'Windows FRONT-TILL', 'branchId': '', 'lastUser': 'Owner', 'lastSeenAt': '2026-12-13T02:00:00Z', 'revokedAt': null, 'current': true}, {'id': 'b', 'name': 'Android', 'branchId': 'k', 'lastUser': null, 'lastSeenAt': '2026-12-01T02:00:00Z', 'revokedAt': '2026-12-02T00:00:00Z', 'current': false}],
        '/transfers' => [{'id': 't', 'from': 'Main shop', 'to': 'Kandy city centre branch', 'status': 'SENT', 'sentBy': 'Owner', 'receivedBy': null, 'canReceive': true, 'canCancel': false, 'lines': [{'id': 'l', 'itemName': long, 'quantity': 3, 'received': null}]}],
        '/transfers/suggestions' => [{'itemId': 'i', 'itemName': long, 'fromId': '', 'from': 'Main shop', 'toId': 'k', 'to': 'Kandy', 'quantity': 4, 'reason': 'Kandy has 0 and sold 12 in 30 days; Main shop has 40 and sold 3'}],
        '/api-keys' => [{'id': 'k', 'name': 'Accounts package', 'prefix': 'xp_abcd', 'lastUsedAt': null}],
        _ => [],
      };
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });

  test('barcodes, labels and printer bytes', () {
    final bars = code128('479000123')!;
    // 9 characters, start, check and stop
    expect(bars.length, 11 * 6 + 7);
    expect(bars.fold<int>(0, (a, b) => a + b), 11 * 11 + 13);
    expect(code128('තේ'), isNull);
    // "A" is symbol 33: check digit (104 + 33) % 103 = 34
    expect(code128('A')!.sublist(12, 18).join(), '131123');
    final sheet = labelsPdf([for (var i = 0; i < 30; i++) const Label('Ceylon tea 200g', code: '479000123', price: 'Rs 450.00')]);
    expect(String.fromCharCodes(sheet), contains('/Count 2'));
    File('test/shots/labels.pdf').writeAsBytesSync(sheet);
    final bytes = escpos('A' * 40, columns: 32, drawer: true);
    expect(bytes.sublist(0, 7), [0x1B, 0x40, 0x1B, 0x70, 0x00, 0x19, 0xFA]);
    expect(bytes.where((b) => b == 10).length, 5);
  });

  test('the printer gets exactly what was sent', () async {
    final server = await ServerSocket.bind('127.0.0.1', 0);
    final got = server.first.then((s) => s.fold<List<int>>([], (a, b) => a..addAll(b)));
    await sendToPrinter(PrinterSettings(address: '127.0.0.1:${server.port}'), [1, 2, 3]);
    expect(await got, [1, 2, 3]);
    await server.close();
  });

  final screens = <String, Widget Function()>{
    'branches': () => const BranchesScreen(),
    'transfers': () => const TransfersScreen(),
    'connections': () => const ConnectionsScreen(),
    'labels': () => LabelsScreen(items: [Item.fromJson({'id': 'i', 'name': long, 'basePrice': 450, 'barcode': '479000123'})], currency: 'Rs'),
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
      // the forms open and fit too
      final open = {'branches': find.text('Windows FRONT-TILL (this one)'), 'transfers': find.text('Receive'), 'labels': find.byTooltip('More')}[key];
      if (open != null) {
        await tester.ensureVisible(open);
        await tester.tap(open);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
