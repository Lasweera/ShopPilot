import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Lets someone who has successfully logged in online at least once log
/// back in later with no connection at all.
///
/// Security approach: the plaintext password is NEVER stored. Each
/// successful online login records a salted hash (PBKDF2-style: many
/// rounds of SHA-256) of the password, plus the last-known session (JWT
/// + user profile) - all inside flutter_secure_storage (Keychain on iOS,
/// Keystore-backed EncryptedSharedPreferences on Android). An offline
/// login attempt recomputes the same hash and compares it - it can never
/// recover the original password from what's stored.
///
/// Known, deliberate limitation: this can't know about anything that
/// happened on the server after the last successful online login (e.g. a
/// password change elsewhere, or the account being deactivated). The
/// first real API call once back online corrects this automatically via
/// ApiClient.onUnauthorized if the cached session is no longer valid.
class OfflineAuthStore {
  static const _storage = FlutterSecureStorage();
  static const _iterations = 10000; // pure-Dart SHA-256 has no hardware acceleration - kept responsive, not maximal

  static String _credKey(String email) => 'offline_cred_${email.toLowerCase()}';
  static String _userKey(String email) => 'offline_user_${email.toLowerCase()}';
  static String _tokenKey(String email) => 'offline_token_${email.toLowerCase()}';

  static Future<void> rememberSuccessfulLogin({
    required String email,
    required String password,
    required Map<String, dynamic> user,
    required String token,
  }) async {
    final salt = _generateSalt();
    final hash = _hash(password, salt);
    await _storage.write(key: _credKey(email), value: '$salt:$hash');
    await _storage.write(key: _userKey(email), value: jsonEncode(user));
    await _storage.write(key: _tokenKey(email), value: token);
  }

  static Future<OfflineSession?> tryOfflineLogin({required String email, required String password}) async {
    final stored = await _storage.read(key: _credKey(email));
    if (stored == null) return null;

    final parts = stored.split(':');
    if (parts.length != 2) return null;
    final salt = parts[0];
    final expectedHash = parts[1];

    final actualHash = _hash(password, salt);
    if (actualHash != expectedHash) return null;

    final userJson = await _storage.read(key: _userKey(email));
    final token = await _storage.read(key: _tokenKey(email));
    if (userJson == null || token == null) return null;

    return OfflineSession(user: Map<String, dynamic>.from(jsonDecode(userJson)), token: token);
  }

  static Future<void> forget(String email) async {
    await _storage.delete(key: _credKey(email));
    await _storage.delete(key: _userKey(email));
    await _storage.delete(key: _tokenKey(email));
  }

  static String _generateSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64UrlEncode(bytes);
  }

  static String _hash(String password, String salt) {
    List<int> result = utf8.encode(password + salt);
    for (var i = 0; i < _iterations; i++) {
      result = sha256.convert(result).bytes;
    }
    return base64UrlEncode(result);
  }
}

class OfflineSession {
  final Map<String, dynamic> user;
  final String token;
  OfflineSession({required this.user, required this.token});
}
