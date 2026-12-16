import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../pos/pos_provider.dart';
import '../purchases/orders_view.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

String day(String iso) {
  final d = DateTime.parse(iso).toLocal();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String get tzOffset => '${DateTime.now().timeZoneOffset.inMinutes}';

/// Loads one address and shows it, with the usual loading, error and refresh.
class Loaded extends StatefulWidget {
  final String title;
  final String path;
  final Map<String, String>? query;
  final List<Widget> Function(BuildContext context, dynamic data, VoidCallback reload) build;
  const Loaded({super.key, required this.title, required this.path, this.query, required this.build});

  @override
  State<Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<Loaded> {
  dynamic _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await context.read<ApiClient>().get(widget.path, query: widget.query);
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Connect to the internet and try again.'));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: _error != null
            ? ErrorState(message: _error!, onRetry: _load)
            : _data == null
                ? const LoadingState()
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: widget.build(context, _data, _load)),
                  ),
      );
}

Widget note(String text) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Text(text, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
    );

Widget nothing(String text) => Padding(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Center(child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted))),
    );

class ReorderPage extends StatelessWidget {
  const ReorderPage({super.key});

  Future<void> _order(BuildContext context, List<Map> rows) async {
    final pos = context.read<PosProvider>();
    await pos.loadItems();
    final known = {for (final i in pos.items) i.id: i};
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OrderEditor(suggested: [
        for (final r in rows)
          if (known[r['itemId']] != null) (item: known[r['itemId']]!, quantity: toNum(r['suggested'])),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) => Loaded(
        title: tr('What to reorder'),
        path: '/insights/reorder',
        build: (context, data, reload) {
          final rows = (data as List).cast<Map>();
          if (rows.isEmpty) return [nothing(tr('Nothing needs ordering right now.'))];
          final bySupplier = <String, List<Map>>{};
          for (final r in rows) {
            bySupplier.putIfAbsent((r['supplierName'] as String?) ?? tr('No supplier yet'), () => []).add(r);
          }
          return [
            note(tr('Enough for the delivery time plus 14 days at the last 30 days’ sales rate, keeping the minimum stock as a buffer. Check each before ordering.')),
            for (final MapEntry(key: supplier, value: group) in bySupplier.entries) ...[
              Row(children: [
                Expanded(child: Text(supplier, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                TextButton(onPressed: () => _order(context, group).then((_) => reload()), child: Text(tr('Make order'))),
              ]),
              for (final r in group)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${r['itemName']}'),
                  subtitle: Text(
                    tr('{0} in stock{1} · ' 'sells {2} a day · delivery {3} days{4} · buffer {5}', [fmtQty(toNum(r['stock'])), toNum(r['onOrder']) > 0 ? tr(', {0} on order', [fmtQty(toNum(r['onOrder']))]) : '', fmtQty(toNum(r['perDay'])), r['leadDays'], r['leadKnown'] == true ? '' : tr(' (assumed)'), fmtQty(toNum(r['safety']))]),
                  ),
                  trailing: Text('${r['suggested']} ${r['unit']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              const SizedBox(height: AppSpace.sm),
            ],
          ];
        },
      );
}

class SlowStockPage extends StatefulWidget {
  const SlowStockPage({super.key});

  @override
  State<SlowStockPage> createState() => _SlowStockPageState();
}

class _SlowStockPageState extends State<SlowStockPage> {
  var _days = 60;

  @override
  Widget build(BuildContext context) => Loaded(
        key: ValueKey(_days),
        title: tr('Slow and dead stock'),
        path: '/insights/slow',
        query: {'days': '$_days'},
        build: (context, data, reload) => [
          Wrap(spacing: AppSpace.sm, children: [
            for (final d in const [30, 60, 90, 180]) ChoiceChip(label: Text(tr('{0} days', [d])), selected: _days == d, onSelected: (_) => setState(() => _days = d)),
          ]),
          const SizedBox(height: AppSpace.md),
          Text(tr('{0} tied up at cost', [toNum(data['value']).toStringAsFixed(2)]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          note(tr('Consider a discount, a return to the supplier, or not ordering again.')),
          if ((data['items'] as List).isEmpty) nothing(tr('Everything is moving.')),
          for (final r in (data['items'] as List).cast<Map>())
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${r['itemName']}'),
              subtitle: Text(tr('{0} in stock · {1} in {2} days', [fmtQty(toNum(r['stock'])), r['dead'] == true ? tr('none sold') : tr('{0} sold', [fmtQty(toNum(r['sold']))]), _days])),
              trailing: Text(toNum(r['value']).toStringAsFixed(2)),
            ),
        ],
      );
}

class ExpiryPage extends StatelessWidget {
  const ExpiryPage({super.key});

  @override
  Widget build(BuildContext context) => Loaded(
        title: tr('Expiry warnings'),
        path: '/insights/expiry',
        build: (context, data, reload) {
          final rows = (data as List).cast<Map>();
          if (rows.isEmpty) return [nothing(tr('At current sales, nothing will expire on the shelf in the next 60 days.'))];
          return [
            note(tr('Stock that will not sell before it expires at the last 30 days’ rate.')),
            for (final r in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(LucideIcons.calendarClock, color: toNum(r['daysLeft']) <= 7 ? AppColors.danger : AppColors.warning),
                title: Text('${r['itemName']}'),
                subtitle: Text(tr('{0} of {1} at risk · batch {2} · {3} {4}', [fmtQty(toNum(r['atRisk'])), fmtQty(toNum(r['stock'])), r['batchNumber'], toNum(r['daysLeft']) < 0 ? 'expired' : 'expires', day(r['expireDate'] as String)])),
                trailing: Text(toNum(r['value']).toStringAsFixed(2)),
              ),
          ];
        },
      );
}

class AlertsPage extends StatelessWidget {
  const AlertsPage({super.key});

  @override
  Widget build(BuildContext context) => Loaded(
        title: tr('Unusual activity'),
        path: '/insights/alerts',
        build: (context, data, reload) {
          final rows = (data as List).cast<Map>();
          return [
            note(tr('Large discounts, many refunds, stock removals and drawer differences in the last 7 days. These are things to check, not proof that anything is wrong.')),
            if (rows.isEmpty) nothing(tr('Nothing stands out.')),
            for (final r in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(LucideIcons.flag, color: r['severity'] == 'high' ? AppColors.danger : AppColors.warning),
                title: Text('${r['title']}'),
                subtitle: Text('${r['detail']} · ${day(r['at'] as String)}'),
              ),
          ];
        },
      );
}

class DayClosePage extends StatelessWidget {
  const DayClosePage({super.key});

  @override
  Widget build(BuildContext context) => Loaded(
        title: tr('Close the day'),
        path: '/insights/day-close',
        query: {'tzOffset': tzOffset},
        build: (context, data, reload) {
          final checks = (data['checks'] as List).cast<Map>();
          final s = data['summary'] as Map;
          final left = checks.where((c) => c['done'] != true).length;
          Widget figure(String label, Object? value) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [Expanded(child: Text(label)), Text(value is String ? value : toNum(value).toStringAsFixed(2))]),
              );
          return [
            Text(left == 0 ? tr('Ready to close') : tr('{0} thing{1} to check', [left, left == 1 ? '' : 's']), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: left == 0 ? AppColors.success : AppColors.warning)),
            for (final c in checks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(c['done'] == true ? LucideIcons.circleCheck : LucideIcons.circleAlert, color: c['done'] == true ? AppColors.success : AppColors.warning),
                title: Text('${c['label']}'),
                subtitle: Text('${c['detail']}'),
              ),
            const Divider(),
            figure(tr('Sales'), '${s['sales']}'),
            figure(tr('Taken'), s['total']),
            figure(tr('Gross profit'), s['grossProfit']),
            figure(tr('Expenses'), s['expenses']),
            figure(tr('Refunds'), s['refunds']),
            for (final m in (s['methods'] as Map).entries) figure(tr('Paid by {0}', ['${m.key}'.toLowerCase().replaceAll('_', ' ')]), m.value),
            note(tr('Sales still waiting to sync on any device are not included.')),
          ];
        },
      );
}

/// What changed a product's stock, to explain a count that doesn't match.
class TrailPage extends StatelessWidget {
  final String itemId;
  final String name;
  const TrailPage({super.key, required this.itemId, required this.name});

  static final _words = {
    'SALE': tr('Sold'),
    'RETURN': tr('Returned'),
    'PURCHASE': tr('Received'),
    'PURCHASE_RETURN': tr('Sent back to supplier'),
    'ADJUSTMENT': tr('Adjusted'),
    'DAMAGE': tr('Damaged'),
    'COUNT': tr('Count correction'),
    'OPENING': tr('Opening stock'),
    'TRANSFER_IN': tr('Transferred in'),
    'TRANSFER_OUT': tr('Transferred out'),
  };

  String _word(String type) => _words[type] ?? type;
  String _signed(Object? n) => '${toNum(n) > 0 ? '+' : ''}${fmtQty(toNum(n))}';

  @override
  Widget build(BuildContext context) => Loaded(
        title: name,
        path: '/insights/items/$itemId/trail',
        build: (context, data, reload) {
          final rows = (data['movements'] as List).cast<Map>();
          return [
            note(tr('Every stock change in the last {0} days. Check deliveries that were not booked in, sales not yet synced, and breakages that were not recorded.', [data['days']])),
            for (final t in (data['totals'] as Map).entries)
              Row(children: [Expanded(child: Text(_word('${t.key}'))), Text(_signed(t.value), style: const TextStyle(fontWeight: FontWeight.w600))]),
            const Divider(),
            if (rows.isEmpty) nothing(tr('No changes recorded.')),
            for (final m in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(tr('{0} · batch {1}', [_word(m['type'] as String), m['batchNumber']])),
                subtitle: Text([day(m['createdAt'] as String), if (m['userName'] != null) m['userName'], if (m['reason'] != null) m['reason']].join(' · ')),
                trailing: Text(_signed(m['quantity'])),
              ),
          ];
        },
      );
}
