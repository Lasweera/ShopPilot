import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/numbers.dart';
import '../i18n.dart';

/// On-device persistence for offline use: a read-through cache of
/// items/inventory (so screens can render instantly and work with no
/// connection), plus an outbox of writes queued while offline, replayed
/// by SyncService once connectivity returns.
class LocalDatabase {
  static Database? _db;

  /// The key the database file is locked with: made once, kept in the device's secure storage,
  /// never in the database. Null means no encryption, which only tests use.
  static Future<String?> Function() keyProvider = _storedKey;

  static Future<String?> _storedKey() async {
    // The browser build's SQLite has no encryption.
    if (kIsWeb) return null;
    const storage = FlutterSecureStorage();
    var key = await storage.read(key: 'local_db_key');
    if (key == null) {
      final random = Random.secure();
      key = [for (var i = 0; i < 32; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
      await storage.write(key: 'local_db_key', value: key);
    }
    return key;
  }

  /// Closes the open database so the next use opens it again. For tests.
  static Future<void> closeForTest() async {
    await _db?.close();
    _db = null;
  }

  static Future<bool> _isPlainSqlite(String path) async {
    final file = File(path);
    if (!await file.exists() || await file.length() < 16) return false;
    final head = await file.openRead(0, 16).first;
    return utf8.decode(head.sublist(0, 15), allowMalformed: true) == 'SQLite format 3';
  }

  static Future<Database> get instance async {
    if (_db != null) return _db!;
    final path = join(await getDatabasesPath(), 'shoppilot.db');
    final key = await keyProvider();
    if (key != null && await _isPlainSqlite(path)) {
      // A database made before encryption existed: lock it in place, nothing is lost.
      final plain = await openDatabase(path);
      await plain.execute("PRAGMA rekey = '$key'");
      await plain.close();
    }
    try {
      _db = await _open(path, key);
    } catch (_) {
      if (key == null) rethrow;
      // The key was lost (secure storage wiped) or the file is damaged. Keep the old file aside
      // rather than deleting it, and start fresh; the shop's data comes back from the server.
      await File(path).rename('$path.unreadable-${DateTime.now().millisecondsSinceEpoch}');
      _db = await _open(path, key);
    }
    return _db!;
  }

  static Future<Database> _open(String path, String? key) async {
    final db = await openDatabase(
      path,
      version: 3,
      onConfigure: key == null ? null : (db) => db.execute("PRAGMA key = '$key'"),
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE cached_items ADD COLUMN sku TEXT');
          await db.execute('ALTER TABLE cached_items ADD COLUMN barcode TEXT');
        }
        if (oldVersion < 3) await db.execute('ALTER TABLE cached_items ADD COLUMN data TEXT');
      },
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE cache (key TEXT PRIMARY KEY, value TEXT NOT NULL, updatedAt TEXT NOT NULL)');
        await db.execute('''
          CREATE TABLE cached_items (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, category TEXT, basePrice REAL NOT NULL, sku TEXT, barcode TEXT, data TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE cached_inventory (
            id TEXT PRIMARY KEY, itemId TEXT NOT NULL, itemName TEXT NOT NULL,
            batchNumber TEXT NOT NULL, purchasePrice REAL NOT NULL, salesPrice REAL NOT NULL,
            stock INTEGER NOT NULL, expireDate TEXT, updatedAt TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE outbox (
            id TEXT PRIMARY KEY, type TEXT NOT NULL, payload TEXT NOT NULL,
            createdAt TEXT NOT NULL, status TEXT NOT NULL, errorMessage TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE local_sales (
            id TEXT PRIMARY KEY, outboxId TEXT NOT NULL, payload TEXT NOT NULL, createdAt TEXT NOT NULL
          )
        ''');
      },
    );
    // Reading something proves the key fits, so a wrong one fails here and not later.
    await db.rawQuery('SELECT count(*) FROM sqlite_master');
    return db;
  }

  // ---- Generic JSON cache (used for the raw /items list payload) ----

  static Future<void> setCache(String key, String jsonValue) async {
    final db = await instance;
    await db.insert('cache', {'key': key, 'value': jsonValue, 'updatedAt': DateTime.now().toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<String?> getCache(String key) async {
    final db = await instance;
    final rows = await db.query('cache', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  // ---- Offline id -> server id ----
  // Records created offline carry a 'local-...' id until they sync. The
  // server assigns its own id, so anything queued that still points at the
  // local one has to be rewritten before it's sent.

  // Matched strictly so that typed text (a custom item called "local-bread")
  // isn't mistaken for an id.
  static final _localId = RegExp(r'^local-[0-9a-f-]{8,}$');

  static bool isLocalId(Object? value) => value is String && _localId.hasMatch(value);

  static Future<void> saveServerId(String localId, String serverId) => setCache('idmap:$localId', serverId);

  /// Returns a copy of [value] with every already-synced local id replaced.
  static Future<dynamic> resolveIds(dynamic value) async {
    if (isLocalId(value)) return await getCache('idmap:$value') ?? value;
    if (value is List) return [for (final v in value) await resolveIds(v)];
    if (value is Map) {
      return <String, dynamic>{for (final e in value.entries) e.key as String: await resolveIds(e.value)};
    }
    return value;
  }

  /// True if [value] still refers to a record the server doesn't know yet.
  static bool hasLocalIds(dynamic value) {
    if (value is List) return value.any(hasLocalIds);
    if (value is Map) return value.values.any(hasLocalIds);
    return isLocalId(value);
  }

  // ---- Cached items (structured, for fast reads without JSON decode) ----

  static Future<void> replaceCachedItems(List<Map<String, dynamic>> items) async {
    final db = await instance;
    await db.transaction((txn) async {
      await txn.delete('cached_items');
      for (final item in items) {
        await txn.insert('cached_items', _itemRow(item));
      }
    });
  }

  static Future<List<Map<String, dynamic>>> readCachedItems() async {
    final db = await instance;
    final rows = await db.query('cached_items', orderBy: 'name ASC');
    // The whole record is kept alongside the columns.
    return [for (final r in rows) r['data'] == null ? r : Map<String, dynamic>.from(jsonDecode(r['data'] as String))];
  }

  static Map<String, Object?> _itemRow(Map<String, dynamic> item) => {
        'id': item['id'],
        'name': item['name'],
        'category': item['category'],
        'basePrice': double.parse(item['basePrice'].toString()),
        'sku': item['sku'],
        'barcode': item['barcode'],
        'data': jsonEncode(item),
      };

  static Future<void> addCachedItem(Map<String, dynamic> item) async {
    final db = await instance;
    await db.insert(
      'cached_items',
      _itemRow(item),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---- Cached inventory ----

  static Future<void> replaceCachedInventory(List<Map<String, dynamic>> batches) async {
    final db = await instance;
    await db.transaction((txn) async {
      await txn.delete('cached_inventory');
      for (final b in batches) {
        await txn.insert('cached_inventory', {
          'id': b['id'],
          'itemId': b['itemId'],
          'itemName': b['item']?['name'] ?? b['itemName'] ?? tr('Unknown item'),
          'batchNumber': b['batchNumber'],
          'purchasePrice': double.parse(b['purchasePrice'].toString()),
          'salesPrice': double.parse(b['salesPrice'].toString()),
          'stock': toNum(b['stock']),
          'expireDate': b['expireDate'],
          'updatedAt': DateTime.now().toIso8601String(),
        });
      }
    });
  }

  static Future<List<Map<String, dynamic>>> readCachedInventory() async {
    final db = await instance;
    return db.query('cached_inventory', orderBy: 'itemName ASC');
  }

  /// Restocks (or creates) a cached batch by (itemId, batchNumber) - the
  /// same upsert rule the backend enforces for real. Shared by both
  /// InventoryProvider.addStock and PurchasesProvider.record.
  static Future<void> upsertCachedInventoryFromPurchase({
    required String itemId,
    required String itemName,
    required String batchNumber,
    required double purchasePrice,
    required double salesPrice,
    required double quantity,
    DateTime? expireDate,
  }) async {
    final db = await instance;
    final existing = await db.query('cached_inventory', where: 'itemId = ? AND batchNumber = ?', whereArgs: [itemId, batchNumber]);

    if (existing.isNotEmpty) {
      final row = existing.first;
      await db.update(
        'cached_inventory',
        {
          'purchasePrice': purchasePrice,
          'salesPrice': salesPrice,
          'stock': roundQty(toNum(row['stock']) + quantity),
          'expireDate': expireDate?.toIso8601String() ?? row['expireDate'],
          'updatedAt': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    } else {
      await db.insert('cached_inventory', {
        'id': 'local-${DateTime.now().microsecondsSinceEpoch}',
        'itemId': itemId,
        'itemName': itemName,
        'batchNumber': batchNumber,
        'purchasePrice': purchasePrice,
        'salesPrice': salesPrice,
        'stock': quantity,
        'expireDate': expireDate?.toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
      });
    }
  }

  /// Deducts stock from cached batches, FIFO by expiry then creation
  /// order - mirrors the backend's checkout deduction so an offline sale
  /// updates the local view of stock immediately.
  static Future<void> deductCachedStockFifo(String itemId, double quantity) async {
    final db = await instance;
    final withExpiry = await db.query('cached_inventory',
        where: 'itemId = ? AND stock > 0 AND expireDate IS NOT NULL', whereArgs: [itemId], orderBy: 'expireDate ASC');
    final withoutExpiry = await db.query('cached_inventory',
        where: 'itemId = ? AND stock > 0 AND expireDate IS NULL', whereArgs: [itemId], orderBy: 'updatedAt ASC');
    final batches = [...withExpiry, ...withoutExpiry];

    var remaining = quantity;
    for (final batch in batches) {
      if (remaining <= 0) break;
      final stock = toNum(batch['stock']);
      final take = stock < remaining ? stock : remaining;
      await db.update('cached_inventory', {'stock': roundQty(stock - take)}, where: 'id = ?', whereArgs: [batch['id']]);
      remaining = roundQty(remaining - take);
    }
    // Note: unlike the backend, this doesn't throw if stock runs out -
    // an offline sale is allowed to proceed (the cashier can't do
    // anything else at that point); the real server-side checkout during
    // sync is what would catch a genuine oversell, surfaced on the Sync
    // Status screen if it happens.
  }

  /// Shows a stock change made offline right away, before the server has it.
  static Future<void> applyCachedStockChange(String inventoryId, double delta) async {
    final db = await instance;
    final rows = await db.query('cached_inventory', where: 'id = ?', whereArgs: [inventoryId]);
    if (rows.isEmpty) return;
    await db.update('cached_inventory', {'stock': roundQty(toNum(rows.first['stock']) + delta)}, where: 'id = ?', whereArgs: [inventoryId]);
  }

  /// Puts goods back in the saved inventory for a product, in its newest batch.
  static Future<void> addCachedStockForItem(String itemId, double quantity) async {
    final db = await instance;
    final rows = await db.query('cached_inventory', where: 'itemId = ?', whereArgs: [itemId], orderBy: 'updatedAt DESC', limit: 1);
    if (rows.isEmpty) return;
    await db.update('cached_inventory', {'stock': roundQty(toNum(rows.first['stock']) + quantity)}, where: 'id = ?', whereArgs: [rows.first['id']]);
  }

  // ---- Outbox ----

  static Future<void> enqueue({required String id, required String type, required Map<String, dynamic> payload}) async {
    final db = await instance;
    await db.insert('outbox', {
      'id': id,
      'type': type,
      'payload': jsonEncode(payload),
      'createdAt': DateTime.now().toIso8601String(),
      'status': 'pending',
      'errorMessage': null,
    });
  }

  /// Changes what a waiting item will send, such as a customer edited before it was ever sent.
  static Future<bool> amendOutbox(String id, Map<String, dynamic> payload) async {
    final db = await instance;
    final n = await db.update('outbox', {'payload': jsonEncode(payload)}, where: "id = ? AND status != 'done'", whereArgs: [id]);
    return n > 0;
  }

  static Future<Map<String, dynamic>?> readOutboxPayload(String id) async {
    final db = await instance;
    final rows = await db.query('outbox', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Map<String, dynamic>.from(jsonDecode(rows.first['payload'] as String));
  }

  static Future<List<Map<String, dynamic>>> readOutbox({String? status}) async {
    final db = await instance;
    return db.query('outbox', where: status != null ? 'status = ?' : null, whereArgs: status != null ? [status] : null, orderBy: 'createdAt ASC');
  }

  static Future<void> markOutboxDone(String id) async {
    final db = await instance;
    await db.delete('outbox', where: 'id = ?', whereArgs: [id]);
    await db.delete('local_sales', where: 'outboxId = ?', whereArgs: [id]);
  }

  static Future<void> markOutboxFailed(String id, String error) async {
    final db = await instance;
    await db.update('outbox', {'status': 'failed', 'errorMessage': error}, where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> retryOutbox(String id) async {
    final db = await instance;
    await db.update('outbox', {'status': 'pending', 'errorMessage': null}, where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> discardOutbox(String id) async {
    final db = await instance;
    await db.delete('outbox', where: 'id = ?', whereArgs: [id]);
    await db.delete('local_sales', where: 'outboxId = ?', whereArgs: [id]);
  }

  static Future<int> countByStatus(String status) async {
    final db = await instance;
    final result = await db.rawQuery('SELECT COUNT(*) as c FROM outbox WHERE status = ?', [status]);
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // ---- Local (offline) sales - shown in Transactions until synced ----

  static Future<void> saveLocalSale({required String id, required String outboxId, required Map<String, dynamic> payload}) async {
    final db = await instance;
    await db.insert('local_sales', {'id': id, 'outboxId': outboxId, 'payload': jsonEncode(payload), 'createdAt': DateTime.now().toIso8601String()});
  }

  static Future<List<Map<String, dynamic>>> readLocalSales() async {
    final db = await instance;
    final rows = await db.query('local_sales', orderBy: 'createdAt DESC');
    return rows.map((r) => Map<String, dynamic>.from(jsonDecode(r['payload'] as String))).toList();
  }

  // ---- Wipe everything (called on logout) ----

  static Future<void> clearAll() async {
    final db = await instance;
    await db.transaction((txn) async {
      await txn.delete('cached_items');
      await txn.delete('cached_inventory');
      await txn.delete('outbox');
      await txn.delete('local_sales');
    });
  }

  /// Wipes only the read-through display cache, never the outbox or
  /// local_sales (those represent real pending transactions). Safe to
  /// call unconditionally on logout.
  static Future<void> clearCachesOnly() async {
    final db = await instance;
    await db.transaction((txn) async {
      await txn.delete('cached_items');
      await txn.delete('cached_inventory');
      await txn.delete('cache', where: 'key IN (?, ?, ?)', whereArgs: ['business', 'lastSync', 'lastBackup']);
    });
  }
}
