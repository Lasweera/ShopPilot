import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/returns_cache.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/business/business_provider.dart';
import 'package:shoppilot/features/dashboard/dashboard_provider.dart';
import 'package:shoppilot/features/inventory/inventory_provider.dart';
import 'package:shoppilot/features/orders/order_history_provider.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';
import 'package:shoppilot/features/returns/return_screen.dart';
import 'screens_test.dart' show Inv;

class DownApi extends ApiClient {
  final tried = <String>[];

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    tried.add(path);
    throw const SocketException('no network');
  }

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    tried.add(path);
    throw const SocketException('no network');
  }

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
}

Map<String, dynamic> _sale() => {
      'orderId': 'o1', 'total': 300, 'refunded': 0, 'onAccount': 0, 'hasCustomer': false, 'invoiceNumber': 'A-000001', 'createdAt': '2026-12-15T10:00:00Z', 'itemCount': 1, 'customerName': null, 'words': 'Tea',
      'lines': [{'orderItemId': 'l1', 'name': 'Tea', 'quantity': 3, 'returned': 0, 'refundableAmount': 300, 'stocked': true}],
      'returns': [],
    };

/// The device database does real I/O, which a widget test only lets finish if time is given in turn.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late DownApi api;
  late ConnectivityProvider net;
  late AuthProvider auth;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('ret')).path);
  });

  setUp(() {
    api = DownApi();
    net = ConnectivityProvider()..isOnline = false;
    auth = AuthProvider(api, net)..currentUser = {'id': 'u', 'name': 'Owner', 'role': 'OWNER'};
  });

  Future<void> show(WidgetTester tester, {List<Map<String, dynamic>>? saved}) async {
    await tester.runAsync(() async {
      await LocalDatabase.clearAll();
      await LocalDatabase.setCache('recent_returnables', jsonEncode(saved ?? [_sale()]));
    });
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<ConnectivityProvider>.value(value: net),
        ChangeNotifierProvider<SyncService>(create: (_) => SyncService(api)),
        ChangeNotifierProvider<BusinessProvider>(create: (_) => BusinessProvider(api)),
        ChangeNotifierProvider<PosProvider>(create: (_) => PosProvider(api, net)),
        ChangeNotifierProvider<InventoryProvider>(create: (_) => Inv(api, net)),
        ChangeNotifierProvider<OrderHistoryProvider>(create: (_) => OrderHistoryProvider(api, net)),
        ChangeNotifierProvider<DashboardProvider>(create: (_) => DashboardProvider(api)),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const ReturnScreen(orderId: 'o1')),
    ));
    await settle(tester);
  }

  testWidgets('with no connection a saved sale can be returned, and the return is queued', (tester) async {
    await show(tester);
    expect(api.tried.where((p) => p.startsWith('/returns/order')), isEmpty, reason: 'it must not wait for the server');
    expect(find.text('Choose what came back'), findsOneWidget);
    await tester.tap(find.byTooltip('Return one more Tea'));
    await tester.pump();
    expect(find.text('Refund 100.00 (sent when online)'), findsOneWidget);
    await tester.tap(find.text('Refund 100.00 (sent when online)'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Refund'));
    await settle(tester);

    final queued = (await tester.runAsync(() => LocalDatabase.readOutbox(status: 'pending')))!;
    expect(queued, hasLength(1));
    final payload = jsonDecode(queued.single['payload'] as String) as Map;
    expect(payload['path'], '/returns');
    expect(payload['body']['orderId'], 'o1');
    expect(payload['body']['refundMethod'], 'CASH');
    expect(payload['body']['lines'], [{'orderItemId': 'l1', 'quantity': 1, 'restock': true}]);
    // What came back can't be taken back twice before it is sent.
    final saved = (await tester.runAsync(() => ReturnsCache.find('o1')))!;
    expect([saved['refunded'], saved['lines'][0]['returned']], [100, 1]);
  });

  testWidgets('a cashier who needs approval for refunds is told to connect', (tester) async {
    auth.currentUser = {'id': 'c', 'name': 'Cash', 'role': 'CASHIER'};
    await show(tester);
    await tester.tap(find.byTooltip('Return one more Tea'));
    await tester.pump();
    await tester.tap(find.text('Refund 100.00 (sent when online)'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Refund'));
    await settle(tester);
    expect(find.textContaining('needs a manager'), findsOneWidget);
    expect(await tester.runAsync(() => LocalDatabase.readOutbox()), isEmpty);
  });

  testWidgets('a sale that was never saved on the device says so', (tester) async {
    await show(tester, saved: []);
    expect(find.textContaining('not saved on this device'), findsOneWidget);
  });
}
