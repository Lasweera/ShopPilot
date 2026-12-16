import '../auth/auth_provider.dart';
import '../home/destinations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/models/purchase.dart';
import '../widgets/states.dart';
import '../widgets/data_view.dart';
import '../widgets/app_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'purchases_provider.dart';
import 'orders_view.dart';
import 'receive_screen.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import '../suppliers/suppliers_provider.dart';
import '../pos/pos_provider.dart';
import '../widgets/empty_state.dart';
import '../widgets/list_row_card.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  bool _showOrders = false;
  final _ordersKey = GlobalKey<OrdersViewState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PurchasesProvider>().loadAll().catchError((_) {});
      context.read<SuppliersProvider>().loadAll().catchError((_) {});
      context.read<PosProvider>().loadItems();
    });
  }

  Future<void> _record() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReceiveScreen()));

  Future<void> _newOrder() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OrderEditor()));
    _ordersKey.currentState?.load();
  }

  @override
  Widget build(BuildContext context) {
    final purchases = context.watch<PurchasesProvider>();

    final received = RefreshIndicator(
      onRefresh: purchases.loadAll,
      child: purchases.isLoading && purchases.purchases.isEmpty
          ? const LoadingState()
          : purchases.purchases.isEmpty
              ? EmptyState(icon: LucideIcons.clipboardList, title: tr('No purchases yet'), message: tr('Record a restock invoice from a supplier to see it here.'), action: ElevatedButton(onPressed: _record, child: Text(tr('Record purchase'))))
              : AppDataView<Purchase>(
                  items: purchases.purchases,
                  columns: [
                    TableColumn(tr('Date'), (p) => Text(shortDate(p.createdAt))),
                    TableColumn(tr('Supplier'), (p) => Text(p.supplierName), flex: 4),
                    TableColumn(tr('Items'), (p) => Text('${p.itemCount}'), numeric: true),
                    TableColumn(tr('Total'), (p) => Text(p.totalAmount.toStringAsFixed(2)), numeric: true),
                  ],
                  card: (p) => ListRowCard(title: p.supplierName, subtitle: tr('{0} item{1} · {2}', [p.itemCount, p.itemCount == 1 ? '' : 's', shortDate(p.createdAt)]), trailing: RowValue(p.totalAmount.toStringAsFixed(2))),
                ),
    );

    return Scaffold(
      appBar: AppTopBar(title: tr('Purchases')),
      // Only managers raise orders; anyone here may book goods in.
      floatingActionButton: _showOrders && !isManager(context.watch<AuthProvider>().role) ? null : FloatingActionButton.extended(
        onPressed: _showOrders ? _newOrder : _record,
        icon: const Icon(LucideIcons.plus),
        label: Text(_showOrders ? tr('New order') : tr('Record purchase')),
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
          child: FilterChips<bool>(options: {false: tr('Received'), true: tr('Orders')}, selected: _showOrders, onSelected: (v) => setState(() => _showOrders = v)),
        ),
        Expanded(child: _showOrders ? OrdersView(key: _ordersKey) : received),
      ]),
    );
  }
}
