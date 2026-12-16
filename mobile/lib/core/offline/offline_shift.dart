import 'dart:async';
import 'dart:convert';
import '../api/api_client.dart';
import 'local_database.dart';

/// The cash shift as this device knows it with no connection: the last figures the server gave, plus
/// everything done here since and not yet sent. The server works the figures out again when it gets
/// them, so a mistake here shows up as a difference to explain, never as a wrong ledger.
class OfflineShift {
  static const _key = 'shift_snapshot';

  /// Keeps what the server says now. [past] is kept from before when not given.
  static Future<void> remember(Object? current, {List<dynamic>? past}) async {
    final saved = await _read();
    await LocalDatabase.setCache(_key, jsonEncode({'shift': current, 'past': past ?? saved?['past'] ?? []}));
  }

  static Future<Map<String, dynamic>?> _read() async {
    final raw = await LocalDatabase.getCache(_key);
    return raw == null ? null : Map<String, dynamic>.from(jsonDecode(raw));
  }

  static Timer? _timer;

  /// After anything that moves cash, refreshes the saved figures shortly afterwards, so they are
  /// current if the connection goes. Quiet when it can't.
  static void refreshSoon(ApiClient api) {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), () async {
      try {
        final json = await api.get('/shifts/current') as Map;
        await remember(json['shift']);
      } catch (_) {
        // offline or signed out: the saved figures stand
      }
    });
  }

  static double _n(Object? v) => double.tryParse('${v ?? 0}') ?? 0;
  static double _r(double v) => (v * 100).round() / 100;

  /// The shift now: null when none is open. [closedHere] counts closes waiting to be sent.
  static Future<({Map<String, dynamic>? shift, List<Map<String, dynamic>> past, int closedHere, bool openedHere})> view() async {
    final saved = await _read();
    Map<String, dynamic>? shift = saved?['shift'] == null ? null : Map<String, dynamic>.from(saved!['shift']);
    if (shift != null) shift['movements'] = [for (final m in (shift['movements'] as List? ?? [])) Map<String, dynamic>.from(m)];
    final past = [for (final p in (saved?['past'] as List? ?? [])) Map<String, dynamic>.from(p)];
    final sales = {for (final s in await LocalDatabase.readLocalSales()) '${s['id']}': s};
    var closedHere = 0;
    var openedHere = false;

    Map<String, dynamic> fresh(double opening, String openedAt) => {
          'openedAt': openedAt,
          'openingCash': opening,
          'expectedCash': opening,
          'cashSales': 0.0,
          'creditPayments': 0.0,
          'deposits': 0.0,
          'cashIn': 0.0,
          'cashOut': 0.0,
          'cashRefunds': 0.0,
          'expenses': 0.0,
          'movements': <Map<String, dynamic>>[],
          'tenders': {for (final k in ['CARD', 'BANK_TRANSFER', 'OTHER']) k: {'expected': 0.0}},
        };

    void tender(String method, double amount) {
      final t = Map<String, dynamic>.from(shift!['tenders'] as Map);
      if (!t.containsKey(method)) return;
      t[method] = {'expected': _r(_n(t[method]['expected']) + amount)};
      shift['tenders'] = t;
    }

    void total() {
      final s = shift!;
      s['expectedCash'] = _r(_n(s['openingCash']) + _n(s['cashSales']) + _n(s['creditPayments']) + _n(s['deposits']) + _n(s['cashIn']) - _n(s['cashRefunds']) - _n(s['cashOut']) - _n(s['expenses']));
    }

    for (final row in await LocalDatabase.readOutbox(status: 'pending')) {
      final type = row['type'] as String;
      final payload = Map<String, dynamic>.from(jsonDecode(row['payload'] as String));
      if (type == 'CREATE_SALE') {
        final sale = sales['${row['id']}'];
        if (shift == null || sale == null) continue;
        final payments = [for (final p in (sale['payments'] as List)) (method: p['method'] as String, amount: _n(p['amount']))];
        final paid = payments.fold<double>(0, (n, p) => n + p.amount);
        final change = paid > _n(sale['total']) ? paid - _n(sale['total']) : 0.0;
        // All change is handed back out of the drawer.
        shift['cashSales'] = _r(_n(shift['cashSales']) + payments.where((p) => p.method == 'CASH').fold<double>(0, (n, p) => n + p.amount) - change);
        for (final p in payments) {
          if (p.method != 'CASH') tender(p.method, p.amount);
        }
        total();
        continue;
      }
      if (type != 'API_CALL') continue;
      final path = payload['path'] as String;
      final body = Map<String, dynamic>.from(payload['body'] as Map);
      final meta = payload['meta'] == null ? <String, dynamic>{} : Map<String, dynamic>.from(payload['meta']);
      if (RegExp(r'^/customers/[^/]+/payments$').hasMatch(path)) {
        if (shift != null) {
          final amount = _n(body['amount']);
          if (body['method'] == 'CASH') {
            shift['creditPayments'] = _r(_n(shift['creditPayments']) + amount);
            total();
          } else {
            tender('${body['method']}', amount);
          }
        }
        continue;
      }
      switch (path) {
        case '/shifts/open':
          if (shift == null) {
            shift = fresh(_n(body['openingCash']), row['createdAt'] as String);
            openedHere = true;
          }
        case '/shifts/close':
          if (shift != null) {
            shift = null;
            closedHere++;
          }
        case '/shifts/cash':
          if (shift == null) break;
          final amount = _n(body['amount']);
          final inward = body['type'] == 'IN';
          shift[inward ? 'cashIn' : 'cashOut'] = _r(_n(shift[inward ? 'cashIn' : 'cashOut']) + amount);
          (shift['movements'] as List).insert(0, {'type': body['type'], 'amount': amount, 'reason': body['reason'] ?? ''});
          total();
        case '/expenses':
          if (shift == null || body['fromDrawer'] != true) break;
          shift['expenses'] = _r(_n(shift['expenses']) + _n(body['amount']));
          total();
        case '/returns':
          if (shift == null) break;
          final refund = _n(meta['refund']);
          if (meta['method'] == 'CASH') {
            shift['cashRefunds'] = _r(_n(shift['cashRefunds']) + refund);
            total();
          } else if (meta['method'] != null) {
            tender('${meta['method']}', -refund);
          }
      }
    }
    return (shift: shift, past: past, closedHere: closedHere, openedHere: openedHere);
  }
}
