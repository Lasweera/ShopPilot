import 'package:shoppilot/core/license/license_provider.dart';

/// A licence provider that doesn't touch the database or the network.
class Lic extends LicenseProvider {
  Lic(super.api);
  @override
  Future<void> load(String businessId) async {}
  @override
  Future<void> refresh() async {}
}
