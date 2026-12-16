import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../api/api_client.dart';
import '../offline/local_database.dart';
import 'license.dart';

/// Where the shop stands with its ShopPilot licence.
///
/// A key already on the device keeps working offline, as long as its signature
/// checks out and it is for this business. The server is asked whenever there is
/// a connection, so a suspension reaches the device at its next check.
class LicenseProvider extends ChangeNotifier {
  final ApiClient _api;
  LicenseProvider(this._api);

  String _businessId = '';
  Map<String, dynamic>? status;
  bool loading = false;

  String get state => (status?['state'] as String?) ?? 'NONE';
  bool get required => status?['required'] == true;
  Map<String, dynamic>? get order => status?['order'] == null ? null : Map<String, dynamic>.from(status!['order']);
  Map<String, dynamic>? get license => status?['license'] == null ? null : Map<String, dynamic>.from(status!['license']);
  Map<String, dynamic> get bank => Map<String, dynamic>.from(status?['bank'] ?? {});
  List<Map<String, dynamic>> get devices => [for (final d in (status?['devices'] as List? ?? [])) Map<String, dynamic>.from(d)];

  /// The key on this device, if it is genuine and for this business.
  LicenseClaims? get claims {
    final key = license?['key'];
    final c = key is String ? readLicenseKey(key) : null;
    return c != null && c.businessId == _businessId ? c : null;
  }

  /// True when shop work must wait for a licence. Unknown (nothing heard yet) is not locked:
  /// the server refuses the work anyway.
  bool get locked => status != null && required && claims == null;

  String _cacheKey() => 'license:$_businessId';

  Future<void> load(String businessId) async {
    _businessId = businessId;
    loading = true;
    notifyListeners();
    try {
      final cached = await LocalDatabase.getCache(_cacheKey());
      if (cached != null) {
        status = Map<String, dynamic>.from(jsonDecode(cached));
        notifyListeners();
      }
      await refresh();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Asks the server; keeps the saved copy when it can't be reached.
  Future<void> refresh() async {
    try {
      await _store(await _api.get('/license/status'));
    } catch (_) {
      // offline: the saved key stands
    }
    notifyListeners();
  }

  Future<void> createOrder(String planCode) async => _store(await _api.post('/license/orders', body: {'planCode': planCode}));

  Future<void> submitPayment(String orderId, Map<String, dynamic> body) async => _store(await _api.post('/license/orders/$orderId/payment', body: body));

  Future<void> activate(String key) async => _store(await _api.post('/license/activate', body: {'key': key.trim()}));

  Future<void> releaseDevice(String id) async => _store(await _api.post('/license/devices/$id/release'));

  Future<List<Map<String, dynamic>>> plans() async => [for (final p in await _api.get('/license/plans') as List) Map<String, dynamic>.from(p)];

  Future<void> _store(dynamic json) async {
    status = Map<String, dynamic>.from(json);
    if (_businessId.isNotEmpty) await LocalDatabase.setCache(_cacheKey(), jsonEncode(status));
    notifyListeners();
  }

  void reset() {
    status = null;
    _businessId = '';
    notifyListeners();
  }
}
