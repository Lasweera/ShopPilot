import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/inventory_batch.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/inventory/inventory_provider.dart';
import 'package:shoppilot/features/inventory/places_screen.dart';

class FakeApi extends ApiClient {
  final patched = <(String, Map<String, dynamic>)>[];
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    if (path == '/locations') {
      return [
        {'id': 'p1', 'name': 'Back room', 'batches': 1},
      ];
    }
    return [];
  }

  @override
  Future<dynamic> patch(String path, {Map<String, dynamic>? body}) async {
    patched.add((path, body ?? {}));
    return {};
  }
}

class Inv extends InventoryProvider {
  Inv(super.a, super.c) {
    batches = [
      InventoryBatch(id: 'b1', itemId: 'i', itemName: 'Tea', batchNumber: 'A', purchasePrice: 1, salesPrice: 2, stock: 5, locationId: 'p1', locationName: 'Back room'),
      InventoryBatch(id: 'b2', itemId: 'j', itemName: 'Sugar', batchNumber: 'B', purchasePrice: 1, salesPrice: 2, stock: 3),
    ];
  }
  @override
  Future<void> loadAll() async {}
}

void main() {
  testWidgets('places are listed, and ticking a batch puts it there', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi();
    final net = ConnectivityProvider()..isOnline = true;
    await tester.pumpWidget(MultiProvider(
      providers: [Provider<ApiClient>.value(value: api), ChangeNotifierProvider<InventoryProvider>(create: (_) => Inv(api, net))],
      child: MaterialApp(theme: AppTheme.light, home: const PlacesScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Back room'), findsOneWidget);
    expect(find.text('1 batches'), findsOneWidget);
    await tester.tap(find.text('Back room'));
    await tester.pumpAndSettle();
    final tea = tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Tea'));
    final sugar = tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Sugar'));
    expect([tea.value, sugar.value], [true, false]);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Sugar'));
    await tester.pumpAndSettle();
    expect(api.patched.single.$1, '/inventory/b2/location');
    expect(api.patched.single.$2['locationId'], 'p1');
  });
}
