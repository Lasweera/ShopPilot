import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/inventory_batch.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/local_database.dart';
import '../../core/i18n.dart';

const _uuid = Uuid();

class InventoryProvider extends ChangeNotifier {
  final ApiClient _api;
  final ConnectivityProvider _connectivity;
  InventoryProvider(this._api, this._connectivity);

  List<InventoryBatch> batches = [];
  bool isLoading = false;

  Future<void> loadAll() async {
    final cachedRows = await LocalDatabase.readCachedInventory();
    if (cachedRows.isNotEmpty) {
      batches = cachedRows
          .map((r) => InventoryBatch(
                id: r['id'] as String,
                itemId: r['itemId'] as String,
                itemName: r['itemName'] as String,
                batchNumber: r['batchNumber'] as String,
                purchasePrice: r['purchasePrice'] as double,
                salesPrice: r['salesPrice'] as double,
                stock: toNum(r['stock']),
                expireDate: r['expireDate'] != null ? DateTime.tryParse(r['expireDate'] as String) : null,
              ))
          .toList();
      notifyListeners();
    } else {
      isLoading = true;
      notifyListeners();
    }

    if (_connectivity.isOnline) {
      try {
        final result = await _api.get('/inventory') as List;
        batches = result.map((e) => InventoryBatch.fromJson(e)).toList();
        await LocalDatabase.replaceCachedInventory(result.cast<Map<String, dynamic>>());
      } catch (_) {
        // keep showing cache
      }
    }
    isLoading = false;
    notifyListeners();
  }

  Future<void> addStock({
    required String itemId,
    required String batchNumber,
    required double purchasePrice,
    required double salesPrice,
    required double stock,
    List<String> serials = const [],
    DateTime? expireDate,
  }) async {
    final body = {
      'itemId': itemId,
      'batchNumber': batchNumber,
      'purchasePrice': purchasePrice,
      'salesPrice': salesPrice,
      'stock': jsonQty(stock),
      if (serials.isNotEmpty) 'serials': serials,
      if (expireDate != null) 'expireDate': expireDate.toIso8601String(),
    };

    final onlineBody = Map<String, dynamic>.from(await LocalDatabase.resolveIds(body));
    if (_connectivity.isOnline && !LocalDatabase.hasLocalIds(onlineBody)) {
      try {
        await _api.post('/inventory', body: onlineBody);
        await loadAll();
        return;
      } catch (e) {
        if (e is ApiException && !e.isRetryable) rethrow;
      }
    }

    await LocalDatabase.enqueue(id: _uuid.v4(), type: 'CREATE_INVENTORY', payload: body);

    final matchingItemName = batches.firstWhere((b) => b.itemId == itemId, orElse: () => InventoryBatch(id: '', itemId: itemId, itemName: tr('Item'), batchNumber: '', purchasePrice: 0, salesPrice: 0, stock: 0)).itemName;
    await LocalDatabase.upsertCachedInventoryFromPurchase(
      itemId: itemId,
      itemName: matchingItemName,
      batchNumber: batchNumber,
      purchasePrice: purchasePrice,
      salesPrice: salesPrice,
      quantity: stock,
      expireDate: expireDate,
    );

    final cached = await LocalDatabase.readCachedInventory();
    batches = cached
        .map((row) => InventoryBatch(
              id: row['id'] as String,
              itemId: row['itemId'] as String,
              itemName: row['itemName'] as String,
              batchNumber: row['batchNumber'] as String,
              purchasePrice: row['purchasePrice'] as double,
              salesPrice: row['salesPrice'] as double,
              stock: toNum(row['stock']),
              expireDate: row['expireDate'] != null ? DateTime.tryParse(row['expireDate'] as String) : null,
            ))
        .toList();
    notifyListeners();
  }

  double stockFor(Item item) => batches.where((b) => b.itemId == item.id).fold(0, (sum, b) => roundQty(sum + b.stock));

  List<InventoryBatch> get lowStockBatches => batches.where((b) => b.isLowStock).toList();
  List<InventoryBatch> get expiringSoonBatches => batches.where((b) => b.isExpiringSoon).toList();

  void reset() {
    batches = [];
    notifyListeners();
  }
}
