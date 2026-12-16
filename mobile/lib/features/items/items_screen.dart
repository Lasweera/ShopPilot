import '../helpers/product_card.dart';
import '../home/destinations.dart';
import 'labels_screen.dart';
import '../business/business_provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../widgets/stock_badge.dart';
import '../../core/models/numbers.dart';
import 'product_form.dart';
import 'quick_add.dart';
import 'product_tools.dart';
import '../widgets/states.dart';
import '../widgets/search_field.dart';
import '../widgets/data_view.dart';
import '../widgets/app_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../pos/pos_provider.dart';
import '../auth/auth_provider.dart';
import '../../core/models/item.dart';
import '../widgets/empty_state.dart';
import '../widgets/list_row_card.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

enum _Stock { all, low, out }

enum _Sort {
  name('Name'),
  price('Price'),
  stock('Stock');

  final String label;
  const _Sort(this.label);
}

class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key});

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  String _query = '';
  String? _category;
  _Stock _stock = _Stock.all;
  _Sort _sort = _Sort.name;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<PosProvider>().loadItems());
  }

  /// Products ticked for a bulk change; null when not selecting.
  Set<String>? _selected;

  /// Adds an item, or edits [item] when one is given.
  Future<void> _open([Item? item]) async {
    // Simple mode adds a new product with a short form; Advanced opens the full one.
    if (item == null && !(context.read<BusinessProvider>().business?.advancedMode ?? false)) {
      await showQuickAdd(context);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductForm(item: item)));
  }

  Future<void> _tool(String tool, List<Item> shown) async {
    final pos = context.read<PosProvider>();
    switch (tool) {
      case 'lookup':
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LookupScreen()));
      case 'select':
        setState(() => _selected = {});
      case 'labels':
        final currency = context.read<BusinessProvider>().business?.currencySymbol ?? '';
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => LabelsScreen(items: shown, currency: currency)));
      case 'export':
        await exportProducts(context, shown, pos.stock);
      case 'import':
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportProductsScreen()));
        await pos.loadItems();
      case 'archived':
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ArchivedProductsScreen()));
        await pos.loadItems();
    }
  }

  void _toggle(Item item) => setState(() => _selected!.contains(item.id) ? _selected!.remove(item.id) : _selected!.add(item.id));

  @override
  Widget build(BuildContext context) {
    final pos = context.watch<PosProvider>();
    // The server refuses these to cashiers, so don't offer them.
    final canEdit = isManager(context.watch<AuthProvider>().role);
    double onHand(Item item) => pos.stock[item.id] ?? 0;
    bool isLow(Item item) => onHand(item) <= item.minStock;
    final selected = _selected;
    final category = pos.categories.contains(_category) ? _category : null;
    final items = pos.search(_query, category: category).where((i) => switch (_stock) {
          _Stock.all => true,
          _Stock.low => onHand(i) > 0 && isLow(i),
          _Stock.out => onHand(i) <= 0,
        }).toList()
      ..sort((a, b) => switch (_sort) {
            _Sort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            _Sort.price => a.basePrice.compareTo(b.basePrice),
            _Sort.stock => onHand(a).compareTo(onHand(b)),
          });

    return Scaffold(
      appBar: AppTopBar(title: selected == null ? tr('Products') : tr('{0} selected', [selected.length]), actions: [
        if (selected != null) ...[
          IconButton(
            tooltip: tr('Change prices'),
            icon: const Icon(LucideIcons.tag, size: 20),
            onPressed: selected.isEmpty
                ? null
                : () async {
                    if (await showBulkPrice(context, pos.items.where((i) => selected.contains(i.id)).toList()) && mounted) {
                      setState(() => _selected = null);
                      await pos.loadItems();
                    }
                  },
          ),
          IconButton(tooltip: tr('Select all shown'), icon: const Icon(LucideIcons.listChecks, size: 20), onPressed: () => setState(() => _selected = {for (final i in items) i.id})),
          IconButton(tooltip: tr('Stop selecting'), icon: const Icon(LucideIcons.x, size: 20), onPressed: () => setState(() => _selected = null)),
        ],
        PopupMenuButton<_Sort>(
          tooltip: tr('Sort'),
          icon: const Icon(LucideIcons.arrowUpDown, size: 20),
          onSelected: (v) => setState(() => _sort = v),
          itemBuilder: (_) => [for (final s in _Sort.values) CheckedPopupMenuItem(value: s, checked: s == _sort, child: Text(tr('Sort by {0}', [tr(s.label).toLowerCase()])))],
        ),
        if (canEdit && selected == null)
          PopupMenuButton<String>(
            tooltip: tr('Product tools'),
            onSelected: (v) => _tool(v, items),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'lookup', child: Text(tr('Look up a product'))),
              PopupMenuItem(value: 'select', child: Text(tr('Select products'))),
              PopupMenuItem(value: 'import', child: Text(tr('Import'))),
              PopupMenuItem(value: 'export', child: Text(tr('Export'))),
              PopupMenuItem(value: 'labels', child: Text(tr('Print labels'))),
              PopupMenuItem(value: 'archived', child: Text(tr('Archived'))),
            ],
          ),
      ]),
      floatingActionButton: canEdit ? FloatingActionButton.extended(onPressed: _open, icon: const Icon(LucideIcons.plus), label: Text(tr('Add product'))) : null,
      body: pos.isLoadingItems && pos.items.isEmpty
          ? const LoadingState()
          : pos.items.isEmpty
              ? EmptyState(icon: LucideIcons.package, title: tr('No products yet'), message: tr('Add your products so they show up on the sales screen.'), action: canEdit ? ElevatedButton(onPressed: _open, child: Text(tr('Add product'))) : null)
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, AppSpace.sm),
                    child: SearchField(hint: tr('Search name, SKU or barcode'), onChanged: (v) => setState(() => _query = v)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
                    child: Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      FilterChips<_Stock>(options: {_Stock.all: tr('All stock'), _Stock.low: tr('Low'), _Stock.out: tr('Out')}, selected: _stock, onSelected: (v) => setState(() => _stock = v)),
                      if (pos.categories.isNotEmpty)
                        PopupMenuButton<String>(
                          tooltip: tr('Category'),
                          onSelected: (v) => setState(() => _category = v.isEmpty ? null : v),
                          itemBuilder: (_) => [
                            PopupMenuItem(value: '', child: Text(tr('All categories'))),
                            for (final c in pos.categories) PopupMenuItem(value: c, child: Text(c)),
                          ],
                          child: Chip(label: Text(category ?? tr('All categories')), avatar: const Icon(LucideIcons.listFilter, size: 14)),
                        ),
                    ]),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: pos.loadItems,
                      child: AppDataView<Item>(
                        items: items,
                        noMatches: tr('No products match'),
                        onTap: !canEdit ? null : (i) => selected == null ? _open(i) : _toggle(i),
                        columns: [
                          TableColumn(tr('Product'), (i) => Text(selected != null && selected.contains(i.id) ? '✓ ${i.name}' : i.name), flex: 4),
                          TableColumn('SKU', (i) => Text(i.sku ?? '—')),
                          TableColumn(tr('Barcode'), (i) => Text(i.barcode ?? '—'), flex: 3),
                          TableColumn(tr('Category'), (i) => Text(i.category ?? '—')),
                          TableColumn(tr('Price'), (i) => Text(i.basePrice.toStringAsFixed(2)), numeric: true),
                          TableColumn(tr('Stock'), (i) => Text(fmtQty(onHand(i))), numeric: true, flex: 1),
                          TableColumn(tr('Status'), (i) => StockBadge(onHand(i), limit: i.minStock), flex: 3),
                        ],
                        card: (i) => ListRowCard(
                          onTap: !canEdit ? null : () => selected == null ? _open(i) : _toggle(i),
                          title: selected != null && selected.contains(i.id) ? '✓ ${i.name}' : i.name,
                          subtitle: [i.category, i.sku, tr('{0} in stock', [fmtQty(onHand(i))])].where((v) => v != null && v.isNotEmpty).join(' · '),
                          trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            RowValue(i.basePrice.toStringAsFixed(2)),
                            if (isLow(i)) ...[const SizedBox(height: AppSpace.xs), StockBadge(onHand(i), limit: i.minStock)],
                          ]),
                        ),
                      ),
                    ),
                  ),
                ]),
    );
  }
}
