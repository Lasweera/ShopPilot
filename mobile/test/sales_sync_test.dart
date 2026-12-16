import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/api/api_exception.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';

class FakeApi extends ApiClient {
  final calls = <String>[];
  final bodies = <Map<String, dynamic>>[];
  Object? Function(String path)? fail;

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    calls.add(path);
    bodies.add(body ?? {});
    final error = fail?.call(path);
    if (error != null) throw error;
    if (path == '/items') return {'id': 'srv-item', 'name': 'Tea', 'basePrice': '10'};
    if (path == '/orders') return {'id': 'o1'};
    return {'id': 's1', 'subtotal': 10, 'discount': 0, 'total': 10, 'paidAmount': 10, 'balance': 0};
  }

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => [];

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};

  @override
  Future<dynamic> patch(String path, {Map<String, dynamic>? body}) async {
    calls.add(path);
    return {};
  }
}

void main() {
  late FakeApi api;
  late ConnectivityProvider net;
  late PosProvider pos;
  late SyncService sync;
  const pay = [{'method': 'CASH', 'amount': 10}];

  setUpAll(() async {
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('pos');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  setUp(() async {
    await LocalDatabase.clearAll();
    final db = await LocalDatabase.instance;
    await db.delete('cache');
    api = FakeApi();
    net = ConnectivityProvider()..isOnline = true;
    pos = PosProvider(api, net);
    sync = SyncService(api);
  });

  Future<void> realItemCart() async {
    await pos.createItem(name: 'Tea', basePrice: 10);
    api.calls.clear();
    api.bodies.clear();
    pos.addToCart(pos.items.first);
  }

  test('refused sale throws, keeps cart, queues nothing, cancels the order', () async {
    await realItemCart();
    api.fail = (p) => p.endsWith('checkout') ? ApiException(400, 'Insufficient stock') : null;
    await expectLater(pos.checkout(payments: pay), throwsA(isA<ApiException>()));
    expect(pos.cartLines, hasLength(1));
    expect(await LocalDatabase.readOutbox(), isEmpty);
    expect(api.calls, contains('/orders/o1/cancel'));
  });

  test('lost reply queues the sale with the same clientRef', () async {
    await realItemCart();
    api.fail = (p) => p.endsWith('checkout') ? const SocketException('gone') : null;
    final sale = await pos.checkout(payments: pay);
    expect(sale.isPending, isTrue);
    final ref = api.bodies.first['clientRef'];
    api.fail = null;
    api.bodies.clear();
    await sync.syncNow();
    expect(api.bodies.first['clientRef'], ref);
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('server waking up (503) queues the sale and leaves it pending', () async {
    await realItemCart();
    api.fail = (_) => ApiException(503, 'waking');
    await pos.checkout(payments: pay);
    await sync.syncNow();
    expect(sync.pendingCount, 1);
    expect(sync.failedCount, 0);
  });

  test('item and sale made offline sync with the server item id', () async {
    net.isOnline = false;
    await pos.createItem(name: 'Tea', basePrice: 10);
    pos.addToCart(pos.items.first);
    await pos.checkout(payments: pay);
    net.isOnline = true;
    await sync.syncNow();
    expect(api.calls, ['/items', '/orders', '/orders/o1/checkout']);
    expect(api.bodies[1]['items'][0]['itemId'], 'srv-item');
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('sale waits behind an unsynced item, and Retry recovers both', () async {
    net.isOnline = false;
    await pos.createItem(name: 'Tea', basePrice: 10);
    net.isOnline = true;
    pos.addToCart(pos.items.first);
    final sale = await pos.checkout(payments: pay);
    expect(sale.isPending, isTrue);
    expect(api.calls, isEmpty);

    api.fail = (_) => ApiException(400, 'bad item');
    await sync.syncNow();
    expect(sync.failedCount, 2);

    api.fail = null;
    for (final row in await LocalDatabase.readOutbox()) {
      await sync.retry(row['id'] as String);
    }
    await sync.syncNow();
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });
}
