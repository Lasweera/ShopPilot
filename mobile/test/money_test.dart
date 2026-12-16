import 'package:shoppilot/features/business/business_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/customers/customer_screen.dart';
import 'package:shoppilot/features/customers/customers_screen.dart';
import 'package:shoppilot/features/expenses/expenses_screen.dart';
import 'package:shoppilot/features/home/destinations.dart';
import 'package:shoppilot/features/pos/checkout_dialog.dart';
import 'package:shoppilot/features/shifts/shift_screen.dart';

final _now = DateTime.now().toUtc().toIso8601String();

class FakeApi extends ApiClient {
  final posts = <(String, Map<String, dynamic>)>[];
  bool shiftOpen = true;

  Map<String, dynamic> get kamal => {'id': 'c1', 'name': 'Kamal Silva', 'phone': '077 000 0001', 'balance': 8400, 'saleCount': 12};

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b'};

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => switch (path) {
        '/customers' => [kamal, {'id': 'c2', 'name': 'Amara Stores', 'balance': 0, 'saleCount': 1}],
        '/customers/c1' => {
            ...kamal,
            'statement': [
              {'type': 'PAYMENT', 'date': _now, 'orderId': null, 'amount': 1000, 'change': -1000, 'balance': 8400},
              {'type': 'SALE', 'date': _now, 'orderId': 'o1', 'amount': 9400, 'change': 9400, 'balance': 9400},
              {'type': 'SALE', 'date': _now, 'orderId': 'o0', 'amount': 250, 'change': 0, 'balance': 0},
            ],
          },
        '/shifts/current' => {
            'shift': shiftOpen
                ? {'openedAt': _now, 'openingCash': 5000, 'cashSales': 31000, 'creditPayments': 1000, 'cashIn': 0, 'cashOut': 500, 'cashRefunds': 250, 'expenses': 0, 'expectedCash': 36250, 'movements': [
                    {'type': 'OUT', 'amount': 500, 'reason': 'Change for the bank'},
                  ]}
                : null,
          },
        '/shifts' => [
            {'userName': 'Sunil', 'openedAt': _now, 'closedAt': _now, 'openingCash': 5000, 'expectedCash': 22100, 'countedCash': 22000},
          ],
        '/expenses' => [
            {'id': 'e1', 'amount': 6500, 'category': 'Utilities', 'payee': 'Electricity board', 'note': '', 'paymentMethod': 'BANK_TRANSFER', 'date': _now},
          ],
        _ => [],
      };

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    posts.add((path, body!));
    return {'id': 'n', 'name': body['name'] ?? '', 'balance': 0};
  }
}

void main() {
  final net = ConnectivityProvider();
  late FakeApi api;
  late AuthProvider auth;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });
  setUp(() {
    api = FakeApi();
    auth = AuthProvider(api, net)..currentUser = {'id': 'u', 'name': 'Owner', 'role': 'OWNER'};
  });

  Future<void> show(WidgetTester tester, Size size, Widget home, {double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<ConnectivityProvider>.value(value: net),
        ChangeNotifierProvider<SyncService>(create: (_) => SyncService(api)),
        ChangeNotifierProvider<BusinessProvider>(create: (_) => BusinessProvider(api)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
        home: home,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> shot(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));

  test('who sees what', () {
    expect(Destination.customers.allows('CASHIER'), true);
    expect(Destination.shift.allows('CASHIER'), true);
    expect(Destination.expenses.allows('CASHIER'), false);
  });

  testWidgets('customers list and owing filter', (tester) async {
    await show(tester, const Size(390, 800), const CustomersScreen());
    await shot('customers');
    await tester.tap(find.text('Owing 8400.00'));
    await tester.pumpAndSettle();
    expect(find.text('Amara Stores'), findsNothing);
  });

  testWidgets('take a payment', (tester) async {
    await show(tester, const Size(390, 800), const CustomerScreen(id: 'c1'));
    await shot('customer');
    await tester.tap(find.text('Take payment'));
    await tester.pumpAndSettle();
    final amount = find.widgetWithText(TextFormField, 'Amount');
    await tester.enterText(amount, '9000');
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    expect(find.text('No more than 8400.00'), findsOneWidget);
    await tester.enterText(amount, '400');
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    final (path, body) = api.posts.single;
    expect(path, '/customers/c1/payments');
    expect([body['amount'], body['method']], [400.0, 'CASH']);
  });

  testWidgets('close a shift and see the difference', (tester) async {
    await show(tester, const Size(390, 900), const ShiftScreen());
    await shot('shift');
    await tester.ensureVisible(find.text('Close shift'));
    await tester.tap(find.text('Close shift'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Cash counted'), '36150');
    await tester.pumpAndSettle();
    expect(find.text('Short 100.00'), findsNWidgets(2)); // this one and the past shift
    // The drawer is short, so the person must say why before it can close.
    expect(find.text('Why is it over or short?'), findsOneWidget);
    await shot('close_shift');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Close shift').last);
    await tester.pumpAndSettle();
    expect(api.posts, isEmpty);
    expect(find.text('Say why the drawer is over or short'), findsOneWidget);
    await tester.tap(find.text('Wrong change given'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Close shift').last);
    await tester.pumpAndSettle();
    expect(api.posts.single.$1, '/shifts/close');
    expect(api.posts.single.$2['countedCash'], 36150.0);
    expect(api.posts.single.$2['varianceReason'], 'CHANGE_ERROR');
  });

  testWidgets('open a shift', (tester) async {
    api.shiftOpen = false;
    await show(tester, const Size(390, 800), const ShiftScreen());
    await tester.tap(find.widgetWithText(ElevatedButton, 'Open shift'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Opening cash'), '0');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Open shift').last);
    await tester.pumpAndSettle();
    expect(api.posts.single.$2['openingCash'], 0);
  });

  testWidgets('add an expense', (tester) async {
    await show(tester, const Size(390, 900), const ExpensesScreen());
    await shot('expenses');
    await tester.tap(find.text('Add expense'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '120.5');
    await tester.tap(find.text('Supplies'));
    await tester.tap(find.text('Taken from the cash drawer'));
    await tester.pumpAndSettle();
    await shot('expense_form');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final body = api.posts.single.$2;
    expect([body['amount'], body['category'], body['paymentMethod'], body['fromDrawer']], [120.5, 'Supplies', 'CASH', true]);
  });

  testWidgets('selling on account needs a customer, and gives no change after it', (tester) async {
    await show(tester, const Size(390, 800), const Scaffold(body: CheckoutDialog(total: 100)));
    expect(find.text('On account'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await show(tester, const Size(390, 800), const Scaffold(body: CheckoutDialog(total: 100, creditCustomer: 'Kamal')));
    await tester.tap(find.text('On account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '60');
    await tester.pumpAndSettle();
    await shot('credit');
    await tester.tap(find.text('Split: add another payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '50');
    await tester.pumpAndSettle();
    expect(find.text('Cannot be more than 40.00'), findsOneWidget);
  });

  testWidgets('new screens with large text on a small phone', (tester) async {
    for (final screen in const [CustomersScreen(), CustomerScreen(id: 'c1'), ShiftScreen(), ExpensesScreen()]) {
      await show(tester, const Size(320, 640), screen, textScale: 1.5);
      expect(tester.takeException(), isNull, reason: '$screen');
      await tester.pumpWidget(const SizedBox());
    }
  });
}
