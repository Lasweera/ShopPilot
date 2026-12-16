import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A multi-tenant app can't know which business's logo to show on the
/// Login screen before anyone has entered credentials. What we CAN do is
/// remember the last business that successfully logged in on THIS
/// device, and show that - matching how POS hardware is actually used: a
/// given tablet/phone physically belongs to one shop, even as different
/// staff log in and out of it throughout the day.
///
/// Deliberately NOT cleared on logout - logging out at the end of a
/// shift shouldn't make the device forget which shop it belongs to.
class DeviceBrandingStore {
  static const _storage = FlutterSecureStorage();
  static const _key = 'device_branding';

  static Future<void> remember({
    required String businessName,
    String? businessLogoBase64,
    required String lastEmail,
    required String lastUserName,
    String? lastUserAvatarBase64,
  }) async {
    await _storage.write(
      key: _key,
      value: jsonEncode({
        'businessName': businessName,
        'businessLogoBase64': businessLogoBase64,
        'lastEmail': lastEmail,
        'lastUserName': lastUserName,
        'lastUserAvatarBase64': lastUserAvatarBase64,
      }),
    );
  }

  static Future<DeviceBranding?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    final json = Map<String, dynamic>.from(jsonDecode(raw));
    return DeviceBranding(
      businessName: json['businessName'],
      businessLogoBase64: json['businessLogoBase64'],
      lastEmail: json['lastEmail'],
      lastUserName: json['lastUserName'],
      lastUserAvatarBase64: json['lastUserAvatarBase64'],
    );
  }
}

class DeviceBranding {
  final String businessName;
  final String? businessLogoBase64;
  final String lastEmail;
  final String lastUserName;
  final String? lastUserAvatarBase64;

  DeviceBranding({
    required this.businessName,
    this.businessLogoBase64,
    required this.lastEmail,
    required this.lastUserName,
    this.lastUserAvatarBase64,
  });
}
