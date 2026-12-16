import 'package:flutter/foundation.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/offline_auth_store.dart';
import '../../core/offline/device_branding_store.dart';
import '../../core/i18n.dart';

class AuthProvider extends ChangeNotifier {
  final ApiClient _api;
  final ConnectivityProvider _connectivity;
  AuthProvider(this._api, this._connectivity);

  bool isLoading = false;
  String? errorMessage;
  Map<String, dynamic>? currentUser;
  bool isOfflineSession = false;

  bool get isLoggedIn => currentUser != null;
  String get role => (currentUser?['role'] ?? 'CASHIER') as String;

  Future<bool> tryRestoreSession() async {
    final token = await _api.readToken();
    if (token == null) return false;
    if (!await _api.readRemember()) {
      // Only the login goes; sales still waiting to sync stay on the device.
      await _api.clearToken();
      await _api.clearUser();
      return false;
    }
    final user = await _api.readUser();
    if (user != null) {
      currentUser = user;
      notifyListeners();
    }
    return true;
  }

  Future<void> login(String email, String password, {bool remember = true, String? code}) async {
    final normalizedEmail = email.trim().toLowerCase();
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      var serverUnreachable = false;
      if (_connectivity.isOnline) {
        try {
          final result = await _api.post('/auth/login', body: {'email': normalizedEmail, 'password': password, if (code != null) 'code': code, 'deviceId': await _api.deviceId(), 'deviceName': _api.deviceName}, auth: false);
          final token = result['accessToken'] as String;
          currentUser = Map<String, dynamic>.from(result['user']);
          isOfflineSession = false;
          await _api.saveToken(token);
          if (result['refreshToken'] is String) await _api.saveRefresh(result['refreshToken'], normalizedEmail);
          await _api.saveUser(currentUser!);
          await _api.saveRemember(remember);
          // Someone with two-step sign-in on must sign in online every time: a saved password alone would skip the code.
          if (currentUser!['mfaEnabled'] != true) await OfflineAuthStore.rememberSuccessfulLogin(email: normalizedEmail, password: password, user: currentUser!, token: token);
          await _rememberDeviceBranding();
          return;
        } on ApiException {
          rethrow;
        } catch (_) {
          // network-layer failure despite isOnline reading true - fall through to offline check
          serverUnreachable = true;
        }
      }

      final offlineSession = await OfflineAuthStore.tryOfflineLogin(email: normalizedEmail, password: password);
      if (offlineSession == null) {
        // The server never answered, so nothing is known about the password.
        if (serverUnreachable) throw ApiException(0, tr('Can\'t reach the server. Check your connection and try again.'));
        throw ApiException(
          401,
          _connectivity.isOnline
              ? tr('Invalid email or password.')
              : tr('You\'re offline and this device doesn\'t have a saved login for that account yet. Connect to the internet to log in for the first time.'),
        );
      }
      currentUser = offlineSession.user;
      isOfflineSession = true;
      // A renewal token belongs to whoever signed in online; it is not borrowed by someone else.
      if (await _api.refreshOwner() != normalizedEmail) await _api.clearRefresh();
      await _api.saveRemember(remember);
      await _api.saveToken(offlineSession.token);
      await _api.saveUser(currentUser!);
    } catch (e) {
      errorMessage = e.toString();
      rethrow;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> register({
    required String businessName,
    required String name,
    required String email,
    required String password,
    String? logoBase64,
  }) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      if (!_connectivity.isOnline) {
        throw ApiException(0, tr('Registering a new business requires an internet connection.'));
      }
      final normalizedEmail = email.trim().toLowerCase();
      final result = await _api.post(
        '/auth/register',
        body: {
          'businessName': businessName,
          'name': name,
          'email': normalizedEmail,
          'password': password,
          'deviceId': await _api.deviceId(),
          'deviceName': _api.deviceName,
          if (logoBase64 != null) 'logoBase64': logoBase64,
        },
        auth: false,
      );
      final token = result['accessToken'] as String;
      currentUser = Map<String, dynamic>.from(result['user']);
      isOfflineSession = false;
      await _api.saveToken(token);
      if (result['refreshToken'] is String) await _api.saveRefresh(result['refreshToken'], normalizedEmail);
      await _api.saveUser(currentUser!);
      await _api.saveRemember(true);
      await OfflineAuthStore.rememberSuccessfulLogin(email: normalizedEmail, password: password, user: currentUser!, token: token);
      await _rememberDeviceBranding();
    } catch (e) {
      errorMessage = e.toString();
      rethrow;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshProfile() async {
    if (!_connectivity.isOnline) return;
    try {
      final result = await _api.get('/auth/me');
      currentUser = {...?currentUser, ...Map<String, dynamic>.from(result)};
      await _api.saveUser(currentUser!);
      notifyListeners();
    } catch (_) {
      // best-effort - keep showing whatever's cached
    }
  }

  Future<void> updateProfile({String? name, String? avatarBase64}) async {
    final result = await _api.patch('/auth/me', body: {
      if (name != null) 'name': name,
      if (avatarBase64 != null) 'avatarBase64': avatarBase64,
    });
    currentUser = {...?currentUser, ...Map<String, dynamic>.from(result)};
    await _api.saveUser(currentUser!);
    notifyListeners();
  }

  Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    await _api.patch('/auth/change-password', body: {'currentPassword': currentPassword, 'newPassword': newPassword});
    final email = currentUser?['email'] as String?;
    if (email != null) {
      final token = await _api.readToken();
      if (token != null) {
        await OfflineAuthStore.rememberSuccessfulLogin(email: email, password: newPassword, user: currentUser!, token: token);
      }
    }
  }

  Future<void> deleteAccount({required String password}) async {
    await _api.delete('/auth/me', body: {'password': password});
  }

  Future<void> _rememberDeviceBranding() async {
    final user = currentUser;
    if (user == null) return;
    await DeviceBrandingStore.remember(
      businessName: (user['businessName'] as String?) ?? tr('Your business'),
      businessLogoBase64: user['businessLogoBase64'] as String?,
      lastEmail: (user['email'] as String?) ?? '',
      lastUserName: (user['name'] as String?) ?? '',
      lastUserAvatarBase64: user['avatarBase64'] as String?,
    );
  }

  Future<void> logout() async {
    // Ends the session on the server too, so a copied token stops working. Best effort when offline.
    if (_connectivity.isOnline && currentUser != null) {
      try {
        await _api.post('/auth/logout').timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    await _api.clearToken();
    await _api.clearUser();
    currentUser = null;
    isOfflineSession = false;
    notifyListeners();
  }
}
