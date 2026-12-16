import '../../core/models/numbers.dart';
import '../pos/checkout_dialog.dart' show paymentMethodLabels;
import '../../core/i18n.dart';

const reportNames = {
  'overview': 'Overview',
  'profit': 'Profit',
  'products': 'Products',
  'categories': 'Categories',
  'tax': 'Tax',
  'cash': 'Cash',
  'payments': 'Payments',
  'staff': 'Staff',
  'branches': 'Branches',
  'shifts': 'Shifts',
  'customers': 'Customers',
  'suppliers': 'Suppliers',
  'purchases': 'Purchases',
  'balances': 'Owed',
  'days': 'By day',
  'hours': 'By hour',
  'inventory': 'Inventory',
};

/// One report as it is shown and exported: headline figures and one table.
class Report {
  final List<(String, String)> figures;
  final List<String> header;
  final List<List<String>> rows;
  final String note;
  const Report({this.figures = const [], this.header = const [], this.rows = const [], this.note = ''});

  /// Everything, for a spreadsheet.
  List<List<Object?>> get sheet => [
        for (final (label, value) in figures) [label, value],
        if (figures.isNotEmpty && header.isNotEmpty) [],
        if (header.isNotEmpty) header,
        ...rows,
      ];
}

String _m(Object? v) => toNum(v).toStringAsFixed(2);
String _q(Object? v) => fmtQty(toNum(v));
List<Map<String, dynamic>> _list(Object? v) => [for (final r in (v as List?) ?? []) Map<String, dynamic>.from(r)];

