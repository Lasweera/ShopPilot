import 'package:flutter/foundation.dart';
import '../../core/api/api_client.dart';
import '../../core/models/staff.dart';

class StaffProvider extends ChangeNotifier {
  final ApiClient _api;
  StaffProvider(this._api);

  List<StaffMember> staff = [];
  /// Roles the owner made.
  List<Map<String, dynamic>> roles = [];
  bool isLoading = false;

  Future<void> loadAll() async {
    isLoading = true;
    notifyListeners();
    try {
      final result = await _api.get('/staff') as List;
      staff = result.map((e) => StaffMember.fromJson(e)).toList();
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadRoles() async {
    try {
      roles = [for (final r in await _api.get('/staff-roles') as List) Map<String, dynamic>.from(r)];
    } catch (_) {
      // the list of people still works
    }
    notifyListeners();
  }

  Future<void> saveRole(String? id, Map<String, dynamic> body) async {
    if (id == null) {
      await _api.post('/staff-roles', body: body);
    } else {
      await _api.patch('/staff-roles/$id', body: body);
    }
    await loadRoles();
  }

  Future<void> removeRole(String id) async {
    await _api.delete('/staff-roles/$id');
    await loadRoles();
  }

  /// A role is either a plain one ('CASHIER') or one the owner made ('R:<id>').
  Map<String, dynamic> _roleBody(String role) {
    if (!role.startsWith('R:')) return {'role': role};
    final made = roles.firstWhere((r) => r['id'] == role.substring(2));
    return {'role': made['baseRole'], 'staffRoleId': made['id']};
  }

  Future<Map<String, dynamic>> invite({required String name, required String email, required String role}) async {
    final result = await _api.post('/staff/invite', body: {'name': name, 'email': email, ..._roleBody(role)});
    await loadAll();
    return Map<String, dynamic>.from(result);
  }

  Future<void> updateRole(String userId, String role) async {
    await _api.patch('/staff/$userId/role', body: _roleBody(role));
    await loadAll();
  }

  Future<void> setActive(String userId, bool isActive) async {
    await _api.patch('/staff/$userId/${isActive ? 'activate' : 'deactivate'}');
    await loadAll();
  }

  Future<void> remove(String userId) async {
    await _api.delete('/staff/$userId');
    await loadAll();
  }

  void reset() {
    staff = [];
    notifyListeners();
  }
}
