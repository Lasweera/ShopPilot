import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/offline_shift.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/business/business_provider.dart';
import 'package:shoppilot/features/shifts/shift_screen.dart';

class DownApi extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => throw const SocketException('no network');

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async => throw const SocketException('no network');

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
}

/// The device database does real I/O, which a widget test only lets finish if time is given in turn.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('shs')).path);
  });

  testWidgets('with no connection a shift can be opened, used and closed, and is sent later', (tester) async {
    await tester.runAsync(() async {
      await LocalDatabase.clearAll();
      await OfflineShift.remember(null, past: []);
    });
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DownApi();
    final net = ConnectivityProvider()..isOnline = false;
    final auth = AuthProvider(api, net)..currentUser = {'id': 'u', 'name': 'Cash', 'role': 'CASHIER'};
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<ConnectivityProvider>.value(value: net),
        ChangeNotifierProvider<SyncService>(create: (_) => SyncService(api)),
        ChangeNotifierProvider<BusinessProvider>(create: (_) => BusinessProvider(api)),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const ShiftScreen()),
    ));
    await settle(tester);

    expect(find.text('No shift open'), findsOneWidget);
    expect(find.textContaining('Offline: these figures'), findsOneWidget);

    // Open it with a float of 50.
    await tester.tap(find.widgetWithText(ElevatedButton, 'Open shift'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Opening cash'), '50');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Open shift').last);
    await settle(tester);
    expect(find.text('Cash that should be in the drawer'), findsOneWidget);
    expect(find.text('50.00'), findsWidgets);

    // Take 10 out of the drawer.
    await tester.tap(find.text('Cash in or out'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '10');
    await tester.enterText(find.widgetWithText(TextFormField, 'Reason'), 'Milk');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await settle(tester);
    expect(find.text('40.00'), findsWidgets);

    // Close with exactly what was expected: no reason is asked for.
    await tester.ensureVisible(find.text('Close shift'));
    await tester.tap(find.text('Close shift'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Cash counted'), '40');
    await settle(tester);
    expect(find.text('Why is it over or short?'), findsNothing);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Close shift').last);
    await settle(tester);
    expect(find.text('Shift closed on this device'), findsOneWidget);

    final queued = (await tester.runAsync(() => LocalDatabase.readOutbox(status: 'pending')))!;
    final paths = [for (final q in queued) (jsonDecode(q['payload'] as String) as Map)['path']];
    expect(paths, ['/shifts/open', '/shifts/cash', '/shifts/close']);
    final close = (jsonDecode(queued.last['payload'] as String) as Map)['body'] as Map;
    expect([close['countedCash'], close['clientRef'] != null], [40.0, true]);
  });
}
