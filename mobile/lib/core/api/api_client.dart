import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:uuid/uuid.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api_config.dart';
import 'api_exception.dart';
import '../i18n.dart';

// How long to wait for a response before giving up. Without this, an
// unreachable network (e.g. wifi connected but no real internet) can
// hang for the OS's own default timeout - often 30-60+ seconds - before
// Dart even gets a chance to fail and fall back to the local cache.
// Kept short (4s) since the app is designed to fall back to cache fast.
// How long to wait for a response before giving up. This is NOT what
// detects "offline" anymore - ConnectivityProvider's DNS reachability
// probe handles that separately and quickly. This timeout only needs to
// tolerate a genuinely slow-but-working server, which matters here
// because free-tier hosts (Render's free/hobby tier included) spin the
// service down after inactivity and can take 20-40+ seconds to wake up
// on the first request after a while. A short timeout would misread
// that as "offline" and fall back to cache even though the server is
// actually about to respond. If you move to an always-on host later,
// this can safely come back down.
const _requestTimeout = Duration(seconds: 45);

/// Compares this device's clock with the server's, using the time every answer carries.
class ClockCheck {
  /// Seconds the device is ahead of the server (negative: behind). Null until the server has answered.
  static int? skewSeconds;

  static bool get isWrong => skewSeconds != null && skewSeconds!.abs() > 300;

  static void note(String? serverMillis) {
    final server = int.tryParse(serverMillis ?? '');
    if (server != null) skewSeconds = ((DateTime.now().millisecondsSinceEpoch - server) / 1000).round();
  }
}

class ApiClient {
  final _storage = const FlutterSecureStorage();
  static const _tokenKey = 'access_token';
  static const _userKey = 'current_user';
  static const _rememberKey = 'remember_me';
  static const _refreshKey = 'refresh_token';
  static const _refreshEmailKey = 'refresh_email';

  // Fired whenever an AUTHENTICATED request comes back 401 (expired/invalid
  // token). main.dart wires this to log the user out and return them to
  // Login. Login/register requests never trigger this - see post()/_handle.
  void Function()? onUnauthorized;
  /// Called after something that moves cash went through (a sale, a refund, an expense, a shift change).
  void Function()? onCashChanged;
  static final _moveCash = RegExp(r'^/(orders/[^/]+/checkout|returns|expenses|shifts/(open|close|cash)|customers/[^/]+/payments|special-orders.*)$');

  /// Called when the server says the licence no longer allows this.
  void Function()? onLicenseBlocked;

  /// Made up once per install, so the owner can see and block devices.
  Future<String> deviceId() async {
    var id = await _storage.read(key: 'device_id');
    if (id == null) await _storage.write(key: 'device_id', value: id = const Uuid().v4());
    return id;
  }

  String get deviceName {
    if (kIsWeb) return 'Web browser';
    final system = Platform.operatingSystem;
    final name = '${system[0].toUpperCase()}${system.substring(1)}';
    try {
      // Android reports "localhost"; computers report their own name.
      final host = Platform.localHostname;
      if (host.isNotEmpty && host != 'localhost') return '$name $host'.replaceAll(RegExp(r'[^ -~]'), '?');
    } catch (_) {}
    return name;
  }

  /// Whether the login should survive closing the app. On unless unticked.
  Future<void> saveRemember(bool value) => _storage.write(key: _rememberKey, value: '$value');
  Future<bool> readRemember() async => await _storage.read(key: _rememberKey) != 'false';

  Future<void> saveToken(String token) => _storage.write(key: _tokenKey, value: token);
  Future<String?> readToken() => _storage.read(key: _tokenKey);
  Future<void> clearToken() async {
    await _storage.delete(key: _tokenKey);
    await clearRefresh();
  }

  /// The long-lived token that trades for a new short one, kept with whose it is.
  Future<void> saveRefresh(String token, String email) async {
    await _storage.write(key: _refreshKey, value: token);
    await _storage.write(key: _refreshEmailKey, value: email);
  }

  Future<String?> refreshOwner() => _storage.read(key: _refreshEmailKey);

