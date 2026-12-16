import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';

class FakeApi extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    if (path == '/items') {
      return [
        {'id': 'tea', 'name': 'Tea', 'basePrice': '100'},
        {'id': 'cup', 'name': 'Cup', 'basePrice': '50'},
        {
          'id': 'gift', 'name': 'Gift set', 'basePrice': '130', 'isBundle': true,
          'components': [{'itemId': 'tea', 'quantity': '1'}, {'itemId': 'cup', 'quantity': '2'}],
        },
      ];
    }
    if (path == '/inventory') {
      return [
        {'id': 'b1', 'itemId': 'tea', 'item': {'name': 'Tea'}, 'batchNumber': 'A', 'purchasePrice': 60, 'salesPrice': 100, 'stock': 8},
        {'id': 'b2', 'itemId': 'cup', 'item': {'name': 'Cup'}, 'batchNumber': 'A', 'purchasePrice': 20, 'salesPrice': 50, 'stock': 5},
      ];
    }
    return [];
  }

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
}

void main() {
  late PosProvider pos;
  late ConnectivityProvider net;

  setUpAll(() async {
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('bun')).path);
  });

  setUp(() async {
    await LocalDatabase.clearAll();
    net = ConnectivityProvider()..isOnline = true;
    pos = PosProvider(FakeApi(), net);
    await pos.loadItems();
  });

  test('a bundle reads its parts back from the server', () {
    final gift = pos.items.firstWhere((i) => i.id == 'gift');
    expect(gift.isBundle, isTrue);
    expect(gift.components.map((c) => (c.itemId, c.quantity)), [('tea', 1.0), ('cup', 2.0)]);
    expect(Item.fromJson({'id': 'x', 'name': 'X', 'basePrice': 1}).isBundle, isFalse);
  });

  test('a bundle has as many in stock as its scarcest part allows', () {
    // 8 tea, 5 cups at 2 each: two bundles, not eight.
    expect(pos.stock['gift'], 2);
    expect(pos.stock['tea'], 8);
  });

  test('selling a bundle with no connection takes its parts out of the saved stock', () async {
    net.isOnline = false;
    pos.addToCart(pos.items.firstWhere((i) => i.id == 'gift'));
    await pos.checkout(payments: [
      {'method': 'CASH', 'amount': 130}
    ]);
    final saved = {for (final r in await LocalDatabase.readCachedInventory()) r['itemId']: r['stock']};
    expect(saved['tea'], 7);
    expect(saved['cup'], 3);
    expect(saved.containsKey('gift'), isFalse);
    await pos.loadStock();
    expect(pos.stock['gift'], 1);
  });
}
