import 'dart:convert';
import 'local_database.dart';

/// "Reserve stock per device": while offline, each till may sell only its own share of what was in
/// stock the last time it was online: the stock divided by the tills that share it. Two tills
/// that cannot talk then cannot sell the same last item.
class DeviceShare {
  static const _key = 'device_share';

  /// Whether the shop uses this policy, from the saved business settings.
  static Future<({bool on, int devices})> policy() async {
    try {
      final raw = await LocalDatabase.getCache('business');
      if (raw == null) return (on: false, devices: 1);
      final b = Map<String, dynamic>.from(jsonDecode(raw));
      return (on: b['oversellPolicy'] == 'RESERVE_DEVICE', devices: (b['activeDevices'] as num?)?.toInt() ?? 1);
    } catch (_) {
      return (on: false, devices: 1);
    }
  }

  /// Called after fresh stock arrives from the server. The share starts over, unless sales made
  /// on this device are still waiting to be sent (the server's figure would not include them yet).
  static Future<void> remember(Map<String, double> stock) async {
    if (await LocalDatabase.countByStatus('pending') > 0) return;
    final p = await policy();
    if (!p.on) return;
    await LocalDatabase.setCache(_key, jsonEncode({'devices': p.devices, 'base': stock, 'sold': <String, double>{}}));
  }

  static Future<Map<String, dynamic>?> _read() async {
    final raw = await LocalDatabase.getCache(_key);
    return raw == null ? null : Map<String, dynamic>.from(jsonDecode(raw));
  }

  /// How many more of a product this device may sell offline; null when there is no limit.
  static Future<double?> left(String itemId) async {
    if (!(await policy()).on) return null;
    final s = await _read();
    if (s == null) return null;
    final base = (s['base'] as Map?)?[itemId];
    if (base == null) return 0; // a product the saved stock does not have: nothing is reserved for it
    final devices = ((s['devices'] as num?) ?? 1).toInt().clamp(1, 1000);
    final sold = ((s['sold'] as Map?)?[itemId] as num?)?.toDouble() ?? 0;
    final share = ((base as num).toDouble() / devices).floorToDouble();
    final left = share - sold;
    return left < 0 ? 0 : left;
  }

  /// Notes what this device sold offline against its share.
  static Future<void> record(Map<String, double> sold) async {
    final s = await _read();
    if (s == null) return;
    final tally = Map<String, dynamic>.from(s['sold'] as Map? ?? {});
    sold.forEach((id, q) => tally[id] = ((tally[id] as num?)?.toDouble() ?? 0) + q);
    s['sold'] = tally;
    await LocalDatabase.setCache(_key, jsonEncode(s));
  }
}
