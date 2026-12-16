import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/api/api_exception.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/sync_service.dart';

class FakeApi extends ApiClient {
  final sent = <String>[];
  final bodies = <Map<String, dynamic>>[];
  Object? fail;

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    if (fail != null) throw fail!;
    sent.add(path);
    bodies.add(body ?? {});
    return {};
  }

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
}

void main() {
  late FakeApi api;
  late SyncService sync;

  setUpAll(() async {
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('pos')).path);
  });

  setUp(() async {
    await LocalDatabase.clearAll();
    api = FakeApi();
    sync = SyncService(api);
  });

  test('with a connection the change is sent straight away', () async {
    expect(await sync.sendOrQueue('Expense', '/expenses', {'clientRef': 'a', 'amount': 5}), isTrue);
    expect(api.sent, ['/expenses']);
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('with no connection it is kept, then sent in order once there is one', () async {
    api.fail = const SocketException('no network');
    expect(await sync.sendOrQueue('Expense', '/expenses', {'clientRef': 'a', 'amount': 5}), isFalse);
    expect(await sync.sendOrQueue('Stock count', '/stock/count', {'clientRef': 'b', 'lines': []}), isFalse);
    final queued = await LocalDatabase.readOutbox(status: 'pending');
    expect(queued, hasLength(2));
    expect(sync.pendingCount, 2);

    api.fail = null;
    await sync.syncNow();
    expect(api.sent, ['/expenses', '/stock/count']);
    expect(api.bodies.first['clientRef'], 'a');
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('a refusal is shown to the person, not queued', () async {
    api.fail = ApiException(400, 'Only 2 left in batch A');
    await expectLater(sync.sendOrQueue('Stock change', '/stock/adjust', {'clientRef': 'c'}), throwsA(isA<ApiException>()));
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('a queued change the server later refuses waits for review without blocking the rest', () async {
    api.fail = const SocketException('no network');
    await sync.sendOrQueue('Stock change', '/stock/adjust', {'clientRef': 'x'});
    await sync.sendOrQueue('Expense', '/expenses', {'clientRef': 'y'});
    api.fail = ApiException(400, 'Only 0 left');
    await sync.syncNow();
    expect(await LocalDatabase.readOutbox(status: 'failed'), hasLength(2));
    // Nothing was lost: they can be retried or discarded from the Sync screen.
    expect(sync.failedCount, 2);
  });

  test('a stock change made offline shows at once in the saved inventory', () async {
    await LocalDatabase.replaceCachedInventory([
      {'id': 'i1', 'itemId': 't', 'itemName': 'Tea', 'batchNumber': 'A', 'purchasePrice': '5', 'salesPrice': '10', 'stock': '4'},
    ]);
    await LocalDatabase.applyCachedStockChange('i1', -1.5);
    expect((await LocalDatabase.readCachedInventory()).first['stock'], 2.5);
  });
}
