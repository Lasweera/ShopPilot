import 'package:shoppilot/core/license/license_provider.dart';
import 'lic.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/i18n.dart';
import 'package:shoppilot/core/i18n_si.dart';
import 'package:shoppilot/core/i18n_ta.dart';
import 'package:shoppilot/core/models/business.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/business/business_provider.dart';
import 'package:shoppilot/features/dashboard/dashboard_provider.dart';
import 'package:shoppilot/features/home/destinations.dart';
import 'package:shoppilot/features/home/home_shell.dart';
import 'package:shoppilot/features/inventory/inventory_provider.dart';
import 'package:shoppilot/features/orders/order_history_provider.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';
import 'package:shoppilot/features/pos/pos_screen.dart';
import 'package:shoppilot/features/settings/connections_screen.dart';
import 'package:shoppilot/features/settings/settings_screen.dart';
import 'package:shoppilot/features/voice/voice_button.dart';
import 'package:shoppilot/features/voice/voice_command.dart';
import 'screens_test.dart' show Pos, Biz, History, Inv, Offline, Dash, fonts, f2;

class Restoring extends Offline {
  String? sent;
  @override
  Future<dynamic> upload(String path, String json) async {
    sent = '$path $json';
    return {
      'products': 3,
      'sales': 2,
      'customers': 1,
      'staff': [
        {'name': 'Nimal', 'email': 'nimal@example.com', 'password': 'made-up-1'}
      ],
    };
  }
}

class Picker extends FileSelectorPlatform {
  @override
  Future<XFile?> openFile({List<XTypeGroup>? acceptedTypeGroups, String? initialDirectory, String? confirmButtonText}) async =>
      XFile.fromData(Uint8List.fromList(utf8.encode('{"version":1}')), name: 'copy.json');
}

