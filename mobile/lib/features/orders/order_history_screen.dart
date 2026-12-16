import '../returns/return_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/models/sale.dart';
import '../widgets/status_pill.dart';
import '../widgets/states.dart';
import '../widgets/data_view.dart';
import '../widgets/app_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'order_history_provider.dart';
import 'receipt_screen.dart';
import '../widgets/empty_state.dart';
import '../widgets/list_row_card.dart';
import '../widgets/search_field.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

typedef _Row = ({int count, String? table, DateTime time, double total, Sale? pending, String? orderId, double refunded, String words});

class OrderHistoryScreen extends StatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen> {
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<OrderHistoryProvider>().loadCompleted());
  }

  Future<void> _openReceipt(String orderId) async {
    final provider = context.read<OrderHistoryProvider>();
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    try {
      final sale = await provider.loadReceipt(orderId);
      if (!mounted) return;
      Navigator.of(context).pop();
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(sale: sale)));
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not load receipt'))));
    }
  }

  String _formatDateTime(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}  ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final history = context.watch<OrderHistoryProvider>();
    // Sales still waiting on this device come first.
    final rows = <_Row>[
      for (final sale in history.localPendingSales)
        (count: sale.items.length, table: sale.tableLabel, time: sale.createdAt, total: sale.total, pending: sale, orderId: null, refunded: 0.0, words: [sale.customerName, sale.cashierName, for (final i in sale.items) i.name].whereType<String>().join(' ')),
      // With no connection the list is what was saved while online.
      for (final r in history.offlineRecent)
        (count: (r['itemCount'] as num).toInt(), table: null, time: DateTime.parse(r['createdAt']), total: (r['total'] as num).toDouble(), pending: null, orderId: r['orderId'] as String, refunded: (r['refunded'] as num).toDouble(), words: '${r['invoiceNumber'] ?? ''} ${r['customerName'] ?? ''} ${r['words'] ?? ''}'),
      for (final order in history.orders)
        (count: order.itemCount, table: order.tableLabel, time: order.createdAt, total: order.total, pending: null, orderId: order.id, refunded: order.refunded, words: order.words),
    ];
    final query = _query.trim().toLowerCase();
    final shown = query.isEmpty ? rows : rows.where((r) => '${r.words} ${r.table ?? ''} ${r.total.toStringAsFixed(2)} ${_formatDateTime(r.time.toLocal())}'.toLowerCase().contains(query)).toList();
    String items(_Row r) => tr(r.count == 1 ? '{0} item' : '{0} items', [r.count]);
    void open(_Row r) {
      if (r.pending != null) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(sale: r.pending!)));
      } else if (history.offlineRecent.any((s) => s['orderId'] == r.orderId)) {
        // No connection: the receipt can't be fetched, but the sale can be returned from what was saved.
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReturnScreen(orderId: r.orderId!)));
      } else {
        _openReceipt(r.orderId!);
      }
    }

    Widget status(_Row r) => r.pending != null
        ? StatusPill(label: tr('Waiting to sync'), color: AppColors.warning, icon: LucideIcons.cloudOff)
        : r.refunded > 0
            ? StatusPill(label: r.refunded >= r.total ? tr('Refunded') : tr('Part refunded'), color: AppColors.warning, icon: LucideIcons.undo2)
            : StatusPill(label: tr('Completed'), color: AppColors.success, icon: LucideIcons.check);

    return Scaffold(
      appBar: AppTopBar(title: tr('Transactions')),
      body: history.isLoading && rows.isEmpty
          ? const LoadingState()
          : rows.isEmpty
              ? EmptyState(icon: LucideIcons.receipt, title: tr('No sales yet'), message: tr('Completed sales will show up here.'))
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, 0),
                    child: SearchField(hint: tr('Invoice, item, customer, amount or date'), onChanged: (v) => setState(() => _query = v)),
                  ),
                  Expanded(child: RefreshIndicator(
                  onRefresh: history.loadCompleted,
                  child: AppDataView<_Row>(
                    items: shown,
                    noMatches: tr('No sales match'),
                    onTap: open,
                    columns: [
                      TableColumn(tr('Date'), (r) => Text(_formatDateTime(r.time.toLocal())), flex: 3),
                      TableColumn(tr('Items'), (r) => Text(items(r))),
                      TableColumn(tr('Table'), (r) => Text(r.table ?? '—')),
                      TableColumn(tr('Status'), status, flex: 3),
                      TableColumn(tr('Total'), (r) => Text(r.total.toStringAsFixed(2)), numeric: true),
                    ],
                    card: (r) => ListRowCard(
                      onTap: () => open(r),
                      icon: r.pending != null ? LucideIcons.cloudOff : LucideIcons.receipt,
                      color: r.pending != null ? AppColors.warning : null,
                      title: '${items(r)}${r.table != null ? ' · Table ${r.table}' : ''}',
                      subtitle: '${r.pending != null ? 'Waiting to sync · ' : ''}${r.refunded > 0 ? 'Refunded ${r.refunded.toStringAsFixed(2)} · ' : ''}${_formatDateTime(r.time.toLocal())}',
                      trailing: RowValue(r.total.toStringAsFixed(2)),
                    ),
                  ),
                )),
              ]),
    );
  }
}
