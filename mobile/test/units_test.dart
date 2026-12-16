import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';

class FakeApi extends ApiClient {
  final bodies = <Map<String, dynamic>>[];
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    if (path == '/items') {
      return [
        {
          'id': 'nails', 'name': 'Nails', 'basePrice': '10', 'costPrice': '6',
          'units': [
            {'id': 'u-box', 'name': 'box', 'factor': '12', 'price': '100'},
            {'id': 'u-doz', 'name': 'dozen', 'factor': '12', 'price': null},
          ],
        },
      ];
    }
    if (path == '/inventory') {
      return [{'id': 'b1', 'itemId': 'nails', 'item': {'name': 'Nails'}, 'batchNumber': 'A', 'purchasePrice': 6, 'salesPrice': 10, 'stock': 60}];
    }
    return [];
  }

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    bodies.add(body ?? {});
    return {'id': 'o1'};
  }

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
}

void main() {
  late PosProvider pos;
  late ConnectivityProvider net;
  late Item nails;

  setUpAll(() async {
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('un')).path);
  });

  setUp(() async {
    await LocalDatabase.clearAll();
    net = ConnectivityProvider()..isOnline = true;
    pos = PosProvider(FakeApi(), net);
    await pos.loadItems();
    nails = pos.items.single;
  });

  test('units are read from the server, and a box with no price uses the unit price times its size', () {
    expect(nails.units.map((u) => u.name), ['box', 'dozen']);
    pos.addToCart(nails, unit: nails.units[0]);
    pos.addToCart(nails, unit: nails.units[1], quantity: 2);
    pos.addToCart(nails, quantity: 3);
    final totals = {for (final l in pos.cartLines) l.label: l.total};
    expect(totals, {'Nails (box)': 100.0, 'Nails (dozen)': 240.0, 'Nails': 30.0});
    // Each unit is its own line, so adding another box joins the first box.
    pos.addToCart(nails, unit: nails.units[0]);
    expect(pos.cartLines.length, 3);
    expect(pos.cartLines.firstWhere((l) => l.unit?.name == 'box').quantity, 2);
  });

  test('a box counts its parts in the cost, and goes to the server with its unit', () async {
    pos.addToCart(nails, unit: nails.units[0]);
    expect(pos.cartLines.single.costTotal, 72);
    final api = FakeApi();
    pos = PosProvider(api, net);
    await pos.loadItems();
    pos.addToCart(pos.items.single, unit: pos.items.single.units[0], quantity: 2);
    await pos.checkout(payments: [
      {'method': 'CASH', 'amount': 200}
    ]);
    final order = api.bodies.firstWhere((b) => b.containsKey('items'));
    expect(order['items'], [
      {'itemId': 'nails', 'unitId': 'u-box', 'quantity': 2},
    ]);
  });

  test('selling a box with no connection takes the whole box out of the saved stock', () async {
    net.isOnline = false;
    pos.addToCart(nails, unit: nails.units[0], quantity: 2);
    await pos.checkout(payments: [
      {'method': 'CASH', 'amount': 200}
    ]);
    final saved = await LocalDatabase.readCachedInventory();
    expect(saved.single['stock'], 36);
  });
}
