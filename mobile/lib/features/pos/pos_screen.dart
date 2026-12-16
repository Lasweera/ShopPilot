import '../../core/format.dart';
import '../../core/offline/local_database.dart';
import '../../core/api/api_client.dart';
import 'dart:convert';
import '../helpers/product_card.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/services.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/app_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'pos_provider.dart';
import 'checkout_dialog.dart';
import 'barcode_scan_screen.dart';
import 'pos_dialogs.dart';
import '../auth/auth_provider.dart';
import '../customers/customer_picker.dart';
import '../../core/offline/connectivity_provider.dart';
import '../business/business_provider.dart';
import '../../core/models/cart.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/models/tax.dart';
import '../items/items_screen.dart';
import '../orders/receipt_screen.dart';
import '../widgets/empty_state.dart';
import '../widgets/offline_banner.dart';
import '../widgets/icon_tile.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/api/api_exception.dart';
import '../approvals/ask_manager.dart';
import '../../core/i18n.dart';

const _orderTypes = {'DINE_IN': 'Dine-in', 'TAKEAWAY': 'Takeaway', 'DELIVERY': 'Delivery'};

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

/// Cashiers may discount up to the owner's limit; other roles up to anything.
/// Null means no limit.
double? _discountLimit(BuildContext context) {
  // Online, going over the limit is allowed and a manager is asked at payment.
  if (context.read<AuthProvider>().role != 'CASHIER' || context.read<ConnectivityProvider>().isOnline) return null;
  final percent = context.read<BusinessProvider>().business?.cashierMaxDiscountPercent ?? 0;
  return roundMoney(context.read<PosProvider>().grossTotal * percent / 100);
}

void _notify(BuildContext context, String message, {bool isError = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: isError ? AppColors.danger : null));
}

