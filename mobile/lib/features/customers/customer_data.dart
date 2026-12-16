import 'dart:convert';
import '../../core/api/api_client.dart';
import '../../core/models/accounts.dart';
import '../../core/offline/local_database.dart';


Future<String?> _key(ApiClient api) async {
  try {
    return 'customers:${(await api.readUser())?['businessId']}';
  } catch (_) {
    return null;
  }
}

/// Changes one customer in the saved list, so a payment or a new customer made offline shows at once.
Future<void> changeSavedCustomers(ApiClient api, {Customer? add, String? id, double balanceChange = 0, Customer? replace}) async {
  try {
    final key = await _key(api);
    if (key == null) return;
    final saved = await LocalDatabase.getCache(key);
    final rows = saved == null ? <Map<String, dynamic>>[] : [for (final r in jsonDecode(saved) as List) Map<String, dynamic>.from(r)];
    if (add != null) rows.insert(0, add.toJson());
    if (id != null) {
      for (final r in rows) {
        if (r['id'] == id && replace != null) {
          r
            ..['name'] = replace.name
            ..['phone'] = replace.phone
            ..['email'] = replace.email;
        } else if (r['id'] == id) {
          r['balance'] = ((double.tryParse('${r['balance']}') ?? 0) + balanceChange).clamp(0, double.infinity);
        }
      }
    }
    await LocalDatabase.setCache(key, jsonEncode(rows));
  } catch (_) {
    // the list still works from the server
  }
}

/// The customer list, falling back to the copy saved on this device so one can
/// still be attached to a sale offline.
Future<List<Customer>> loadCustomers(ApiClient api) async {
  String? key;
  try {
    key = 'customers:${(await api.readUser())?['businessId']}';
  } catch (_) {
    // no saved session to key the copy by
  }
  try {
    final rows = await api.get('/customers') as List;
    final customers = [for (final r in rows) Customer.fromJson(Map<String, dynamic>.from(r))];
    try {
      if (key != null) await LocalDatabase.setCache(key, jsonEncode([for (final c in customers) c.toJson()]));
    } catch (_) {
      // the list still works without a saved copy
    }
    return customers;
  } catch (e) {
    String? saved;
    try {
      if (key != null) saved = await LocalDatabase.getCache(key);
    } catch (_) {}
    if (saved == null) rethrow;
    return [for (final r in jsonDecode(saved) as List) Customer.fromJson(Map<String, dynamic>.from(r))];
  }
}
