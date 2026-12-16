import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/staff/roles_screen.dart';
import 'package:shoppilot/features/staff/staff_provider.dart';

class FakeApi extends ApiClient {
  final posted = <(String, Map<String, dynamic>)>[];
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    if (path == '/staff-roles') {
      return [
        {'id': 'r1', 'name': 'Senior cashier', 'baseRole': 'CASHIER', 'maxDiscountPercent': 10, 'canRefund': true, 'people': 2},
      ];
    }
    return [];
  }

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    posted.add((path, body ?? {}));
    return {};
  }
}

void main() {
  testWidgets('roles are listed, and a new cashier role is sent with its limits', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi();
    await tester.pumpWidget(MultiProvider(
      providers: [Provider<ApiClient>.value(value: api), ChangeNotifierProvider(create: (_) => StaffProvider(api))],
      child: MaterialApp(theme: AppTheme.light, home: const RolesScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Senior cashier'), findsOneWidget);
    expect(find.textContaining('discount up to 10%'), findsOneWidget);

    await tester.tap(find.text('New role'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Role name'), 'Night cashier');
    await tester.enterText(find.widgetWithText(TextFormField, 'Biggest discount without asking (%)'), '5');
    await tester.tap(find.text('Can give refunds'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();
    final (path, body) = api.posted.single;
    expect(path, '/staff-roles');
    expect(body, {'name': 'Night cashier', 'baseRole': 'CASHIER', 'maxDiscountPercent': 5, 'canRefund': true, 'canSellOnCredit': false, 'canAddCustomItem': false, 'canOverridePrice': false});
  });
}
