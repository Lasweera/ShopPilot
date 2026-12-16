import '../../core/format.dart';
import '../../core/csv.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/returns.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/data_view.dart';
import '../widgets/empty_state.dart';
import '../widgets/list_row_card.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

/// Every change to stock, newest first.
class StockHistoryScreen extends StatefulWidget {
  const StockHistoryScreen({super.key});

  @override
  State<StockHistoryScreen> createState() => _StockHistoryScreenState();
}

class _StockHistoryScreenState extends State<StockHistoryScreen> {
  List<StockMovement>? _rows;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final rows = await context.read<ApiClient>().get('/stock/movements') as List;
      if (mounted) setState(() => _rows = [for (final r in rows) StockMovement.fromJson(Map<String, dynamic>.from(r))]);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Stock history needs a connection.'));
    }
  }

  bool _exporting = false;

  Future<void> _export(bool excel) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      final rows = await context.read<ApiClient>().inBackground('/stock/movements', query: {'all': '1'}) as List;
      final table = <List<Object?>>[
        [tr('Date'), tr('Product'), tr('Batch'), tr('Type'), tr('Change'), tr('Reason'), tr('By'), tr('Device')],
        for (final m in [for (final r in rows) StockMovement.fromJson(Map<String, dynamic>.from(r))])
          [AppFormat.dateTime(m.createdAt), m.itemName, m.batchNumber, m.label, m.quantity, m.reason ?? '', m.userName ?? '', m.deviceName ?? ''],
      ];
      if (!mounted) return;
      await (excel ? exportXlsx(context, 'stock-movements', table) : exportCsv(context, 'stock-movements', table));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Exporting needs a connection.'))));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _when(DateTime d) {
    final t = d.toLocal();
    return '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final shown = _rows?.where((m) => '${m.itemName} ${m.label}'.toLowerCase().contains(_query.toLowerCase())).toList();
    Widget change(StockMovement m) => Text(m.change, style: TextStyle(fontWeight: FontWeight.w600, color: m.quantity > 0 ? AppColors.success : AppColors.ink, fontFeatures: tabularFigures));

    return Scaffold(
      appBar: AppBar(title: Text(tr('Stock history')), actions: [
        if (_rows?.isNotEmpty ?? false)
          PopupMenuButton<bool>(
            tooltip: tr('Export'),
            enabled: !_exporting,
            icon: const Icon(LucideIcons.download),
            onSelected: _export,
            itemBuilder: (_) => const [PopupMenuItem(value: true, child: Text('XLSX')), PopupMenuItem(value: false, child: Text('CSV'))],
          ),
      ]),
      body: _error != null
          ? ErrorState(message: _error!, onRetry: _load)
          : _rows == null
              ? const LoadingState()
              : _rows!.isEmpty
                  ? EmptyState(icon: LucideIcons.history, title: tr('No changes yet'), message: tr('Sales, purchases, returns and adjustments will show up here.'))
                  : Column(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
                        child: SearchField(hint: tr('Search item or type'), onChanged: (v) => setState(() => _query = v)),
                      ),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: _load,
                          child: AppDataView<StockMovement>(
                            items: shown!,
                            columns: [
                              TableColumn(tr('Date'), (m) => Text(_when(m.createdAt))),
                              TableColumn(tr('Product'), (m) => Text(m.itemName), flex: 3),
                              TableColumn(tr('Batch'), (m) => Text(m.batchNumber)),
                              TableColumn(tr('Type'), (m) => Text(m.label)),
                              TableColumn(tr('Reason'), (m) => Text(m.reason ?? '—'), flex: 3),
                              TableColumn(tr('By'), (m) => Text(m.userName ?? '—')),
                              TableColumn(tr('Device'), (m) => Text(m.deviceName ?? '—')),
                              TableColumn(tr('Change'), change, numeric: true, flex: 1),
                            ],
                            card: (m) => ListRowCard(
                              title: m.itemName,
                              subtitle: [m.label, if (m.reason != null) m.reason!, _when(m.createdAt), if (m.userName != null) m.userName!, if (m.deviceName != null) m.deviceName!].join(' · '),
                              trailing: change(m),
                            ),
                          ),
                        ),
                      ),
                    ]),
    );
  }
}
