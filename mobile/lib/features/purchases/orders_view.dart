import '../auth/auth_provider.dart';
import '../home/destinations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/models/purchasing.dart';
import '../../core/theme/app_theme.dart';
import '../pos/pos_provider.dart';
import '../suppliers/suppliers_provider.dart';
import '../widgets/app_card.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/form_sheet.dart';
import '../widgets/item_picker.dart';
import '../widgets/list_row_card.dart';
import '../widgets/states.dart';
import '../widgets/status_pill.dart';
import 'receive_screen.dart';
import '../../core/i18n.dart';

StatusPill orderStatusPill(String status) => StatusPill(
      label: tr(orderStatusLabels[status] ?? status),
      color: switch (status) { 'RECEIVED' => AppColors.success, 'CANCELLED' => AppColors.danger, 'DRAFT' => AppColors.muted, _ => AppColors.warning },
    );

/// Every purchase order and where it stands.
class OrdersView extends StatefulWidget {
  const OrdersView({super.key});

  @override
  State<OrdersView> createState() => OrdersViewState();
}

class OrdersViewState extends State<OrdersView> {
  List<PurchaseOrder>? _orders;
  String? _error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => _error = null);
    try {
      final rows = await context.read<ApiClient>().get('/purchasing/orders') as List;
      if (mounted) setState(() => _orders = [for (final r in rows) PurchaseOrder.fromJson(Map<String, dynamic>.from(r))]);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Purchase orders need a connection.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return ErrorState(message: _error!, onRetry: load);
    final orders = _orders;
    if (orders == null) return const LoadingState();
    if (orders.isEmpty) return Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(tr('No purchase orders yet'), style: const TextStyle(color: AppColors.muted))));
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, 96), children: [
        for (final o in orders)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.sm),
            child: ListRowCard(
              title: tr('Order {0} · {1}', [o.number, o.supplierName]),
              subtitle: '${shortDate(o.createdAt)} · ${o.total.toStringAsFixed(2)}',
              trailing: orderStatusPill(o.status),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderScreen(order: o)));
                if (mounted) load();
              },
            ),
          ),
      ]),
    );
  }
}

/// One order: send it, receive against it or cancel it.
class OrderScreen extends StatelessWidget {
  final PurchaseOrder order;
  const OrderScreen({super.key, required this.order});

  String get _text => [
        tr('Purchase order {0}', [order.number]),
        tr('To: {0}', [order.supplierName]),
        for (final l in order.lines) '${fmtQty(l.quantity)} ${l.unit} x ${l.name} @ ${l.unitCost.toStringAsFixed(2)}',
        tr('Total {0}', [order.total.toStringAsFixed(2)]),
        if (order.note?.isNotEmpty ?? false) order.note!,
      ].join('\n');

  Future<void> _post(BuildContext context, String action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<ApiClient>().post('/purchasing/orders/${order.id}/$action');
      messenger.showSnackBar(SnackBar(content: Text(done)));
      if (context.mounted) Navigator.of(context).pop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = order.status == 'DRAFT' || order.awaitingGoods;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Order {0}', [order.number])), actions: [
        if (isManager(context.read<AuthProvider>().role))
          IconButton(
            tooltip: tr('Order again'),
            icon: const Icon(LucideIcons.repeat, size: 20),
            onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => OrderEditor(copyOf: order))),
          ),
        IconButton(
          tooltip: tr('Copy order'),
          icon: const Icon(LucideIcons.copy, size: 20),
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            await Clipboard.setData(ClipboardData(text: _text));
            messenger.showSnackBar(SnackBar(content: Text(tr('Order copied. Paste it into a message to your supplier.'))));
          },
        ),
        if (order.status == 'DRAFT' && isManager(context.read<AuthProvider>().role))
          IconButton(
            tooltip: tr('Edit order'),
            icon: const Icon(LucideIcons.pencil, size: 20),
            onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => OrderEditor(order: order))),
          ),
      ]),
      bottomNavigationBar: !open || (order.status == 'DRAFT' && !isManager(context.read<AuthProvider>().role))
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: Row(children: [
                  if (isManager(context.read<AuthProvider>().role)) Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        if (await confirmDestructive(context, title: tr('Cancel order {0}?', [order.number]), message: tr('Goods already received stay in stock.'), action: tr('Cancel order')) && context.mounted) {
                          await _post(context, 'cancel', tr('Order cancelled'));
                        }
                      },
                      child: Text(tr('Cancel order')),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: order.status == 'DRAFT'
                        ? ElevatedButton(onPressed: () => _post(context, 'send', tr('Marked as ordered')), child: Text(tr('Mark ordered')))
                        : ElevatedButton(
                            onPressed: () async {
                              final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ReceiveScreen(order: order)));
                              if (done == true && context.mounted) Navigator.of(context).pop();
                            },
                            child: Text(tr('Receive goods')),
                          ),
                  ),
                ]),
              ),
            ),
      body: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
        Row(children: [Expanded(child: Text(order.supplierName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))), orderStatusPill(order.status)]),
        Text('${shortDate(order.createdAt)}${order.note?.isNotEmpty ?? false ? ' · ${order.note}' : ''}', style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: AppSpace.lg),
        AppCard(
          child: Column(children: [
            for (final l in order.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.name),
                      Text('${fmtQty(l.quantity)} ${l.unit} at ${l.unitCost.toStringAsFixed(2)}${l.received > 0 ? ' · ${fmtQty(l.received)} received' : ''}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                    ]),
                  ),
                  Text((l.quantity * l.unitCost).toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
                ]),
              ),
            const Divider(),
            Row(children: [Expanded(child: Text(tr('Total'), style: const TextStyle(fontWeight: FontWeight.w600))), Text(order.total.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w700))]),
          ]),
        ),
      ]),
    );
  }
}

