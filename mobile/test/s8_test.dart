import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/printer.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/core/windows_printer.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/features/settings/connections_screen.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });

  test('Windows lists printers and refuses one that does not exist', () {
    final names = windowsPrinters();
    printOnFailure('$names');
    expect(names, isNotEmpty);
    expect(() => printRawOnWindows('No such printer 7f3a', [27, 64]), throwsA(isA<PrinterException>()));
    expect(printerError(const PrinterException('x')), 'x');
    expect(printerError(PlatformException(code: 'printer', message: 'Turn Bluetooth on.')), 'Turn Bluetooth on.');
  });

  testWidgets('choosing an installed printer fits a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (_) async => null);
    final api = ApiClient();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider(create: (_) => AuthProvider(api, ConnectivityProvider())..currentUser = {'role': 'CASHIER'}),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const ConnectionsScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Installed printer'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/printers.png'));
  });
}