  Future<void> clearRefresh() async {
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _refreshEmailKey);
  }

  Future<bool>? _refreshing;

  /// Gets a new access token. Many requests failing at once share one attempt. False when it
  /// could not (offline, or the session was ended).
  Future<bool> _refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    final refresh = await _storage.read(key: _refreshKey);
    if (refresh == null) return false;
    try {
      final r = await http.post(Uri.parse('${ApiConfig.baseUrl}/auth/refresh'), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'refreshToken': refresh})).timeout(_requestTimeout);
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body);
        await saveToken(j['accessToken']);
        await _storage.write(key: _refreshKey, value: j['refreshToken']);
        return true;
      }
      // Refused means the session really ended; no answer means try again later.
      if (r.statusCode == 401) await clearRefresh();
    } catch (_) {
      // offline: keep what we have
    }
    return false;
  }

  /// Sends a request; on a 401 renews the token once and sends it again.
  Future<http.Response> _send(Future<http.Response> Function() send, {bool auth = true}) async {
    final r = await send();
    if (r.statusCode == 401 && auth && await _refresh()) return send();
    return r;
  }

  Future<void> saveUser(Map<String, dynamic> user) => _storage.write(key: _userKey, value: jsonEncode(user));
  Future<void> clearUser() => _storage.delete(key: _userKey);
  Future<Map<String, dynamic>?> readUser() async {
    final raw = await _storage.read(key: _userKey);
    if (raw == null) return null;
    return Map<String, dynamic>.from(jsonDecode(raw));
  }

  Future<Map<String, String>> _headers({bool auth = true}) async {
    final headers = {'Content-Type': 'application/json'};
    if (auth) {
      final token = await readToken();
      if (token != null) {
        headers['Authorization'] = 'Bearer $token';
        headers['X-Device-Id'] = await deviceId();
        headers['X-App-Version'] = ApiConfig.appVersion;
        headers['X-Device-Name'] = deviceName;
      headers['X-Device-Time'] = '${DateTime.now().millisecondsSinceEpoch}';
      }
    }
    return headers;
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: query);
    final response = await _send(() async => http.get(uri, headers: await _headers()).timeout(_requestTimeout));
    return _handle(response);
  }

  Future<dynamic> post(String path, {Map<String, dynamic>? body, bool auth = true}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final response = await _send(() async => http.post(uri, headers: await _headers(auth: auth), body: jsonEncode(body ?? {})).timeout(_requestTimeout), auth: auth);
    // A request made WITHOUT a token (login/register) can never have an
    // "expired session" - there was no session. Its 401 just means bad
    // credentials, and should surface as that real message.
    final result = _handle(response, isAuthRequest: auth);
    if (_moveCash.hasMatch(path)) onCashChanged?.call();
    return result;
  }

  /// Runs a long import or export on the server in the background and waits for its answer,
  /// so a slow one is not cut off by the request timeout.
  Future<dynamic> inBackground(String path, {Map<String, dynamic>? body, Map<String, String>? query, Duration every = const Duration(seconds: 2)}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: query);
    final response = await _send(() async {
      final headers = {...await _headers(), 'X-Background': '1'};
      return (body == null ? http.get(uri, headers: headers) : http.post(uri, headers: headers, body: jsonEncode(body))).timeout(const Duration(seconds: 90));
    });
    final started = _handle(response);
    // A server from before background jobs just answers with the result.
    if (started is! Map || started['jobId'] == null) return started;
    final until = DateTime.now().add(const Duration(minutes: 30));
    while (DateTime.now().isBefore(until)) {
      await Future<void>.delayed(every);
      final job = await get('/jobs/${started['jobId']}');
      if (job['status'] == 'DONE') return job['result'];
      if (job['status'] == 'FAILED') throw ApiException(400, job['error'] as String? ?? 'It could not be finished. Try again.');
    }
    throw ApiException(0, 'This is taking longer than expected. Check again in a while.');
  }

  /// For a body already written as JSON that may take a long while to apply.
  Future<dynamic> upload(String path, String json) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final response = await _send(() async => http.post(uri, headers: await _headers(), body: utf8.encode(json)).timeout(const Duration(minutes: 5)));
    return _handle(response);
  }

  Future<dynamic> patch(String path, {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final response = await _send(() async => http.patch(uri, headers: await _headers(), body: jsonEncode(body ?? {})).timeout(_requestTimeout));
    return _handle(response);
  }

  Future<dynamic> delete(String path, {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final response = await _send(() async => http.delete(uri, headers: await _headers(), body: body != null ? jsonEncode(body) : null).timeout(_requestTimeout));
    return _handle(response);
  }

  dynamic _handle(http.Response response, {bool isAuthRequest = true}) {
    ClockCheck.note(response.headers['x-server-time']);
    final isJson = response.headers['content-type']?.contains('application/json') ?? false;
    final decoded = isJson && response.body.isNotEmpty ? jsonDecode(response.body) : null;

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    String message = tr('Something went wrong ({0})', [response.statusCode]);
    if (decoded is Map && decoded['message'] != null) {
      final m = decoded['message'];
      message = m is List ? m.join(', ') : m.toString();
    }

    if (response.statusCode == 401 && isAuthRequest) {
      onUnauthorized?.call();
      throw ApiException(401, tr('Your session has expired. Please log in again.'));
    }

    final approval = decoded is Map ? decoded['approvalType'] : null;
    final code = decoded is Map ? decoded['code'] as String? : null;
    if (response.statusCode == 403 && code != null && (code.startsWith('LICENSE_') || code == 'DEVICE_LIMIT')) onLicenseBlocked?.call();
    throw ApiException(response.statusCode, message, approvalType: approval as String?, approvalAmount: approval == null ? 0 : (decoded['approvalAmount'] as num).toDouble(), code: code);
  }
}
