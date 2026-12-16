import 'dart:convert';
import '../api/api_client.dart';
import 'local_database.dart';

/// Recent sales and what can still come back from each, kept on the device so a return can be
/// taken with no connection. The server stays the judge: it checks the return again when it arrives.
class ReturnsCache {
  static const _key = 'recent_returnables';

  /// Replaces the saved list with what the server says now. Quietly does nothing if it can't be reached.
  static Future<void> refresh(ApiClient api) async {
    try {
      final rows = await api.get('/returns/recent') as List;
      await LocalDatabase.setCache(_key, jsonEncode(rows));
    } catch (_) {
      // the old list stands
    }
  }

  static Future<List<Map<String, dynamic>>> recent() async {
    final saved = await LocalDatabase.getCache(_key);
    if (saved == null) return [];
    return [for (final r in jsonDecode(saved) as List) Map<String, dynamic>.from(r)];
  }

  static Future<Map<String, dynamic>?> find(String orderId) async => (await recent()).where((r) => r['orderId'] == orderId).firstOrNull;

  /// Records a return made offline, so the same goods can't be taken back twice before it is sent.
  static Future<void> applyReturn(String orderId, {required Map<String, double> quantities, required double amount, required String method, required String reason}) async {
    final all = await recent();
    final sale = all.where((r) => r['orderId'] == orderId).firstOrNull;
    if (sale == null) return;
    for (final line in sale['lines'] as List) {
      final q = quantities[line['orderItemId']];
      if (q != null && q > 0) line['returned'] = ((line['returned'] as num) + q).toDouble();
    }
    sale['refunded'] = ((sale['refunded'] as num) + amount).toDouble();
    if (method == 'CREDIT') sale['onAccount'] = ((sale['onAccount'] as num) - amount).clamp(0, double.infinity).toDouble();
    (sale['returns'] as List).add({'id': 'offline', 'total': amount, 'reason': reason, 'refundMethod': method, 'userName': null, 'createdAt': DateTime.now().toIso8601String()});
    await LocalDatabase.setCache(_key, jsonEncode(all));
  }
}
