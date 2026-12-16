import 'dart:convert';
import 'ed25519.dart';

/// The public half of the licence signing key. A key signed by anything else is refused.
/// A release build sets the production key's public half:
///   --dart-define=LICENSE_PUBLIC_KEY=<value from GET /api/v1/license/status, "publicKey">
/// The default below is the development key and must never ship.
const licensePublicKey = String.fromEnvironment('LICENSE_PUBLIC_KEY', defaultValue: 'x5vj5BiB3yHfMNIberdp2_JW0rsvljeM64CvT7MYnJM');

/// True when this build still trusts the development key.
bool get usesDevelopmentLicenseKey => licensePublicKey == 'x5vj5BiB3yHfMNIberdp2_JW0rsvljeM64CvT7MYnJM';

/// What a licence key says, once its signature has been checked.
class LicenseClaims {
  final String id;
  final String businessId;
  final String plan;
  final int devices;
  final int users;
  final int branches;
  const LicenseClaims({required this.id, required this.businessId, required this.plan, required this.devices, required this.users, required this.branches});
}

List<int> _unbase64(String s) => base64Url.decode(base64Url.normalize(s));

/// The claims if [key] was signed with the matching private key, else null.
/// Works with no connection.
LicenseClaims? readLicenseKey(String key, {String publicKey = licensePublicKey}) {
  final parts = key.replaceAll(RegExp(r'\s'), '').split('.');
  if (parts.length != 3 || parts[0] != 'SP1') return null;
  try {
    if (!ed25519Verify(_unbase64(publicKey), utf8.encode('${parts[0]}.${parts[1]}'), _unbase64(parts[2]))) return null;
    final j = jsonDecode(utf8.decode(_unbase64(parts[1])));
    if (j is! Map || j['v'] != 1) return null;
    return LicenseClaims(id: j['id'], businessId: j['biz'], plan: '${j['plan']}', devices: j['dev'] ?? 1, users: j['usr'] ?? 1, branches: j['brn'] ?? 1);
  } catch (_) {
    return null;
  }
}