void main() {
  final api = ApiClient();
  final net = ConnectivityProvider()..isOnline = true;
  late Pos pos;
  late Biz biz;
  late AuthProvider auth;

  setUpAll(() async {

    // The test engine has no system fonts to fall back on, so draw everything
    // with the Windows font that has Sinhala and Tamil.
    await (FontLoader('Inter')..addFont(f2('C:/Windows/Fonts/Nirmala.ttc'))).load();
    await fonts();
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (_) async => null);
  });
  setUp(() {
    appLanguage.value = 'en';
    pos = Pos(api, net);
    pos.items = [
      for (final (i, n) in ['Ceylon tea 200g', 'Fish bun', 'Milk 1L'].indexed) Item(id: 'i$i', name: n, category: 'Food', basePrice: 120.0 + i * 100),
    ];
    pos.stock = {'i0': 12, 'i1': 3, 'i2': 250};
    pos.addToCart(pos.items[0]);
    biz = Biz(api)..business = Business(id: 'b', name: 'Lanka Stores');
    auth = AuthProvider(api, net)..currentUser = {'id': 'u', 'name': 'Owner', 'role': 'OWNER'};
  });
  tearDown(() => appLanguage.value = 'en');

  Future<void> show(WidgetTester tester, Size size, Widget home, {ApiClient? client}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: client ?? Offline()),
        ChangeNotifierProvider<PosProvider>.value(value: pos),
        ChangeNotifierProvider<BusinessProvider>.value(value: biz),
        ChangeNotifierProvider<LicenseProvider>(create: (_) => Lic(api)),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<ConnectivityProvider>.value(value: net),
        ChangeNotifierProvider<SyncService>(create: (_) => SyncService(api)),
        ChangeNotifierProvider<OrderHistoryProvider>(create: (_) => History(api, net)),
        ChangeNotifierProvider<InventoryProvider>(create: (_) => Inv(api, net)),
        ChangeNotifierProvider<DashboardProvider>(create: (_) => Dash(api)),
      ],
      child: MaterialApp(theme: AppTheme.light, debugShowCheckedModeBanner: false, home: home),
    ));
    await tester.pumpAndSettle();
  }

  test('every translation keeps the same blanks as the English', () {
    final blank = RegExp(r'\{\d\}');
    for (final table in [sinhala, tamil]) {
      for (final e in table.entries) {
        final wanted = blank.allMatches(e.key).map((m) => m[0]).toSet();
        final has = blank.allMatches(e.value).map((m) => m[0]).toSet();
        expect(wanted.containsAll(has), isTrue, reason: '${e.key} -> ${e.value}');
        expect(e.value.trim(), isNotEmpty, reason: e.key);
      }
    }
    expect(sinhala.keys, tamil.keys);
  });

  test('text follows the language, except where only English can be written', () {
    expect(tr('Cancel'), 'Cancel');
    appLanguage.value = 'ta';
    expect(tr('Cancel'), tamil['Cancel']);
    expect(tr('Added {0}', ['Tea']), contains('Tea'));
    expect(tr('Words nobody translated'), 'Words nobody translated');
    expect(inEnglish(() => tr('Cancel')), 'Cancel');
    expect(tr('Cancel'), tamil['Cancel']);
  });

  test('spoken words are turned into the right action', () {
    VoiceCommand say(String words, [String role = 'OWNER']) => parseCommand(words, role);
    expect((say('Open reports') as OpenPlace).place, Destination.reports);
    expect((say('new sale') as OpenPlace).place, Destination.pos);
    expect((say('search for milk') as FindProduct).words, 'milk');
    expect((say('add Fish bun.') as FindProduct).words, 'fish bun');
    expect((say('Ceylon tea') as FindProduct).words, 'ceylon tea');
    expect(say('what did we sell yesterday?'), isA<AskQuestion>());
    // A cashier cannot reach the owner's pages or questions by voice.
    expect(say('open reports', 'CASHIER'), isA<FindProduct>());
    expect(say('what did we sell yesterday', 'CASHIER'), isA<FindProduct>());
    appLanguage.value = 'ta';
    final names = {tr('Products'): Destination.products};
    expect((parseCommand('${tr('Products')} திற', 'OWNER', names: names) as OpenPlace).place, Destination.products);
    expect((parseCommand('milk சேர்', 'OWNER') as FindProduct).words, 'milk');
  });

  testWidgets('a spoken product is added only after a yes', (tester) async {
    await show(tester, const Size(390, 800), Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => runVoiceCommand(context, 'add fish bun'), child: const Text('go')))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fish bun'));
    await tester.pumpAndSettle();
    expect(pos.cartLines, hasLength(1));
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(pos.cartLines, hasLength(1));
    await tester.tap(find.text('Fish bun'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(pos.cartLines.map((l) => l.item.name), contains('Fish bun'));
    goTo.value = null;
  });

  testWidgets('a backup is restored after confirming, and new passwords are shown', (tester) async {
    FileSelectorPlatform.instance = Picker();
    final client = Restoring();
    await show(tester, const Size(390, 1600), const ConnectionsScreen(), client: client);
    await tester.tap(find.text('Restore from a copy'));
    await tester.pumpAndSettle();
    expect(client.sent, isNull);
    await tester.tap(find.widgetWithText(TextButton, 'Restore').last);
    await tester.pumpAndSettle();
    expect(client.sent, '/business/restore {"version":1}');
    expect(find.textContaining('made-up-1'), findsOneWidget);
  });

  testWidgets('choosing a language redraws the screen', (tester) async {
    await show(tester, const Size(390, 1200), const SettingsScreen());
    await tester.tap(find.text('සිංහල'));
    await tester.pumpAndSettle();
    expect(appLanguage.value, 'si');
  });

  for (final code in ['si', 'ta']) {
    testWidgets('screens in $code', (tester) async {
      appLanguage.value = code;
      Future<void> shot(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/${code}_$name.png'));
      await show(tester, const Size(360, 740), const HomeShell());
      await shot('home');
      await tester.tap(find.text(tr('Point of Sale') == 'Point of Sale' ? 'Sell' : tr('Sell')).last);
      await tester.pumpAndSettle();
      await shot('pos');
      await tester.tap(find.byTooltip(tr('Cart')));
      await tester.pumpAndSettle();
      await shot('cart');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await show(tester, const Size(360, 900), const SettingsScreen());
      await shot('settings');
      await show(tester, const Size(1280, 720), const PosScreen());
      await shot('desktop');
      await show(tester, const Size(360, 740), const HomeShell());
      for (final tab in ['Stock', 'Products', 'More']) {
        await tester.tap(find.text(tr(tab)).last);
        await tester.pumpAndSettle();
        await shot(tab);
      }
    });
  }
}
