import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/cart.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/local_database.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';

class FakeApi extends ApiClient {
  final bodies = <Map<String, dynamic>>[];
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async => [];
  @override
  Future<Map<String, dynamic>?> readUser() async => {'businessId': 'b1'};
  @override
  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    bodies.add(body ?? {});
    if (path == '/items') return {'id': 'srv-${body!['name']}', ...body};
    if (path == '/orders') return {'id': 'o1'};
    return {'id': 's1', 'subtotal': 1, 'discount': 0, 'total': 1, 'paidAmount': 1, 'balance': 0};
  }
}

void main() {
  late FakeApi api;
  late ConnectivityProvider net;
  late PosProvider pos;
  late Directory dir;

  setUpAll(() async {
    sqfliteFfiInit();
    LocalDatabase.keyProvider = () async => null;
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('pos2');
    await databaseFactory.setDatabasesPath(dir.path);
    // A database as the previous app version left it: no sku/barcode columns.
    final old = await openDatabase('${dir.path}/shoppilot.db', version: 1, onCreate: (db, v) async {
      await db.execute('CREATE TABLE cache (key TEXT PRIMARY KEY, value TEXT NOT NULL, updatedAt TEXT NOT NULL)');
      await db.execute('CREATE TABLE cached_items (id TEXT PRIMARY KEY, name TEXT NOT NULL, category TEXT, basePrice REAL NOT NULL)');
      await db.execute('CREATE TABLE cached_inventory (id TEXT PRIMARY KEY, itemId TEXT NOT NULL, itemName TEXT NOT NULL, batchNumber TEXT NOT NULL, purchasePrice REAL NOT NULL, salesPrice REAL NOT NULL, stock INTEGER NOT NULL, expireDate TEXT, updatedAt TEXT NOT NULL)');
      await db.execute('CREATE TABLE outbox (id TEXT PRIMARY KEY, type TEXT NOT NULL, payload TEXT NOT NULL, createdAt TEXT NOT NULL, status TEXT NOT NULL, errorMessage TEXT)');
      await db.execute('CREATE TABLE local_sales (id TEXT PRIMARY KEY, outboxId TEXT NOT NULL, payload TEXT NOT NULL, createdAt TEXT NOT NULL)');
      await db.insert('outbox', {'id': 'local-1111111111', 'type': 'CREATE_SUPPLIER', 'payload': '{"name":"Old"}', 'createdAt': 'x', 'status': 'failed'});
    });
    await old.close();
  });

  setUp(() async {
    final db = await LocalDatabase.instance;
    for (final t in ['cache', 'cached_items', 'cached_inventory', 'local_sales']) {
      await db.delete(t);
    }
    await db.delete('outbox', where: 'id != ?', whereArgs: ['local-1111111111']);
    api = FakeApi();
    net = ConnectivityProvider()..isOnline = true;
    pos = PosProvider(api, net);
    await pos.createItem(name: 'Tea', basePrice: 10, sku: 'T1', barcode: '4790001', category: 'Drinks');
    await pos.createItem(name: 'Bun', basePrice: 3.35);
    api.bodies.clear();
  });

  test('old database is upgraded without losing queued work', () async {
    expect((await LocalDatabase.readOutbox()).any((r) => r['id'] == 'local-1111111111'), isTrue);
    expect((await LocalDatabase.readCachedItems()).firstWhere((r) => r['name'] == 'Tea')['barcode'], '4790001');
  });

  test('search by name, SKU, barcode and category', () {
    for (final q in ['te', 't1', '479000', 'drink']) {
      expect(pos.search(q).map((i) => i.name), ['Tea'], reason: q);
    }
    expect(pos.findByCode('4790001')!.name, 'Tea');
    expect(pos.findByCode('t1')!.name, 'Tea');
    expect(pos.findByCode('47'), isNull);
  });

  test('line and bill discounts and a custom item give the right totals and request', () async {
    final tea = pos.findByCode('T1')!;
    pos.addToCart(tea);
    pos.addToCart(tea);
    pos.setLineDiscount(pos.cartLines.first, const Discount(isPercent: true, value: 10));
    pos.addCustomItem(name: 'local-bread', price: 2.5, quantity: 2);
    pos.setBillDiscount(const Discount(isPercent: false, value: 3));
    expect([pos.grossTotal, pos.subtotal, pos.total, pos.totalDiscount], [25, 23, 20, 5]);

    await pos.checkout(payments: [{'method': 'CASH', 'amount': 20}], staffId: 'u1');
    expect(api.bodies[0]['items'], [
      {'itemId': 'srv-Tea', 'quantity': 2, 'discount': 2.0},
      {'name': 'local-bread', 'unitPrice': 2.5, 'quantity': 2},
    ]);
    expect(api.bodies[1]['discount'], 3);
    expect(pos.cartLines, isEmpty);
    expect(pos.billDiscount, isNull);
  });

  test('offline split sale with a custom item keeps discounts, then syncs', () async {
    net.isOnline = false;
    pos.addToCart(pos.findByCode('T1')!);
    pos.addCustomItem(name: 'local-bread', price: 5);
    pos.setLineDiscount(pos.cartLines.first, const Discount(isPercent: false, value: 1));
    final sale = await pos.checkout(payments: [{'method': 'CARD', 'amount': 4}, {'method': 'CASH', 'amount': 20}], cashierName: 'Ann');
    expect([sale.total, sale.paidAmount, sale.balance, sale.items.first.discount, sale.cashierName], [14, 24, 10, 1, 'Ann']);
    net.isOnline = true;
    await SyncService(api).syncNow();
    expect(api.bodies.map((b) => b['items']?[1]?['name']).first, 'local-bread');
    expect(await LocalDatabase.readOutbox(status: 'pending'), isEmpty);
  });

  test('hold and resume keeps quantities and discounts', () async {
    pos.addToCart(pos.findByCode('T1')!);
    pos.addCustomItem(name: 'Bag', price: 1, quantity: 3);
    pos.setBillDiscount(const Discount(isPercent: true, value: 50));
    pos.setTableLabel('7');
    await pos.holdSale();
    expect(pos.cartLines, isEmpty);
    expect([pos.heldSales.single.itemCount, pos.heldSales.single.total], [4, 6.5]);

    // Survives a restart, and resuming holds whatever was in the cart.
    net.isOnline = false; // the fake server has no item list
    pos = PosProvider(api, net);
    await pos.loadItems();
    await pos.loadHeldSales();
    pos.addCustomItem(name: 'Other', price: 2);
    expect(await pos.resumeSale(pos.heldSales.single), 0);
    expect([pos.total, pos.tableLabel, pos.cartCount], [6.5, '7', 4]);
    expect(pos.heldSales.single.total, 2);
  });
}
