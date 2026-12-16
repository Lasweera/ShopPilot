import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/api/api_exception.dart';
import 'package:shoppilot/core/models/cart.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/approvals/ask_manager.dart';
import 'package:shoppilot/features/approvals/approvals_screen.dart';

class Api extends ApiClient {
  String status = 'PENDING';
  final posts = <String>[];
  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    posts.add(path);
    return {'id': 'a1'};
  }

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => path == '/approvals/pending'
      ? [{'id': 'a1', 'summary': 'Cashiers can give at most 5% discount (20.00): damaged box', 'requestedBy': 'Nimal', 'createdAt': DateTime.now().toIso8601String()}]
      : {'id': 'a1', 'status': status};
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });

  test('a customer group changes the price the way the server does', () {
    final item = Item(id: 'i', name: 'Soap', basePrice: 100, wholesalePrice: 80);
    const c = SaleCustomer(id: 'c', name: 'K', discountPercent: 10, wholesale: true);
    final line = CartLine(item: item, quantity: 10)..usual = c.priceOf(item);
    expect(line.total, 720);
    line.override = 75;
    expect(line.total, 750);
  });

  testWidgets('the till asks a manager and carries on once approved', (tester) async {
    final api = Api();
    List<String>? sent;
    String? result;
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: api,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await withApproval(context, (ids) async {
              if (ids.isEmpty) throw ApiException(403, 'Cashiers are not allowed to give refunds', approvalType: 'REFUND', approvalAmount: 50);
              sent = ids;
              return 'done';
            }),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask a manager'));
    await tester.pump(const Duration(seconds: 4));
    expect(sent, isNull);
    api.status = 'APPROVED';
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(sent, ['a1']);
    expect(result, 'done');
    expect(api.posts, ['/approvals']);
  });

  testWidgets('the approvals page fits a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Provider<ApiClient>.value(value: Api(), child: MaterialApp(theme: AppTheme.light, home: const ApprovalsScreen())));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Approve'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
