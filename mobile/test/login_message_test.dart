import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async => null,
  );

  Future<String?> messageWhen(Future<http.Response> Function(http.Request) server) async {
    final auth = AuthProvider(ApiClient(), ConnectivityProvider());
    await http.runWithClient(() async {
      try {
        await auth.login('owner@example.test', 'some-password');
      } catch (_) {}
    }, () => MockClient(server));
    return auth.errorMessage;
  }

  test('a server that cannot be reached is not called a wrong password', () async {
    expect(await messageWhen((_) async => throw http.ClientException('Connection refused')), "Can't reach the server. Check your connection and try again.");
  });

  test('a password the server refuses still says so', () async {
    expect(await messageWhen((_) async => http.Response('{"message":"Invalid email or password"}', 401, headers: {'content-type': 'application/json'})), 'Invalid email or password');
  });
}