class _PosScreenState extends State<PosScreen> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  String? _category;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PosProvider>().loadItems();
      context.read<PosProvider>().loadHeldSales();
      final pos = context.read<PosProvider>();
      final business = context.read<BusinessProvider>();
      pos.loadPricing();
      business.load().then((_) {
        if (business.business != null) pos.pricing = Pricing.of(business.business);
      });
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Enter in the search box. A USB or Bluetooth scanner types the code and
  /// presses Enter, so this is how scans arrive at a counter.
  void _submitSearch(String text) {
    final pos = context.read<PosProvider>();
    var item = pos.findByCode(text);
    if (item == null && text.trim().isNotEmpty) {
      final matches = pos.search(text, category: _category);
      if (matches.length == 1) item = matches.first;
    }
    if (item != null) {
      addItemToCart(context, item);
      setState(_searchController.clear);
    } else if (text.trim().isNotEmpty) {
      _notify(context, tr('No single item matches "{0}"', [text.trim()]));
    }
    _searchFocus.requestFocus();
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final pos = context.read<PosProvider>();
    final item = pos.findByCode(code);
    if (item == null) {
      _notify(context, tr('No item has the barcode {0}', [code]), isError: true);
    } else {
      final plain = !item.trackSerial && !item.isFractional;
      addItemToCart(context, item);
      if (plain) _notify(context, tr('Added {0}', [item.name]));
    }
  }

  Future<void> _addCustomItem() async {
    final input = await showCustomItemDialog(context);
    if (input == null || !mounted) return;
    context.read<PosProvider>().addCustomItem(name: input.name, price: input.price, quantity: input.quantity);
  }

  Future<void> _openCheckout() async {
    final pos = context.read<PosProvider>();
    final limit = _discountLimit(context);
    // The cart can change after a discount was given, so check again here.
    if (limit != null && pos.totalDiscount > limit + 0.001) {
      _notify(context, tr('The discount is over your limit of {0}. Reduce it to continue.', [limit.toStringAsFixed(2)]), isError: true);
      return;
    }
    final business = context.read<BusinessProvider>().business;
    final online = context.read<ConnectivityProvider>().isOnline;
    // Only the server keeps what people owe and their points.
    final creditCustomer = online ? pos.customer?.name : null;
    final pointsValue = online && (business?.loyaltyEnabled ?? false) ? roundMoney((pos.customer?.points ?? 0) * business!.pointValue) : 0.0;
    final payments = await showDialog<List<Map<String, dynamic>>>(context: context, builder: (_) => CheckoutDialog(ownTypes: business?.paymentTypes ?? const [], total: pos.total, creditCustomer: creditCustomer, creditLeft: pos.customer?.creditLeft, storeCredit: pos.customer?.storeCredit ?? 0, pointsValue: pointsValue));
    if (payments == null || !mounted) return;

    try {
      final user = context.read<AuthProvider>().currentUser;
      final sale = await withApproval(context, (ids) => pos.checkout(payments: payments, staffId: user?['id'] as String?, cashierName: user?['name'] as String?, approvalIds: ids));
      if (sale == null) return;
      if (mounted) await context.read<SyncService>().refreshCounts();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(sale: sale, justSold: true)));
    } catch (e) {
      if (!mounted) return;
      _notify(context, e is ApiException ? e.message : tr('Checkout failed'), isError: true);
    }
  }

  void _showHeldSales() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => Consumer<PosProvider>(
        builder: (sheetContext, pos, _) => pos.heldSales.isEmpty
            ? SizedBox(height: 160, child: Center(child: Text(tr('No held sales'), style: const TextStyle(color: AppColors.muted))))
            : ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(12),
                children: [
                  Padding(padding: const EdgeInsets.all(4), child: Text(tr('Held sales on this device'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
                  for (final held in pos.heldSales)
                    ListTile(
                      title: Text(tr('{0} item{1} · {2}', [held.itemCount, held.itemCount == 1 ? '' : 's', held.total.toStringAsFixed(2)])),
                      subtitle: Text('${TimeOfDay.fromDateTime(held.createdAt).format(sheetContext)} · ${tr(_orderTypes[held.orderType]!)}${held.tableLabel.isNotEmpty ? ' · Table ${held.tableLabel}' : ''}'),
                      trailing: IconButton(tooltip: tr('Discard'), icon: const Icon(LucideIcons.trash2, color: AppColors.danger), onPressed: () async {
                        if (await confirmDestructive(sheetContext, title: tr('Discard this held sale?'), message: tr('It can\'t be brought back.'), action: tr('Discard'))) pos.discardHeldSale(held);
                      }),
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        final missing = await pos.resumeSale(held);
                        if (missing > 0 && mounted) _notify(context, tr('{0} item(s) no longer exist and were left out', [missing]), isError: true);
                      },
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _editOrderDetails() async {
    final pos = context.read<PosProvider>();
    String type = pos.orderType;
    final tableController = TextEditingController(text: pos.tableLabel);

    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Order details'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: _orderTypes.entries.map((e) {
                  final selected = type == e.key;
                  return ChoiceChip(label: Text(tr(e.value)), selected: selected, onSelected: (_) => setSheetState(() => type = e.key));
                }).toList(),
              ),
              const SizedBox(height: 16),
              TextField(controller: tableController, decoration: InputDecoration(labelText: tr('Table (optional)'))),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () {
                  pos.setOrderType(type);
                  pos.setTableLabel(tableController.text.trim());
                  Navigator.of(sheetContext).pop();
                },
                child: Text(tr('Done')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openCart() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppTopBar(title: tr('Cart')),
        body: SafeArea(child: _CartPanel(onEditDetails: _editOrderDetails, onPay: _openCheckout)),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pos = context.watch<PosProvider>();
    final role = context.watch<AuthProvider>().role;
    final business = context.watch<BusinessProvider>().business;
    final canAddCustom = role != 'CASHIER' || (business?.cashierCanAddCustomItem ?? false) || context.watch<ConnectivityProvider>().isOnline;
    // A category can disappear when the catalogue reloads.
    final category = pos.categories.contains(_category) ? _category : null;
    final query = _searchController.text;

    Widget squareButton(String tooltip, IconData icon, VoidCallback onPressed) => Padding(
          padding: const EdgeInsets.only(left: 8),
          child: IconButton.outlined(
            tooltip: tooltip,
            icon: Icon(icon, color: AppColors.ink),
            onPressed: onPressed,
            style: IconButton.styleFrom(
              backgroundColor: AppColors.surface,
              side: const BorderSide(color: AppColors.line),
              fixedSize: const Size(48, 48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        );

    final screen = Scaffold(
      appBar: AppTopBar(
        title: tr('Point of Sale'),
        actions: [
          IconButton(
            tooltip: tr('Held sales'),
            icon: Badge(isLabelVisible: pos.heldSales.isNotEmpty, label: Text('${pos.heldSales.length}'), child: const Icon(LucideIcons.circlePause)),
            onPressed: _showHeldSales,
          ),
        ],
      ),
      body: LayoutBuilder(builder: (context, constraints) {
        final isWide = constraints.maxWidth > 700;
        final itemGrid = Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    autofocus: isWide,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(hintText: isWide ? tr('Name, SKU or barcode (F2)') : tr('Name, SKU or barcode'), prefixIcon: const Icon(LucideIcons.search, size: 20, color: AppColors.muted)),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: _submitSearch,
                  ),
                ),
                if (canScanWithCamera) squareButton(tr('Scan barcode'), LucideIcons.scanBarcode, _scan),
                if (canAddCustom) squareButton(tr('Add custom item'), LucideIcons.plus, _addCustomItem),
              ]),
            ),
            if (pos.categories.isNotEmpty)
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  children: [
                    for (final name in <String?>[null, ...pos.categories])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Center(child: ChoiceChip(label: Text(name ?? tr('All')), selected: category == name, onSelected: (_) => setState(() => _category = name))),
                      ),
                  ],
                ),
              ),
            Expanded(child: _ItemGrid(pos: pos, items: pos.search(query, category: category), isSearching: query.isNotEmpty || category != null)),
          ],
        );

        return Column(children: [
          const OfflineBanner(),
          Expanded(
            child: isWide
                ? Row(children: [
                    Expanded(child: itemGrid),
                    const VerticalDivider(width: 1),
                    SizedBox(width: 340, child: _CartPanel(onEditDetails: _editOrderDetails, onPay: _openCheckout)),
                  ])
                : itemGrid,
          ),
          if (!isWide && pos.cartCount > 0) _CartBar(count: pos.cartCount, total: pos.total, onTap: _openCart),
        ]);
      }),
    );

    // Cashier shortcuts for a counter with a keyboard.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): _searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f8): () {
          if (pos.cartLines.isNotEmpty) pos.holdSale();
        },
        const SingleActivator(LogicalKeyboardKey.f9): () {
          if (pos.cartLines.isNotEmpty) _openCheckout();
        },
      },
      child: screen,
    );
  }
}

