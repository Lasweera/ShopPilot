import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/accounts.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/offline_shift.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/features/customers/customer_data.dart';

class FakeApi extends ApiClient {
  final sent = <(String, Map<String, dynamic>)>[];
  bool down = true;

  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    if (down) throw const SocketException('no network');
    sent.add((path, body ?? {}));
    if (path == '/customers') return {'id': 'srv-customer', 'name': body!['name']};
    return {'id': 'x'};
  }

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => throw const SocketException('no network');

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
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('cust')).path);
  });

  setUp(() async {
    await LocalDatabase.clearAll();
    api = FakeApi();
    sync = SyncService(api);
    await changeSavedCustomers(api, add: Customer(id: 'c1', name: 'Kamal', balance: 100));
  });

  test('a payment is kept, shows in the saved balance, and is sent in order', () async {
    final kept = await sync.sendOrQueue('Customer payment', '/customers/c1/payments', {'amount': 40.0, 'method': 'CASH', 'clientRef': 'p1'});
    await changeSavedCustomers(api, id: 'c1', balanceChange: -40);
    expect(kept, isFalse);
    expect((await loadCustomers(api)).single.balance, 60);
    api.down = false;
    await sync.syncNow();
    expect(api.sent.single.$1, '/customers/c1/payments');
    expect(api.sent.single.$2['clientRef'], 'p1');
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('a customer made offline, then a payment for them, arrive with the real id', () async {
    final localId = 'local-${DateTime.now().microsecondsSinceEpoch}';
    await LocalDatabase.enqueue(id: localId, type: 'CREATE_CUSTOMER', payload: {'name': 'New Nimal', 'phone': '077'});
    await sync.sendOrQueue('Customer payment', '/customers/$localId/payments', {'amount': 5.0, 'method': 'CARD', 'clientRef': 'p2'});
    api.down = false;
    await sync.syncNow();
    expect(api.sent.map((e) => e.$1), ['/customers', '/customers/srv-customer/payments']);
    // The outbox id travels as the reference so a repeat makes the same customer.
    expect(api.sent.first.$2['clientRef'], localId);
    expect(await LocalDatabase.readOutbox(), isEmpty);
  });

  test('a payment for a customer that has not synced yet waits for review instead of being lost', () async {
    await sync.sendOrQueue('Customer payment', '/customers/local-123456789/payments', {'amount': 5.0, 'method': 'CASH', 'clientRef': 'p3'});
    api.down = false;
    await sync.syncNow();
    expect(await LocalDatabase.readOutbox(status: 'failed'), hasLength(1));
    expect(api.sent, isEmpty);
  });

  test('customer payments taken offline change the expected cash', () async {
    await OfflineShift.remember({
      'openedAt': '2026-12-16T09:00:00Z', 'openingCash': 100, 'expectedCash': 100, 'cashSales': 0, 'creditPayments': 0, 'deposits': 0, 'cashIn': 0, 'cashOut': 0, 'cashRefunds': 0, 'expenses': 0,
      'movements': [], 'tenders': {'CARD': {'expected': 0}, 'BANK_TRANSFER': {'expected': 0}, 'OTHER': {'expected': 0}},
    });
    await sync.sendOrQueue('Customer payment', '/customers/c1/payments', {'amount': 40.0, 'method': 'CASH', 'clientRef': 'p1'});
    await sync.sendOrQueue('Customer payment', '/customers/c1/payments', {'amount': 10.0, 'method': 'CARD', 'clientRef': 'p2'});
    final s = (await OfflineShift.view()).shift!;
    expect([s['expectedCash'], s['creditPayments'], s['tenders']['CARD']['expected']], [140, 40, 10]);
  });

  test('a customer made offline can be edited before it is sent, and the corrected one is what arrives', () async {
    final localId = 'local-${DateTime.now().microsecondsSinceEpoch}';
    await LocalDatabase.enqueue(id: localId, type: 'CREATE_CUSTOMER', payload: {'name': 'Nimall', 'phone': '077'});
    await changeSavedCustomers(api, add: Customer(id: localId, name: 'Nimall'));
    expect(await LocalDatabase.amendOutbox(localId, {'name': 'Nimal', 'phone': '078'}), isTrue);
    await changeSavedCustomers(api, id: localId, replace: Customer(id: localId, name: 'Nimal', phone: '078'));
    expect((await loadCustomers(api)).firstWhere((c) => c.id == localId).name, 'Nimal');
    api.down = false;
    await sync.syncNow();
    expect(api.sent.single.$2['name'], 'Nimal');
    expect(api.sent.single.$2['phone'], '078');
    // Nothing waiting to amend once it is sent.
    expect(await LocalDatabase.amendOutbox(localId, {'name': 'x'}), isFalse);
  });
}
