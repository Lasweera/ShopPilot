import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/business/business_provider.dart';
import 'package:shoppilot/features/sync/sync_problem.dart';
import 'package:shoppilot/features/sync/sync_status_screen.dart';

class Api extends ApiClient {
  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  test('a refusal is explained in plain words, and says whether trying again can help', () {
    final stock = explainSyncError('Not enough Tea (short by 2)');
    expect(stock.what, contains('not enough stock'));
    expect(stock.retryHelps, isTrue);
    expect(explainSyncError('This licence is suspended').retryHelps, isFalse);
    expect(explainSyncError('Uses a new item or supplier that has not synced. Sync that first, then retry.').advice, contains('waiting items first'));
    expect(explainSyncError('Something odd').what, 'Something odd');
    expect(explainSyncError(null).what, 'The server did not accept this.');
  });

  test('queued changes are named, customers included', () {
    expect(describeQueued('CREATE_CUSTOMER', {'name': 'Nimal'}), 'New customer: Nimal');
    expect(describeQueued('CREATE_SALE', {}), 'Sale');
    expect(describeQueued('API_CALL', {'summary': 'Expense'}), 'Expense');
  });

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('syp')).path);
  });

  testWidgets('refused changes sit under "Needs your attention", with details and a discard', (tester) async {
    await tester.runAsync(() async {
      await LocalDatabase.clearAll();
      await LocalDatabase.enqueue(id: 'local-1', type: 'CREATE_SALE', payload: {'order': {}, 'checkout': {}});
      await LocalDatabase.saveLocalSale(id: 'local-1', outboxId: 'local-1', payload: {
        'id': 'local-1', 'total': 300, 'customerName': 'Kamala',
        'items': [{'name': 'Tea', 'quantity': 3, 'unitPrice': 100, 'total': 300, 'discount': 0}],
      });
      await LocalDatabase.markOutboxFailed('local-1', 'Not enough Tea (short by 2)');
      await LocalDatabase.enqueue(id: 'c1', type: 'CREATE_CUSTOMER', payload: {'name': 'Nimal'});
    });
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = Api();
    final net = ConnectivityProvider()..isOnline = false;
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: AuthProvider(api, net)..currentUser = {'id': 'u', 'name': 'Owner', 'role': 'OWNER'}),
        ChangeNotifierProvider<ConnectivityProvider>.value(value: net),
        ChangeNotifierProvider<SyncService>(create: (_) => SyncService(api)),
        ChangeNotifierProvider<BusinessProvider>(create: (_) => BusinessProvider(api)),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const SyncStatusScreen()),
    ));
    await settle(tester);

    expect(find.text('Needs your attention (1)'), findsOneWidget);
    expect(find.text('Waiting to send (1)'), findsOneWidget);
    expect(find.text('New customer: Nimal'), findsOneWidget);
    expect(find.textContaining('not enough stock'), findsOneWidget);

    await tester.tap(find.text('Sale'));
    await settle(tester);
    expect(find.text('3 × Tea'), findsOneWidget);
    expect(find.text('What you can do'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Discard'));
    await settle(tester);
    expect(find.text('Needs your attention (1)'), findsNothing);
    final left = await tester.runAsync(() => LocalDatabase.readOutbox());
    expect(left!.map((r) => r['id']), ['c1']);
  });
}
