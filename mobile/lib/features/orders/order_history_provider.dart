import '../../core/offline/returns_cache.dart';
import 'package:flutter/foundation.dart';
import '../../core/api/api_client.dart';
import '../../core/models/order.dart';
import '../../core/models/sale.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/local_database.dart';

class OrderHistoryProvider extends ChangeNotifier {
  final ApiClient _api;
  final ConnectivityProvider _connectivity;
  OrderHistoryProvider(this._api, this._connectivity);

  List<OrderSummary> orders = [];
  List<Sale> localPendingSales = [];

  /// With no connection: recent sales saved on this device, which can still be returned.
  List<Map<String, dynamic>> offlineRecent = [];
  bool isLoading = false;

  Future<void> loadCompleted() async {
    isLoading = true;
    notifyListeners();
    try {
      final localRows = await LocalDatabase.readLocalSales();
      localPendingSales = localRows.map((r) => Sale.fromLocalSale(
            tax: (r['tax'] as num?)?.toDouble() ?? 0,
            rounding: (r['rounding'] as num?)?.toDouble() ?? 0,
            taxInclusive: r['taxInclusive'] ?? true,
            id: r['id'],
            subtotal: double.parse(r['subtotal'].toString()),
            discount: double.parse(r['discount'].toString()),
            total: double.parse(r['total'].toString()),
            paidAmount: double.parse(r['paidAmount'].toString()),
            orderType: r['orderType'],
            tableLabel: r['tableLabel'],
            items: (r['items'] as List).map((e) => SaleLineItem.fromJson(Map<String, dynamic>.from(e))).toList(),
            createdAt: DateTime.tryParse(r['createdAt'] ?? ''),
            cashierName: r['cashierName'],
            customerName: r['customerName'],
            payments: (r['payments'] as List).map((e) => SalePayment(method: e['method'], amount: (e['amount'] as num).toDouble())).toList(),
          )).toList();

      if (_connectivity.isOnline) {
        final result = await _api.get('/orders', query: {'status': 'COMPLETED'}) as List;
        orders = result.map((e) => OrderSummary.fromJson(e)).toList();
        offlineRecent = [];
        // Kept for later, in case the connection goes.
        await ReturnsCache.refresh(_api);
      } else {
        offlineRecent = await ReturnsCache.recent();
      }
    } catch (_) {
      // keep showing whatever loaded so far
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<Sale> loadReceipt(String orderId) async {
    final local = localPendingSales.where((s) => s.id == orderId);
    if (local.isNotEmpty) return local.first;

    final order = Map<String, dynamic>.from(await _api.get('/orders/$orderId'));
    final sale = Map<String, dynamic>.from(order['sale']);
    sale['order'] = {'items': order['items'], 'tableLabel': order['tableLabel'], 'orderType': order['orderType'], 'staff': order['staff'], 'customer': order['customer']};
    return Sale.fromJson(sale);
  }

  void reset() {
    orders = [];
    localPendingSales = [];
    notifyListeners();
  }
}
