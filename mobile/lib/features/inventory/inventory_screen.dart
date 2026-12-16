import '../../core/format.dart';
import 'places_screen.dart';
import '../home/destinations.dart';
import '../stock/transfers_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/models/inventory_batch.dart';
import '../widgets/status_pill.dart';
import '../widgets/stock_badge.dart';
import '../widgets/states.dart';
import '../widgets/search_field.dart';
import '../widgets/data_view.dart';
import '../widgets/app_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../business/business_provider.dart';
import '../../core/api/api_client.dart';
import '../auth/auth_provider.dart';
import '../stock/adjust_stock_sheet.dart';
import '../stock/stock_count_screen.dart';
import '../stock/stock_history_screen.dart';
import 'inventory_provider.dart';
import 'value_screen.dart';
import 'add_stock_sheet.dart';
import '../widgets/empty_state.dart';
import '../widgets/list_row_card.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';
import '../../core/models/numbers.dart';

enum _Filter { all, low, out, expiring }

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  _Filter _filter = _Filter.all;
  /// Promised to special orders, per product. Empty when offline or not allowed.
  Map<String, double> _reserved = {};

  Future<void> _loadReserved() async {
    try {
      final json = await context.read<ApiClient>().get('/special-orders/reserved') as Map;
      if (mounted) setState(() => _reserved = {for (final e in json.entries) e.key as String: toNum(e.value)});
    } catch (_) {
      // the list still works without it
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<InventoryProvider>().loadAll();
      _loadReserved();
    });
  }

  void _openAddStockSheet() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => const AddStockSheet(),
    );
    if (added == true && mounted) context.read<InventoryProvider>().loadAll();
  }

  Future<void> _adjust(InventoryBatch batch) async {
    if (await showAdjustStockSheet(context, batch) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Stock updated'))));
      context.read<InventoryProvider>().loadAll();
    }
  }

  Future<void> _openCount() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const StockCountScreen()));
    if (saved == true && mounted) context.read<InventoryProvider>().loadAll();
  }

  String _date(DateTime? d) => d == null ? '—' : AppFormat.date(d);

  Widget _status(InventoryBatch b) => b.stock < 0
      ? StatusPill(label: tr('Oversold: count it'), color: AppColors.danger, icon: LucideIcons.triangleAlert)
      : b.stock > 0 && !b.isLowStock && b.isExpiringSoon
      ? StatusPill(label: tr('Expiring soon'), color: AppColors.warning, icon: LucideIcons.calendar)
      : StockBadge(b.stock);

  @override
  Widget build(BuildContext context) {
    final inventory = context.watch<InventoryProvider>();
    // Cashiers can look at stock but not change it.
    final manages = context.watch<AuthProvider>().role != 'CASHIER';
    final shop = context.watch<BusinessProvider>().business;
    final transfers = shop?.has('transfers') ?? false;
    final batches = inventory.batches.where((b) => switch (_filter) {
          _Filter.all => true,
          _Filter.low => b.stock > 0 && b.isLowStock,
          _Filter.out => b.stock <= 0,
          _Filter.expiring => b.isExpiringSoon,
        }).toList();

    return Scaffold(
      appBar: AppTopBar(title: tr('Inventory'), actions: [
        if (manages) ...[
          if (isManager(context.read<AuthProvider>().role) && (shop?.has('stockValue') ?? false))
            IconButton(tooltip: tr('Stock value'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StockValueScreen())), icon: const Icon(LucideIcons.coins)),
          if (transfers) IconButton(tooltip: tr('Transfers'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TransfersScreen())).then((_) => inventory.loadAll()), icon: const Icon(LucideIcons.arrowLeftRight)),
          if (transfers) IconButton(tooltip: tr('Places'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlacesScreen())).then((_) => inventory.loadAll()), icon: const Icon(LucideIcons.warehouse)),
          IconButton(tooltip: tr('Count stock'), onPressed: _openCount, icon: const Icon(LucideIcons.clipboardCheck)),
          IconButton(tooltip: tr('Stock history'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StockHistoryScreen())), icon: const Icon(LucideIcons.history)),
        ],
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _openAddStockSheet, icon: const Icon(LucideIcons.plus), label: Text(tr('Add stock'))),
      body: inventory.isLoading && inventory.batches.isEmpty
          ? const LoadingState()
          : inventory.batches.isEmpty
              ? EmptyState(icon: LucideIcons.boxes, title: tr('No stock yet'), message: tr('Add stock to start tracking what you have.'), action: ElevatedButton(onPressed: _openAddStockSheet, child: Text(tr('Add stock'))))
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
                    child: FilterChips<_Filter>(
                      options: {_Filter.all: tr('All'), _Filter.low: tr('Low stock'), _Filter.out: tr('Out of stock'), _Filter.expiring: tr('Expiring')},
                      selected: _filter,
                      onSelected: (v) => setState(() => _filter = v),
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: inventory.loadAll,
                      child: AppDataView<InventoryBatch>(
                        items: batches,
                        noMatches: tr('No stock matches this filter'),
                        onTap: manages ? _adjust : null,
                        columns: [
                          TableColumn(tr('Product'), (b) => Text([b.itemName, if (_reserved[b.itemId] != null) tr('{0} reserved', [fmtQty(_reserved[b.itemId]!)])].join(' · ')), flex: 4),
                          TableColumn(tr('Batch'), (b) => Text(b.locationName == null ? b.batchNumber : '${b.batchNumber} · ${b.locationName}')),
                          TableColumn(tr('Expires'), (b) => Text(_date(b.expireDate))),
                          TableColumn(tr('Cost'), (b) => Text(b.purchasePrice.toStringAsFixed(2)), numeric: true),
                          TableColumn(tr('Price'), (b) => Text(b.salesPrice.toStringAsFixed(2)), numeric: true),
                          TableColumn(tr('Quantity'), (b) => Text(fmtQty(b.stock)), numeric: true),
                          TableColumn(tr('Status'), _status, flex: 3),
                        ],
                        card: (b) => ListRowCard(
                          onTap: manages ? () => _adjust(b) : null,
                          title: b.itemName,
                          subtitle: [tr('Batch {0}', [b.batchNumber]), if (b.locationName != null) b.locationName!, if (b.expireDate != null) tr('exp {0}', [_date(b.expireDate)]), if (_reserved[b.itemId] != null) tr('{0} reserved', [fmtQty(_reserved[b.itemId]!)])].join(' · '),
                          trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            RowValue(fmtQty(b.stock)),
                            const SizedBox(height: AppSpace.xs),
                            _status(b),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ]),
    );
  }
}