String _stamp(Object? iso) {
  if (iso == null) return '-';
  final d = DateTime.parse(iso as String).toLocal();
  return '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// "+12.5%" against the period before, or empty when there is nothing to compare.
String change(num now, num? before) => before == null || before == 0 ? '' : '${now >= before ? '+' : ''}${((now - before) / before * 100).toStringAsFixed(1)}%';

/// [data] is /reports/analysis; [extra] is what the Owed and Inventory reports fetch.
Report buildReport(String key, Map<String, dynamic> data, [Map<String, dynamic> extra = const {}]) {
  final o = Map<String, dynamic>.from(data['overview'] ?? {});
  final p = Map<String, dynamic>.from(data['profit'] ?? {});
  switch (key) {
    case 'overview':
      final previous = o['previous'] == null ? null : Map<String, dynamic>.from(o['previous']);
      String against(String now, String then) {
        final c = previous == null ? '' : change(toNum(o[now]), toNum(previous[then]));
        return c.isEmpty ? '' : ' ($c)';
      }
      return Report(figures: [
        (tr('Sales revenue'), '${_m(o['total'])}${against('total', 'total')}'),
        (tr('Transactions'), '${o['sales'] ?? 0}${against('sales', 'count')}'),
        (tr('Average sale'), _m(o['average'])),
        (tr('Gross profit'), _m(p['grossProfit'])),
        (tr('Discounts given'), _m(o['discounts'])),
        (tr('Refunds'), _m(o['refunds'])),
        (tr('Expenses'), _m(p['expenses'])),
        (tr('Net sales'), _m(toNum(o['total']) - toNum(o['refunds']))),
      ], note: previous == null ? '' : tr('Percentages compare with the period of the same length just before.'));
    case 'profit':
      return Report(
        figures: [
          (tr('Revenue before tax'), _m(p['revenue'])),
          (tr('Cost of goods sold'), _m(p['cost'])),
          (tr('Gross profit'), _m(p['grossProfit'])),
          (tr('Gross margin'), '${_q(p['margin'])}%'),
          (tr('Operating expenses'), _m(p['expenses'])),
          (tr('Profit after expenses'), _m(p['netProfit'])),
        ],
        header: [tr('Product'), tr('Revenue'), tr('Cost'), tr('Gross profit'), tr('Margin %')],
        rows: [
          for (final r in _list(data['products']))
            [r['name'], _m(r['revenue']), _m(r['cost']), _m(r['margin']), toNum(r['revenue']) == 0 ? '-' : (toNum(r['margin']) / toNum(r['revenue']) * 100).toStringAsFixed(1)],
        ],
        note: 'Revenue is after discounts and returns, without tax. Cost is what the units sold were bought for, oldest stock first.'
            '${toNum(p['uncosted']) > 0 ? ' ${_m(p['uncosted'])} of sales have no recorded cost, so profit reads high by that much or less.' : ''}',
      );
    case 'products':
      return Report(header: [tr('Product'), tr('Sold'), tr('Sales'), tr('Category')], rows: [for (final r in _list(data['products'])) [r['name'], _q(r['quantity']), _m(r['revenue']), r['category']]]);
    case 'categories':
      return Report(header: [tr('Category'), tr('Sold'), tr('Sales'), tr('Gross profit')], rows: [for (final r in _list(data['categories'])) [r['name'], _q(r['quantity']), _m(r['revenue']), _m(r['margin'])]]);
    case 'tax':
      final rows = _list(data['tax']);
      return Report(
        figures: [(tr('Taxable sales'), _m(rows.fold<double>(0, (n, r) => n + toNum(r['taxable'])))), (tr('Tax'), _m(rows.fold<double>(0, (n, r) => n + toNum(r['tax']))))],
        header: [tr('Rate'), tr('Sales before tax'), tr('Tax')],
        rows: [for (final r in rows) ['${_q(r['rate'])}%', _m(r['taxable']), _m(r['tax'])]],
        note: tr('As recorded on each sale, less returns. Check it with your accountant before filing.'),
      );
    case 'cash':
      final c = Map<String, dynamic>.from(data['cash'] ?? {});
      final incoming = [(tr('Cash sales'), c['sales']), (tr('Account payments'), c['customerPayments']), (tr('Cash put in'), c['paidIn'])];
      final outgoing = [(tr('Cash refunds'), c['refunds']), (tr('Cash expenses'), c['expenses']), (tr('Paid to suppliers'), c['supplierPayments']), (tr('Cash taken out'), c['paidOut'])];
      final net = incoming.fold<double>(0, (n, e) => n + toNum(e.$2)) - outgoing.fold<double>(0, (n, e) => n + toNum(e.$2));
      return Report(
        figures: [(tr('Net cash movement'), _m(net))],
        header: [tr('Movement'), tr('Amount')],
        rows: [for (final (label, v) in incoming) [label, _m(v)], for (final (label, v) in outgoing) [label, '-${_m(v)}']],
        note: tr('All cash recorded in the period, whether it went through the till or not.'),
      );
    case 'payments':
      final methods = Map<String, dynamic>.from(data['methods'] ?? {});
      return Report(header: [tr('Method'), tr('Amount')], rows: [for (final e in methods.entries) [tr(paymentMethodLabels[e.key] ?? e.key), _m(e.value)]], note: tr('What was taken, less change and refunds.'));
    case 'branches':
      return Report(header: [tr('Branch'), tr('Sales'), tr('Value')], rows: [for (final r in _list(data['branches'])) [r['name'], '${r['count']}', _m(r['total'])]]);
    case 'staff':
      return Report(header: [tr('Employee'), tr('Sales'), tr('Value'), tr('Discounts'), tr('Refunds')], rows: [for (final r in _list(data['staff'])) [r['name'], '${r['sales']}', _m(r['total']), _m(r['discounts']), _m(r['refunds'])]]);
    case 'shifts':
      return Report(
        header: [tr('Employee'), tr('Opened'), tr('Closed'), tr('Expected'), tr('Counted'), tr('Difference')],
        rows: [
          for (final r in _list(data['shifts']))
            [
              r['name'],
              _stamp(r['openedAt']),
              _stamp(r['closedAt']),
              r['expected'] == null ? '-' : _m(r['expected']),
              r['counted'] == null ? '-' : _m(r['counted']),
              r['counted'] == null ? tr('Open') : _m(toNum(r['counted']) - toNum(r['expected'])),
            ],
        ],
      );
    case 'customers':
      return Report(header: [tr('Customer'), tr('Bought')], rows: [for (final r in _list(data['customers'])) [r['name'], _m(r['total'])]]);
    case 'suppliers':
      return Report(header: [tr('Supplier'), tr('Purchases'), tr('Value')], rows: [for (final r in _list(data['suppliers'])) [r['name'], '${r['count']}', _m(r['total'])]]);
    case 'purchases':
      final rows = _list(data['bought']);
      return Report(
        figures: [(tr('Goods bought'), _m(rows.fold<double>(0, (n, r) => n + toNum(r['cost']))))],
        header: [tr('Product'), tr('Quantity'), tr('Cost')],
        rows: [for (final r in rows) [r['name'], _q(r['quantity']), _m(r['cost'])]],
      );
    case 'balances':
      return Report(
        figures: [(tr('Customers owe you'), _m(extra['receivableTotal'])), (tr('You owe suppliers'), _m(extra['payableTotal']))],
        header: [tr('Name'), tr('Who'), tr('Balance')],
        rows: [
          for (final r in _list(extra['receivable'])) [r['name'], tr('Customer'), _m(r['balance'])],
          for (final r in _list(extra['payable'])) [r['name'], tr('Supplier'), _m(r['balance'])],
        ],
        note: tr('As of now, whatever the dates above.'),
      );
    case 'days':
      return Report(header: [tr('Date'), tr('Sales'), tr('Value')], rows: [for (final r in _list(data['days'])) [r['date'], '${r['count']}', _m(r['total'])]]);
    case 'hours':
      return Report(header: [tr('Hour'), tr('Sales'), tr('Value')], rows: [for (final r in _list(data['hours']).where((h) => h['count'] > 0)) ['${r['hour'].toString().padLeft(2, '0')}:00', '${r['count']}', _m(r['total'])]]);
    case 'inventory':
      final value = Map<String, dynamic>.from(extra['value'] ?? {});
      final low = _list(extra['low']);
      return Report(
        figures: [
          (tr('Stock at cost'), _m(value['cost'])),
          (tr('At selling price'), _m(value['retail'])),
          (tr('Low on stock'), '${low.length}'),
          for (final m in _list(data['stockMovements'])) (_movement(m['type']), _q(m['quantity'])),
        ],
        header: [tr('Low stock product'), tr('In stock'), tr('Minimum')],
        rows: [for (final r in low) [r['item']?['name'] ?? '', _q(r['stock']), _q(r['minStock'])]],
        note: tr('Stock figures are as of now; movements are for the dates above, in units.'),
      );
    default:
      return const Report();
  }
}

String _movement(Object? type) => {
      'SALE': tr('Units sold'),
      'PURCHASE': tr('Units received'),
      'RETURN': tr('Units returned'),
      'ADJUSTMENT': tr('Units adjusted'),
      'COUNT': tr('Count corrections'),
      'DAMAGE': tr('Units damaged'),
      'LOSS': tr('Units lost'),
      'WASTAGE': tr('Units wasted'),
      'PURCHASE_RETURN': tr('Sent back to suppliers'),
      'TRANSFER_IN': tr('Transferred in'),
      'TRANSFER_OUT': tr('Transferred out'),
    }['$type'] ??
    '$type';
