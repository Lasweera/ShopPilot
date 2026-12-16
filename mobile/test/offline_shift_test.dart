import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/offline_shift.dart';

Map<String, dynamic> _snapshot() => {
      'openedAt': '2026-12-16T09:00:00Z', 'openingCash': 100, 'expectedCash': 160, 'cashSales': 60, 'creditPayments': 0, 'deposits': 0, 'cashIn': 0, 'cashOut': 0, 'cashRefunds': 0, 'expenses': 0,
      'movements': [], 'tenders': {'CARD': {'expected': 10}, 'BANK_TRANSFER': {'expected': 0}, 'OTHER': {'expected': 0}},
    };

Future<void> _call(String id, String path, Map<String, dynamic> body, {Map<String, dynamic>? meta}) =>
    LocalDatabase.enqueue(id: id, type: 'API_CALL', payload: {'summary': path, 'path': path, 'body': body, if (meta != null) 'meta': meta});

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('shift')).path);
  });

  setUp(() async {
    await LocalDatabase.clearAll();
    await OfflineShift.remember(_snapshot());
  });

  test('with nothing waiting, the saved figures are shown as they were', () async {
    final v = await OfflineShift.view();
    expect(v.shift!['expectedCash'], 160);
    expect(v.closedHere, 0);
  });

  test('sales, refunds, expenses and cash moves made offline change the expected cash', () async {
    // A sale of 100 paid with 150 cash: 50 goes back as change. Another paid by card.
    for (final (id, total, pays) in [
      ('s1', 100.0, [{'method': 'CASH', 'amount': 150}]),
      ('s2', 40.0, [{'method': 'CARD', 'amount': 40}]),
    ]) {
      await LocalDatabase.saveLocalSale(id: id, outboxId: id, payload: {'id': id, 'total': total, 'payments': pays});
      await LocalDatabase.enqueue(id: id, type: 'CREATE_SALE', payload: {'order': {}, 'checkout': {}});
    }
    await _call('e1', '/expenses', {'amount': 25, 'fromDrawer': true, 'paymentMethod': 'CASH'});
    await _call('e2', '/expenses', {'amount': 99, 'fromDrawer': false, 'paymentMethod': 'CASH'}); // not from the drawer
    await _call('c1', '/shifts/cash', {'type': 'IN', 'amount': 30, 'reason': 'Float top-up'});
    await _call('c2', '/shifts/cash', {'type': 'OUT', 'amount': 10, 'reason': 'Milk'});
    await _call('r1', '/returns', {'orderId': 'o'}, meta: {'refund': 20, 'method': 'CASH'});
    await _call('r2', '/returns', {'orderId': 'o'}, meta: {'refund': 5, 'method': 'CARD'});
    final s = (await OfflineShift.view()).shift!;
    // 160 + 100 sale - 25 expense + 30 in - 10 out - 20 refund
    expect(s['expectedCash'], 235);
    expect([s['cashSales'], s['expenses'], s['cashIn'], s['cashOut'], s['cashRefunds']], [160, 25, 30, 10, 20]);
    // Card: 10 saved + 40 sale - 5 refund.
    expect(s['tenders']['CARD']['expected'], 45);
    expect((s['movements'] as List).first, {'type': 'OUT', 'amount': 10.0, 'reason': 'Milk'});
  });

  test('a shift opened offline starts from its float, and a close ends it', () async {
    await OfflineShift.remember(null);
    expect((await OfflineShift.view()).shift, isNull);
    await _call('o1', '/shifts/open', {'openingCash': 50, 'clientRef': 'x'});
    await LocalDatabase.saveLocalSale(id: 's1', outboxId: 's1', payload: {'id': 's1', 'total': 20, 'payments': [{'method': 'CASH', 'amount': 20}]});
    await LocalDatabase.enqueue(id: 's1', type: 'CREATE_SALE', payload: {'order': {}, 'checkout': {}});
    var v = await OfflineShift.view();
    expect([v.openedHere, v.shift!['openingCash'], v.shift!['expectedCash']], [true, 50, 70]);
    await _call('x1', '/shifts/close', {'countedCash': 70});
    v = await OfflineShift.view();
    expect([v.shift, v.closedHere], [null, 1]);
  });

  test('sales made before any shift is open are not counted', () async {
    await OfflineShift.remember(null);
    await LocalDatabase.saveLocalSale(id: 's1', outboxId: 's1', payload: {'id': 's1', 'total': 20, 'payments': [{'method': 'CASH', 'amount': 20}]});
    await LocalDatabase.enqueue(id: 's1', type: 'CREATE_SALE', payload: {'order': {}, 'checkout': {}});
    expect((await OfflineShift.view()).shift, isNull);
  });
}
