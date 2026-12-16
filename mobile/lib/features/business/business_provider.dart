import '../../core/format.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../core/api/api_client.dart';
import '../../core/models/business.dart';
import '../../core/offline/local_database.dart';

class BusinessProvider extends ChangeNotifier {
  final ApiClient _api;
  BusinessProvider(this._api);

  Business? business;
  bool isLoading = false;

  /// The saved copy first, so receipts and checkout limits work offline,
  /// then whatever the server says now.
  Future<void> load() async {
    isLoading = true;
    notifyListeners();
    try {
      final cached = await LocalDatabase.getCache('business');
      if (cached != null) {
        business = Business.fromJson(Map<String, dynamic>.from(jsonDecode(cached)));
        AppFormat.dateOrder = business!.dateFormat;
        AppFormat.commas = business!.numberFormat == 'COMMA';
        notifyListeners();
      }
      await _store(await _api.get('/business/me'));
    } catch (_) {
      // offline: keep the saved copy
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// Simple or Advanced, and whether the AI helpers are on.
  Future<void> setProfile({String? category, String? timezone}) async {
    await _store(await _api.patch('/business/me', body: {if (category != null) 'shopCategory': category, if (timezone != null) 'timezone': timezone}));
    notifyListeners();
  }

  Future<void> setMode({bool? advanced, bool? ai, String? oversell, bool? negativeStock}) async {
    await _store(await _api.patch('/business/me', body: {if (advanced != null) 'advancedMode': advanced, if (ai != null) 'aiFeatures': ai, if (oversell != null) 'oversellPolicy': oversell, if (negativeStock != null) 'allowNegativeStock': negativeStock}));
    notifyListeners();
  }

  Future<void> update({
    String? name,
    String? logoBase64,
    String? address,
    String? phone,
    String? receiptFooter,
    int? cashierMaxDiscountPercent,
    bool? cashierCanAddCustomItem,
    bool? cashierCanRefund,
    bool? cashierCanSellOnCredit,
    Map<String, dynamic>? money,
  }) async {
    await _store(await _api.patch('/business/me', body: {
      if (name != null) 'name': name,
      if (logoBase64 != null) 'logoBase64': logoBase64,
      if (address != null) 'address': address,
      if (phone != null) 'phone': phone,
      if (receiptFooter != null) 'receiptFooter': receiptFooter,
      if (cashierMaxDiscountPercent != null) 'cashierMaxDiscountPercent': cashierMaxDiscountPercent,
      if (cashierCanAddCustomItem != null) 'cashierCanAddCustomItem': cashierCanAddCustomItem,
      if (cashierCanRefund != null) 'cashierCanRefund': cashierCanRefund,
      if (cashierCanSellOnCredit != null) 'cashierCanSellOnCredit': cashierCanSellOnCredit,
      ...?money,
    }));
    notifyListeners();
  }

  Future<void> _store(dynamic result) async {
    final json = Map<String, dynamic>.from(result);
    business = Business.fromJson(json);
    AppFormat.dateOrder = business!.dateFormat;
    AppFormat.commas = business!.numberFormat == 'COMMA';
    await LocalDatabase.setCache('business', jsonEncode(json));
  }

  void reset() {
    business = null;
    notifyListeners();
  }
}