class _Draft {
  final String itemId;
  final String name;
  final quantity = TextEditingController();
  final cost = TextEditingController();
  _Draft(this.itemId, this.name, double? qty, double? unitCost) {
    if (qty != null) quantity.text = fmtQty(qty);
    if (unitCost != null) cost.text = unitCost.toStringAsFixed(2);
  }
}

/// Writes a new order, or changes a draft. [suggested] fills the lines in advance.
class OrderEditor extends StatefulWidget {
  final PurchaseOrder? order;
  final List<({Item item, double quantity})> suggested;

  /// An earlier order to start a new one from.
  final PurchaseOrder? copyOf;
  const OrderEditor({super.key, this.order, this.suggested = const [], this.copyOf});

  @override
  State<OrderEditor> createState() => _OrderEditorState();
}

class _OrderEditorState extends State<OrderEditor> {
  final _formKey = GlobalKey<FormState>();
  late final _note = TextEditingController(text: widget.order?.note);
  late String? _supplierId = (widget.order ?? widget.copyOf)?.supplierId;
  late final List<_Draft> _lines = [
    for (final l in (widget.order ?? widget.copyOf)?.lines ?? <OrderLine>[]) _Draft(l.itemId, l.name, l.quantity, l.unitCost),
    for (final s in widget.suggested) _Draft(s.item.id, s.item.name, s.quantity, s.item.costPrice),
  ];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SuppliersProvider>().loadAll().catchError((_) {});
      context.read<PosProvider>().loadItems();
    });
  }

  double get _total => _lines.fold(0, (n, l) => n + (double.tryParse(l.quantity.text) ?? 0) * (double.tryParse(l.cost.text) ?? 0));

  Future<void> _save(bool ordered) async {
    final messenger = ScaffoldMessenger.of(context);
    if (_supplierId == null || _lines.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Choose a supplier and add a product'))));
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final body = {
      'supplierId': _supplierId,
      'note': _note.text.trim(),
      'ordered': ordered,
      'lines': [for (final l in _lines) {'itemId': l.itemId, 'quantity': jsonQty(double.parse(l.quantity.text)), 'unitCost': double.parse(l.cost.text)}],
    };
    try {
      final api = context.read<ApiClient>();
      widget.order == null ? await api.post('/purchasing/orders', body: body) : await api.patch('/purchasing/orders/${widget.order!.id}', body: body);
      messenger.showSnackBar(SnackBar(content: Text(ordered ? tr('Order saved as sent') : tr('Draft saved'))));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = context.watch<SuppliersProvider>().suppliers;
    const decimal = TextInputType.numberWithOptions(decimal: true);
    String? positive(String? v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? tr('Required') : null;

    return Scaffold(
      appBar: AppBar(title: Text(widget.order == null ? tr('New purchase order') : tr('Edit order {0}', [widget.order!.number]))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: _saving ? null : () => _save(false), child: Text(tr('Save draft')))),
            const SizedBox(width: AppSpace.sm),
            Expanded(child: ElevatedButton(onPressed: _saving ? null : () => _save(true), child: Text(tr('Save as sent')))),
          ]),
        ),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<String>(
              initialValue: suppliers.any((s) => s.id == _supplierId) ? _supplierId : null,
              decoration: InputDecoration(labelText: tr('Supplier')),
              items: [for (final s in suppliers) DropdownMenuItem(value: s.id, child: Text(s.name))],
              onChanged: (v) => setState(() => _supplierId = v),
            ),
            const SizedBox(height: AppSpace.md),
            for (final l in _lines)
              Padding(
                key: ObjectKey(l),
                padding: const EdgeInsets.only(bottom: AppSpace.md),
                child: AppCard(
                  child: Column(children: [
                    Row(children: [
                      Expanded(child: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                      IconButton(tooltip: tr('Remove {0}', [l.name]), icon: const Icon(LucideIcons.x, size: 18), onPressed: () => setState(() => _lines.remove(l))),
                    ]),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: TextFormField(controller: l.quantity, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Quantity')), validator: positive, onChanged: (_) => setState(() {}))),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(child: TextFormField(controller: l.cost, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Expected cost')), validator: positive, onChanged: (_) => setState(() {}))),
                    ]),
                  ]),
                ),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                final item = await pickItem(context);
                if (item != null) setState(() => _lines.add(_Draft(item.id, item.name, null, item.costPrice)));
              },
              icon: const Icon(LucideIcons.plus, size: 18),
              label: Text(tr('Add product')),
            ),
            const SizedBox(height: AppSpace.md),
            TextFormField(controller: _note, decoration: InputDecoration(labelText: tr('Note (optional)'))),
            const SizedBox(height: AppSpace.md),
            Text(tr('Expected total {0}', [_total.toStringAsFixed(2)]), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}
