import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/api/api_config.dart';

void main() {
  late HttpServer server;
  late List<String> log;
  var refreshAnswer = 200;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    log = [];
    refreshAnswer = 200;
    server = await HttpServer.bind('127.0.0.1', 0);
    ApiConfig.baseUrl = 'http://127.0.0.1:${server.port}/api/v1';
    server.listen((req) async {
      final auth = req.headers.value('authorization') ?? '';
      log.add('${req.method} ${req.uri.path} $auth');
      final body = await utf8.decoder.bind(req).join();
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path.endsWith('/auth/refresh')) {
        if (refreshAnswer == 200 && jsonDecode(body)['refreshToken'] == 'sid.old-secret') {
          req.response.write(jsonEncode({'accessToken': 'new-access', 'refreshToken': 'sid.new-secret'}));
        } else {
          req.response.statusCode = 401;
          req.response.write(jsonEncode({'message': 'Sign in again'}));
        }
      } else if (auth == 'Bearer new-access') {
        req.response.write(jsonEncode({'ok': true}));
      } else {
        req.response.statusCode = 401;
        req.response.write(jsonEncode({'message': 'expired'}));
      }
      await req.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('an expired token is renewed once and the request is sent again', () async {
    final api = ApiClient();
    await api.saveToken('expired');
    await api.saveRefresh('sid.old-secret', 'a@example.test');
    // Several requests failing together share one renewal.
    final results = await Future.wait([api.get('/items'), api.get('/customers'), api.post('/orders', body: {})]);
    expect(results.every((r) => r['ok'] == true), isTrue);
    expect(log.where((l) => l.contains('/auth/refresh')).length, 1);
    expect(await api.readToken(), 'new-access');
    // The next renewal uses the new refresh token, not the old one.
    await api.saveToken('expired-again');
    refreshAnswer = 200;
    await expectLater(api.get('/items'), throwsA(anything)); // old secret no longer accepted by this fake
  });

  test('when the session has really ended the user is signed out', () async {
    final api = ApiClient();
    var signedOut = false;
    api.onUnauthorized = () => signedOut = true;
    await api.saveToken('expired');
    await api.saveRefresh('sid.revoked', 'a@example.test');
    await expectLater(api.get('/items'), throwsA(anything));
    expect(signedOut, isTrue);
    expect(await api.refreshOwner(), isNull); // the dead token is dropped
  });

  test('without a renewal token nothing is attempted', () async {
    final api = ApiClient();
    await api.saveToken('expired');
    await expectLater(api.get('/items'), throwsA(anything));
    expect(log.where((l) => l.contains('/auth/refresh')), isEmpty);
  });
}