/// The way into the cart on a phone: what's in it and what it costs.
class _CartBar extends StatelessWidget {
  final int count;
  final double total;
  final VoidCallback onTap;
  const _CartBar({required this.count, required this.total, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Tooltip(
        message: tr('Cart'),
        child: Material(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              child: Row(children: [
                const Icon(LucideIcons.shoppingCart, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text(tr(count == 1 ? '{0} item' : '{0} items', [count]), style: style)),
                Text(AppFormat.money(total), style: style.copyWith(fontSize: 18, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemGrid extends StatelessWidget {
  final PosProvider pos;
  final List<Item> items;
  final bool isSearching;
  const _ItemGrid({required this.pos, required this.items, required this.isSearching});

  @override
  Widget build(BuildContext context) {
    if (pos.isLoadingItems) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) {
      if (isSearching) return Center(child: Text(tr('No items match your search'), style: const TextStyle(color: AppColors.muted)));
      return EmptyState(
        icon: LucideIcons.store,
        title: tr('Welcome! Let\'s add your first item'),
        message: tr('Your menu is empty. Add items so they show up here to sell.'),
        action: ElevatedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ItemsScreen())), child: Text(tr('Add an item'))),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Three across on a phone, more as the screen gets wider.
        final crossAxisCount = (constraints.maxWidth / 150).floor().clamp(2, 8);
        // Taller when the phone's text size is turned up.
        final extent = 72 + MediaQuery.textScalerOf(context).scale(78);

        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: crossAxisCount, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: extent),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            final onHand = pos.stock[item.id] ?? 0;
            final low = onHand <= item.minStock;
            return Material(
              color: AppColors.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => addItemToCart(context, item),
                onLongPress: () => showProductCard(context, item),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconTile(text: item.name, size: 34),
                      const SizedBox(height: 6),
                      Expanded(child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13, height: 1.2))),
                      Text(AppFormat.money(item.basePrice), maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, fontFeatures: tabularFigures)),
                      Text(
                        onHand <= 0 ? tr('Out of stock') : low ? tr('Low: {0} left', [fmtQty(onHand)]) : tr('{0} left', [fmtQty(onHand)]),
                        maxLines: 1,
                        style: TextStyle(color: onHand <= 0 ? AppColors.danger : low ? AppColors.warning : AppColors.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _CartPanel extends StatelessWidget {
  final VoidCallback onEditDetails;
  final VoidCallback onPay;
  const _CartPanel({required this.onEditDetails, required this.onPay});

  Future<void> _discountLine(BuildContext context, CartLine line) async {
    final pos = context.read<PosProvider>();
    final limit = _discountLimit(context);
    // What's left of the limit once the other discounts are counted.
    final room = limit == null ? null : roundMoney(limit - pos.totalDiscount + line.discountAmount);
    final choice = await showDiscountDialog(context, title: tr('Discount on {0}', [line.item.name]), base: line.gross, current: line.discount, maxAmount: room);
    if (choice != null) pos.setLineDiscount(line, choice.discount);
  }

  Future<void> _changePrice(BuildContext context, CartLine line) async {
    final pos = context.read<PosProvider>();
    if (line.item.isCustom) return;
    final text = await askText(context, title: tr('Price of one {0}', [line.item.name]), label: tr('Price'), initial: line.unitPrice.toStringAsFixed(2));
    final price = double.tryParse(text ?? '');
    if (price != null && price > 0) pos.setPrice(line, price);
  }

  Future<void> _discountBill(BuildContext context) async {
    final pos = context.read<PosProvider>();
    final limit = _discountLimit(context);
    final room = limit == null ? null : roundMoney(limit - pos.totalDiscount + pos.billDiscountAmount);
    final choice = await showDiscountDialog(context, title: tr('Discount on the bill'), base: pos.subtotal, current: pos.billDiscount, maxAmount: room);
    if (choice != null) pos.setBillDiscount(choice.discount);
  }

  @override
  Widget build(BuildContext context) {
    final pos = context.watch<PosProvider>();
    final empty = pos.cartLines.isEmpty;

    return Material(
      color: AppColors.surface,
      child: Column(
        children: [
          InkWell(
            onTap: onEditDetails,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
              child: Row(
                children: [
                  const Icon(LucideIcons.utensils, size: 18, color: AppColors.muted),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${tr(_orderTypes[pos.orderType]!)}${pos.tableLabel.isNotEmpty ? ' · Table ${pos.tableLabel}' : ''}', style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
                  const Icon(LucideIcons.pencil, size: 16, color: AppColors.muted),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: () async {
              final chosen = await showCustomerPicker(context);
              if (chosen != null) {
                pos.setCustomer(SaleCustomer(
                  id: chosen.id,
                  name: chosen.name,
                  discountPercent: chosen.group?['discountPercent'] ?? 0,
                  wholesale: chosen.group?['wholesale'] ?? false,
                  points: chosen.points,
                  storeCredit: chosen.balance < 0 ? -chosen.balance : 0,
                  creditLeft: chosen.creditLimit == null ? null : roundMoney(chosen.creditLimit! - chosen.balance),
                ));
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              constraints: const BoxConstraints(minHeight: 44),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
              child: Row(children: [
                const Icon(LucideIcons.contact, size: 18, color: AppColors.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(pos.customer?.name ?? tr('Add customer'), overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: pos.customer == null ? FontWeight.w400 : FontWeight.w600, color: pos.customer == null ? AppColors.muted : AppColors.ink)),
                ),
                if (pos.customer != null) IconButton(tooltip: tr('Remove customer'), onPressed: () => pos.setCustomer(null), icon: const Icon(LucideIcons.x, size: 16)),
              ]),
            ),
          ),
          if (pos.exchangeOfId != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Text(tr('Replacement for returned goods'), style: const TextStyle(color: AppColors.warning, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          Expanded(
            child: empty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(LucideIcons.shoppingCart, size: 40, color: AppColors.muted),
                        const SizedBox(height: 8),
                        Text(tr('Tap an item to add it'), style: const TextStyle(color: AppColors.muted)),
                        const _UsualItems(),
                      ]),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      for (final line in pos.cartLines)
                        Padding(
                          padding: const EdgeInsets.only(left: 12, right: 4, top: 4, bottom: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(line.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                                    Text(
                                      '${line.unitPrice.toStringAsFixed(2)}${line.override != null ? ' (${tr('changed')})' : ''}${line.discountAmount > 0 ? ' · ${line.discount!.label} off' : ''}${line.serials.isEmpty ? '' : ' · ${line.serials.join(', ')}'}',
                                      style: TextStyle(color: line.discountAmount > 0 ? AppColors.success : AppColors.muted, fontSize: 12),
                                    ),
                                    if (line.belowCost) const _BelowCost(),
                                  ],
                                ),
                              ),
                              line.item.isFractional
                                  ? OutlinedButton(onPressed: () => askQuantity(context, line.item), child: Text('${fmtQty(line.quantity)} ${line.item.unit}'))
                                  : _QtyStepper(quantity: line.quantity, onDecrement: () => context.read<PosProvider>().decrementCart(line.item, line.unit), onIncrement: () => line.unit != null ? addWithUnit(context, line.item, preselect: line.unit) : addItemToCart(context, line.item)),
                              const SizedBox(width: 8),
                              SizedBox(width: 56, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(AppFormat.money(line.total), style: const TextStyle(fontWeight: FontWeight.w600)))),
                              PopupMenuButton<String>(
                                tooltip: tr('Line options'),
                                padding: EdgeInsets.zero,
                                icon: const Icon(LucideIcons.ellipsisVertical, size: 18),
                                onSelected: (v) => switch (v) {
                                  'discount' => _discountLine(context, line),
                                  'price' => _changePrice(context, line),
                                  _ => pos.removeLine(line),
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(value: 'discount', child: Text(tr('Discount'))),
                                  PopupMenuItem(value: 'price', child: Text(tr('Change price'))),
                                  PopupMenuItem(value: 'remove', child: Text(tr('Remove'))),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (pos.billBelowCost && !pos.cartLines.any((l) => l.belowCost)) const _BelowCost(),
                if (pos.totalDiscount > 0)
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(tr('Discount'), style: const TextStyle(color: AppColors.muted)),
                    Text('-${AppFormat.money(pos.totalDiscount)}', style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600)),
                  ]),
                if (pos.bill.tax > 0)
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(pos.pricing.inclusive ? tr('Includes {0}', [pos.pricing.taxName]) : pos.pricing.taxName, style: const TextStyle(color: AppColors.muted)),
                    Text(AppFormat.money(pos.bill.tax), style: const TextStyle(color: AppColors.muted)),
                  ]),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(tr('Total'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  Text(AppFormat.money(pos.total), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 28)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: empty ? null : () => _discountBill(context), child: Text(tr('Discount'), maxLines: 1))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton(onPressed: empty ? null : pos.holdSale, child: Text(tr('Hold'), maxLines: 1))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton(onPressed: empty
                      ? null
                      : () async {
                          if (await confirmDestructive(context, title: tr('Clear the cart?'), message: tr('Every line and discount in this sale will be removed.'), action: tr('Clear'))) pos.clearCart();
                        }, child: Text(tr('Clear'), maxLines: 1))),
                ]),
                const SizedBox(height: 8),
                ElevatedButton(
                  onPressed: empty ? null : onPay,
                  child: Text(empty ? tr('Charge') : tr('Charge {0}', [AppFormat.money(pos.total)])),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QtyStepper extends StatelessWidget {
  final double quantity;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  const _QtyStepper({required this.quantity, required this.onDecrement, required this.onIncrement});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _stepButton(LucideIcons.minus, onDecrement),
      SizedBox(width: 24, child: Text(fmtQty(quantity), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600))),
      _stepButton(LucideIcons.plus, onIncrement),
    ]);
  }

  Widget _stepButton(IconData icon, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: AppColors.bg, border: Border.all(color: AppColors.line), borderRadius: BorderRadius.circular(8)), child: Icon(icon, size: 14)),
      );
}

/// A warning only: the sale can still go ahead.
class _BelowCost extends StatelessWidget {
  const _BelowCost();

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(LucideIcons.triangleAlert, size: 12, color: AppColors.warning),
        const SizedBox(width: 4),
        Flexible(child: Text(tr('Below cost'), style: const TextStyle(color: AppColors.warning, fontSize: 12, fontWeight: FontWeight.w600))),
      ]);
}

/// What this shop sells most, with the amount usually bought, from its own recent sales. No guessing.
class _UsualItems extends StatefulWidget {
  const _UsualItems();

  @override
  State<_UsualItems> createState() => _UsualItemsState();
}

class _UsualItemsState extends State<_UsualItems> {
  List<Map<String, dynamic>> _usual = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await LocalDatabase.getCache('usual_items');
      if (saved != null && mounted) setState(() => _usual = [for (final r in jsonDecode(saved) as List) Map<String, dynamic>.from(r)]);
      final fresh = await context.read<ApiClient>().get('/items/usual') as List;
      await LocalDatabase.setCache('usual_items', jsonEncode(fresh));
      if (mounted) setState(() => _usual = [for (final r in fresh) Map<String, dynamic>.from(r)]);
    } catch (_) {
      // offline: the saved list stands
    }
  }

  Future<void> _add(Map<String, dynamic> u) async {
    final pos = context.read<PosProvider>();
    final item = pos.items.where((i) => i.id == u['itemId']).firstOrNull;
    if (item == null) return;
    final amount = (u['usualQuantity'] as num).toDouble();
    // Whole units go straight in; weighed or serial items ask as usual.
    if (item.isFractional || item.trackSerial || amount != amount.roundToDouble() || amount > 20) {
      await addItemToCart(context, item);
      return;
    }
    for (var n = 0; n < amount; n++) {
      pos.addToCart(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = context.watch<PosProvider>().items;
    final shown = _usual.where((u) => items.any((i) => i.id == u['itemId'])).take(8).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(children: [
        Text(tr('Usual items'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: AppColors.muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          for (final u in shown)
            ActionChip(
              label: Text('${u['name']}${(u['usualQuantity'] as num) == 1 ? '' : ' x${fmtQty((u['usualQuantity'] as num).toDouble())}'}'),
              onPressed: () => _add(u),
            ),
        ]),
      ]),
    );
  }
}
