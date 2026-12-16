import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/supplier.dart';
import '../../core/offline/local_database.dart';
import '../../core/offline/connectivity_provider.dart';

const _uuid = Uuid();

class SuppliersProvider extends ChangeNotifier {
  final ApiClient _api;
  final ConnectivityProvider _connectivity;
  SuppliersProvider(this._api, this._connectivity);

  List<Supplier> suppliers = [];
  bool isLoading = false;

  Future<void> loadAll() async {
    isLoading = true;
    notifyListeners();
    try {
      final result = await _api.get('/suppliers') as List;
      suppliers = result.map((e) => Supplier.fromJson(e)).toList();
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> create({required String name, String? phone, String? email}) async {
    final body = {'name': name, if (phone != null && phone.isNotEmpty) 'phone': phone, if (email != null && email.isNotEmpty) 'email': email};

    if (_connectivity.isOnline) {
      try {
        final result = await _api.post('/suppliers', body: body);
        suppliers = [Supplier.fromJson(result), ...suppliers];
        notifyListeners();
        return;
      } catch (e) {
        if (e is ApiException) rethrow;
      }
    }

    // The outbox id doubles as the supplier's local id, so sync can map it.
    final localId = 'local-${_uuid.v4()}';
    await LocalDatabase.enqueue(id: localId, type: 'CREATE_SUPPLIER', payload: body);
    suppliers = [Supplier(id: localId, name: name, phone: phone, email: email), ...suppliers];
    notifyListeners();
  }

  void reset() {
    suppliers = [];
    notifyListeners();
  }
}
