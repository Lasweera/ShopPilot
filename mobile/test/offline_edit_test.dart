import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';

class FakeApi extends ApiClient {
  final patched = <(String, Map<String, dynamic>)>[];
  bool down = true;

  @override
  Future<dynamic> patch(String path, {Map<String, dynamic>? body}) async {
    if (down) throw const SocketException('no network');
    patched.add((path, body ?? {}));
    return {'id': 'i1', ...?body};
  }

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    if (down) throw const SocketException('no network');
    return {'id': 'srv-item', ...?body};
  }

  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
}

void main() {
  late FakeApi api;
  late ConnectivityProvider net;
  late PosProvider pos;

  setUpAll(() async {
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('edt')).path);
  });

  setUp(() async {
    await LocalDatabase.clearAll();
    api = FakeApi();
    net = ConnectivityProvider()..isOnline = false;
    pos = PosProvider(api, net);
    final row = {'id': 'i1', 'name': 'Tea', 'basePrice': 100, 'category': 'Drinks', 'sku': 'T1', 'barcode': null};
    await LocalDatabase.addCachedItem(row);
    pos.items = [Item.fromJson(row)];
  });

  test('a saved product can be changed with no connection: shown now, sent later', () async {
    final sent = await pos.updateItem(pos.items.single, name: 'Green tea', category: 'Drinks', basePrice: 120, sku: 'T1');
    expect(sent, isFalse);
    expect(pos.items.single.name, 'Green tea');
    expect(pos.items.single.basePrice, 120);
    expect((await LocalDatabase.readCachedItems()).single['name'], 'Green tea');
    final waiting = await LocalDatabase.readOutbox(status: 'pending');
    expect(waiting.length, 1);

    api.down = false;
    final sync = SyncService(api);
    await sync.syncNow();
    expect(api.patched.single.$1, '/items/i1');
    expect(api.patched.single.$2['basePrice'], 120);
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('a product made offline is changed in its waiting copy, so one create is sent', () async {
    await pos.createItem(name: 'Rice', basePrice: 200, sku: 'R1');
    final made = pos.items.first;
    expect(LocalDatabase.isLocalId(made.id), isTrue);
    final sent = await pos.updateItem(made, name: 'Red rice', basePrice: 230, sku: 'R1');
    expect(sent, isFalse);
    final waiting = await LocalDatabase.readOutbox();
    expect(waiting.length, 1);
    expect(pos.items.first.name, 'Red rice');
    final payload = await LocalDatabase.readOutboxPayload(made.id);
    expect(payload!['name'], 'Red rice');
    expect(payload['basePrice'], 230);
  });

  test('with a connection the change is sent at once and nothing waits', () async {
    net.isOnline = true;
    api.down = false;
    final sent = await pos.updateItem(pos.items.single, name: 'Tea', basePrice: 110);
    expect(sent, isTrue);
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('patchOrQueue keeps the change in order when there is no connection', () async {
    final sync = SyncService(api);
    expect(await sync.patchOrQueue('Edit customer: Nimal', '/customers/c1', {'name': 'Nimal'}), isNull);
    expect(sync.pendingCount, 1);
    api.down = false;
    expect(await sync.patchOrQueue('Edit customer: Kamal', '/customers/c2', {'name': 'Kamal'}), isNotNull);
    await sync.syncNow();
    expect(api.patched.map((p) => p.$1), ['/customers/c2', '/customers/c1']);
  });
}
