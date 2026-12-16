import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/api/api_exception.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/device_share.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';

class FakeApi extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    if (path == '/items') {
      return [
        {'id': 'tea', 'name': 'Tea', 'basePrice': '100'}
      ];
    }
    if (path == '/inventory') {
      return [{'id': 'b1', 'itemId': 'tea', 'item': {'name': 'Tea'}, 'batchNumber': 'A', 'purchasePrice': 60, 'salesPrice': 100, 'stock': 9}];
    }
    return [];
  }

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
}

void main() {
  late ConnectivityProvider net;
  late PosProvider pos;

  setUpAll(() async {
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('ds')).path);
  });

  Future<void> start({required String policy, int devices = 3}) async {
    await LocalDatabase.clearAll();
    await LocalDatabase.setCache('business', jsonEncode({'id': 'b', 'name': 'S', 'oversellPolicy': policy, 'activeDevices': devices}));
    net = ConnectivityProvider()..isOnline = true;
    pos = PosProvider(FakeApi(), net);
    await pos.loadItems();
  }

  test('with the policy on, each till may sell its share of the stock offline and no more', () async {
    await start(policy: 'RESERVE_DEVICE');
    // 9 in stock and 3 tills: 3 each.
    expect(await DeviceShare.left('tea'), 3);
    net.isOnline = false;
    pos.addToCart(pos.items.single, quantity: 2);
    await pos.checkout(payments: [
      {'method': 'CASH', 'amount': 200}
    ]);
    expect(await DeviceShare.left('tea'), 1);
    pos.addToCart(pos.items.single, quantity: 2);
    await expectLater(pos.checkout(payments: [{'method': 'CASH', 'amount': 200}]), throwsA(isA<ApiException>()));
    // Nothing was kept or counted for the refused sale.
    expect(await DeviceShare.left('tea'), 1);
    expect(await LocalDatabase.countByStatus('pending'), 1);
  });

  test('the share starts over when stock is fetched again with nothing waiting', () async {
    await start(policy: 'RESERVE_DEVICE', devices: 2);
    net.isOnline = false;
    pos.addToCart(pos.items.single, quantity: 4);
    await pos.checkout(payments: [{'method': 'CASH', 'amount': 400}]);
    expect(await DeviceShare.left('tea'), 0);
    // Online again but the sale is still waiting: the server's stock does not include it, so the share is kept.
    net.isOnline = true;
    await pos.loadStock();
    expect(await DeviceShare.left('tea'), 0);
    await (await LocalDatabase.instance).delete('outbox');
    await pos.loadStock();
    expect(await DeviceShare.left('tea'), 4);
  });

  test('without the policy nothing is limited', () async {
    await start(policy: 'ALLOW_OFFLINE');
    expect(await DeviceShare.left('tea'), isNull);
    net.isOnline = false;
    pos.addToCart(pos.items.single, quantity: 8);
    await pos.checkout(payments: [{'method': 'CASH', 'amount': 800}]);
  });
}
