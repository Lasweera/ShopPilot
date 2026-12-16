import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/business/business_provider.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/features/reports/reports_screen.dart';

class Offline extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => throw const SocketException('down');
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = await Directory.systemTemp.createTemp('offrep');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  testWidgets('with no connection a report says so instead of failing', (tester) async {
    final api = Offline();
    await tester.pumpWidget(MultiProvider(providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider(create: (_) => ConnectivityProvider()),
      ChangeNotifierProvider(create: (_) => SyncService(api)),
      ChangeNotifierProvider(create: (_) => AuthProvider(api, ConnectivityProvider())..currentUser = {'role': 'OWNER'}),
      ChangeNotifierProvider(create: (_) => BusinessProvider(api)),
    ], child: MaterialApp(theme: AppTheme.light, home: const ReportsScreen())));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('has not been opened on this device before'), findsOneWidget);
    expect(find.textContaining('waiting to sync'), findsOneWidget);
  });
}
