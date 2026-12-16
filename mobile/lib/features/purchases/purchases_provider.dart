import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/purchase.dart';
import '../../core/models/numbers.dart';
import '../../core/offline/local_database.dart';
import '../../core/offline/connectivity_provider.dart';

const _uuid = Uuid();

class PurchaseLineInput {
  final String itemId;
  final String itemName;
  final String batchNumber;
  final double quantity;
  final double unitCost;
  final double salesPrice;
  final DateTime? expireDate;

  PurchaseLineInput({required this.itemId, required this.itemName, required this.batchNumber, required this.quantity, required this.unitCost, required this.salesPrice, this.expireDate});

  double get total => quantity * unitCost;
}

class PurchasesProvider extends ChangeNotifier {
  final ApiClient _api;
  final ConnectivityProvider _connectivity;
  PurchasesProvider(this._api, this._connectivity);

  List<Purchase> purchases = [];
  bool isLoading = false;

  Future<void> loadAll() async {
    isLoading = true;
    notifyListeners();
    try {
      final result = await _api.get('/purchases') as List;
      purchases = result.map((e) => Purchase.fromJson(e)).toList();
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> record({required String supplierId, required String supplierName, required List<PurchaseLineInput> lines}) async {
    final body = {
      'supplierId': supplierId,
      'items': lines.map((l) => {'itemId': l.itemId, 'batchNumber': l.batchNumber, 'quantity': jsonQty(l.quantity), 'unitCost': l.unitCost, 'salesPrice': l.salesPrice, if (l.expireDate != null) 'expireDate': l.expireDate!.toIso8601String()}).toList(),
    };

    final onlineBody = Map<String, dynamic>.from(await LocalDatabase.resolveIds(body));
    if (_connectivity.isOnline && !LocalDatabase.hasLocalIds(onlineBody)) {
      try {
        await _api.post('/purchases', body: onlineBody);
        await loadAll();
        return;
      } catch (e) {
        if (e is ApiException) rethrow;
      }
    }

    await LocalDatabase.enqueue(id: _uuid.v4(), type: 'CREATE_PURCHASE', payload: body);

    for (final line in lines) {
      await LocalDatabase.upsertCachedInventoryFromPurchase(itemId: line.itemId, itemName: line.itemName, batchNumber: line.batchNumber, purchasePrice: line.unitCost, salesPrice: line.salesPrice, quantity: line.quantity, expireDate: line.expireDate);
    }

    purchases = [Purchase(id: 'local-${_uuid.v4()}', supplierName: supplierName, totalAmount: lines.fold(0, (sum, l) => sum + l.total), createdAt: DateTime.now(), itemCount: lines.length), ...purchases];
    notifyListeners();
  }

  void reset() {
    purchases = [];
    notifyListeners();
  }
}
