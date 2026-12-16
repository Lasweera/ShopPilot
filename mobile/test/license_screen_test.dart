import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/license/license_provider.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/license/license_screen.dart';

void main() {
  Future<LicenseProvider> show(WidgetTester tester, Map<String, dynamic> status, {String role = 'OWNER', bool gate = false}) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient();
    final license = LicenseProvider(api)..status = status;
    final auth = AuthProvider(api, ConnectivityProvider())..currentUser = {'id': 'u', 'name': 'Owner', 'role': role};
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<LicenseProvider>.value(value: license),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: MaterialApp(home: LicenseScreen(gate: gate)),
    ));
    await tester.pumpAndSettle();
    return license;
  }

  testWidgets('an unpaid order shows the bank details and reference', (tester) async {
    final license = await show(tester, {
      'required': true,
      'state': 'PENDING_PAYMENT',
      'bank': {'bankName': 'Bank A', 'accountName': 'ShopPilot', 'accountNumber': '123', 'branch': ''},
      'order': {'id': 'o', 'reference': 'SP-ABCD2345', 'status': 'PENDING_PAYMENT', 'amount': 25000, 'currency': 'LKR', 'plan': {'code': 's', 'name': 'Standard'}, 'lastSubmission': null},
    }, gate: true);
    expect(find.text('SP-ABCD2345'), findsOneWidget);
    expect(find.text('Bank A'), findsOneWidget);
    expect(find.text('I have paid: send details'), findsOneWidget);
    // No key yet, so the shop is locked.
    expect(license.locked, isTrue);
  });

  testWidgets('a rejected payment says why, and staff are told to ask the owner', (tester) async {
    await show(tester, {
      'required': true,
      'state': 'REJECTED',
      'order': {'id': 'o', 'reference': 'SP-X', 'status': 'REJECTED', 'amount': 100, 'currency': 'LKR', 'plan': {'code': 's', 'name': 'Standard'}, 'lastSubmission': {'status': 'REJECTED', 'reason': 'Short by 5000'}},
    });
    expect(find.textContaining('Short by 5000'), findsOneWidget);
    await show(tester, {'required': true, 'state': 'NONE'}, role: 'CASHIER', gate: true);
    expect(find.text('Ask the shop owner to buy or activate the licence.'), findsOneWidget);
    expect(find.text('Enter a licence key'), findsNothing);
  });

  testWidgets('a suspended licence shows its reason and no way to enter a key', (tester) async {
    await show(tester, {'required': true, 'state': 'SUSPENDED', 'license': {'status': 'SUSPENDED', 'reason': 'Dispute', 'key': null}});
    expect(find.text('Suspended'), findsOneWidget);
    expect(find.text('Reason: Dispute'), findsOneWidget);
    expect(find.text('Enter a licence key'), findsNothing);
  });
}
