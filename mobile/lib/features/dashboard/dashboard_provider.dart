import 'package:flutter/foundation.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/inventory_batch.dart';
import '../../core/i18n.dart';

class DaySales {
  final DateTime day;
  final int count;
  final double revenue;
  final double discount;
  final double refunds;
  final Map<String, double> byMethod;
  DaySales({required this.day, required this.count, required this.revenue, this.discount = 0, this.refunds = 0, this.byMethod = const {}});

  /// Sales less the money given back that day.
  double get net => revenue - refunds;

  double get average => count == 0 ? 0 : revenue / count;
}

/// The figures behind the dashboard: a week of daily totals plus stock alerts.
class DashboardProvider extends ChangeNotifier {
  final ApiClient _api;
  DashboardProvider(this._api);

  bool isLoading = false;
  String? error;

  /// Oldest first; the last one is today. Empty until loaded.
  List<DaySales> week = [];
  List<InventoryBatch> lowStock = [];
  List<InventoryBatch> expiringSoon = [];

  DaySales? get today => week.isEmpty ? null : week.last;
  DaySales? get yesterday => week.length < 2 ? null : week[week.length - 2];

  Future<DaySales> _day(DateTime day) async {
    final next = DateTime(day.year, day.month, day.day + 1);
    final from = day.toUtc().toIso8601String();
    final to = next.subtract(const Duration(milliseconds: 1)).toUtc().toIso8601String();
    final r = await _api.get('/reports/sales-summary', query: {'from': from, 'to': to}) as Map<String, dynamic>;
    double number(Object? v) => double.parse((v ?? 0).toString());
    return DaySales(
      day: day,
      count: r['totalSales'] ?? 0,
      revenue: number(r['totalRevenue']),
      discount: number(r['totalDiscount']),
      refunds: number(r['totalRefunds']),
      byMethod: Map<String, dynamic>.from(r['revenueByPaymentMethod'] ?? {}).map((k, v) => MapEntry(k, number(v))),
    );
  }

  /// Today's sales less what the goods cost; null when it can't be had.
  double? grossProfit;

  Future<void> _loadProfit(DateTime day) async {
    try {
      final r = await _api.get('/reports/analysis', query: {'from': day.toUtc().toIso8601String(), 'tzOffset': '${day.timeZoneOffset.inMinutes}'}) as Map;
      grossProfit = double.tryParse('${r['profit']['grossProfit']}');
    } catch (_) {
      grossProfit = null;
    }
  }

  Future<List<InventoryBatch>> _batches(String path) async => (await _api.get(path) as List).map((e) => InventoryBatch.fromJson(e)).toList();

  Future<void> load() async {
    isLoading = true;
    error = null;
    notifyListeners();
    try {
      final now = DateTime.now();
      final days = Future.wait([for (var ago = 6; ago >= 0; ago--) _day(DateTime(now.year, now.month, now.day - ago))]);
      final alerts = Future.wait([_batches('/reports/low-stock'), _batches('/reports/expiring-soon')]);
      await _loadProfit(DateTime(now.year, now.month, now.day));
      final results = await Future.wait<Object>([days, alerts]);
      week = results[0] as List<DaySales>;
      final stock = results[1] as List<List<InventoryBatch>>;
      lowStock = stock[0];
      expiringSoon = stock[1];
    } catch (e) {
      error = e is ApiException ? e.message : tr('Check your internet connection and try again.');
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  void reset() {
    week = [];
    lowStock = [];
    expiringSoon = [];
    grossProfit = null;
    error = null;
    notifyListeners();
  }
}
