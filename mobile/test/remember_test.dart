import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async {
      final key = (call.arguments as Map)['key'] as String;
      if (call.method == 'write') store[key] = (call.arguments as Map)['value'] as String;
      if (call.method == 'delete') store.remove(key);
      return call.method == 'read' ? store[key] : null;
    },
  );
  final api = ApiClient();
  Future<bool> restore() => AuthProvider(api, ConnectivityProvider()).tryRestoreSession();

  test('stays logged in by default, and not when unticked', () async {
    await api.saveToken('t');
    await api.saveUser({'role': 'OWNER'});
    expect(await restore(), isTrue);
    await api.saveRemember(false);
    expect(await restore(), isFalse);
    expect(await api.readToken(), isNull);
    expect(await api.readUser(), isNull);
  });
}
