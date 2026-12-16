import '../../core/pick_file.dart';
import '../insights/capture.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../business/business_provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/models/purchasing.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../inventory/inventory_provider.dart';
import '../pos/pos_provider.dart';
import '../suppliers/suppliers_provider.dart';
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/item_picker.dart';
import '../widgets/search_field.dart';
import 'purchases_provider.dart';
import '../../core/i18n.dart';

String _today() => DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '');

class _Line {
  final String itemId;
  final String name;
  final bool trackSerial;
  final double? ordered;
  final batch = TextEditingController(text: _today());
  final quantity = TextEditingController();
  final damaged = TextEditingController();
  final cost = TextEditingController();
  final price = TextEditingController();
  final serials = TextEditingController();
  DateTime? expiry;
  final String packName;
  final double packSize; // 0 = not bought in packs
  bool inPacks = false;

  _Line({required this.itemId, required this.name, this.trackSerial = false, this.ordered, double? qty, double? unitCost, double? salePrice, String? packName, double? packSize})
      : packName = (packName ?? '').isEmpty ? 'pack' : packName!,
        packSize = packSize ?? 0 {
    if (qty != null) quantity.text = fmtQty(qty);
    if (unitCost != null) cost.text = unitCost.toStringAsFixed(2);
    if (salePrice != null) price.text = salePrice.toStringAsFixed(2);
  }

  double get qty => double.tryParse(quantity.text) ?? 0;
  double get total => qty * (double.tryParse(cost.text) ?? 0);
  double get each => inPacks ? packSize : 1;
  /// What reaches the shelf, and what one of those cost.
  double get units => roundQty(qty * each);
  double get unitCost => ((double.tryParse(cost.text) ?? 0) / each * 100).roundToDouble() / 100;

  /// Switches the typed figures between single units and packs.
  void usePacks(bool packs) {
    final factor = packs ? 1 / packSize : packSize;
    for (final c in [quantity, damaged]) {
      final n = double.tryParse(c.text);
      if (n != null) c.text = fmtQty(roundQty(n * factor));
    }
    final price = double.tryParse(cost.text);
    if (price != null) cost.text = (price / factor).toStringAsFixed(2);
    inPacks = packs;
  }
  List<String> get serialList => serials.text.split(RegExp(r'[,\n]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
}

/// Books goods in with the supplier's invoice, against a purchase order or on their own.
class ReceiveScreen extends StatefulWidget {
  final PurchaseOrder? order;
  const ReceiveScreen({super.key, this.order});

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final _formKey = GlobalKey<FormState>();
  final _clientRef = const Uuid().v4();
  final _invoice = TextEditingController();
  final _tax = TextEditingController();
  final _paid = TextEditingController();
  String _paidBy = 'CASH';
  DateTime? _dueDate;
  String? _supplierId;
  final List<_Line> _lines = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _supplierId = widget.order?.supplierId;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pos = context.read<PosProvider>();
      context.read<SuppliersProvider>().loadAll().catchError((_) {});
      await pos.loadItems();
      if (!mounted || widget.order == null) return;
      final known = {for (final i in pos.items) i.id: i};
      setState(() {
        for (final l in widget.order!.lines.where((l) => l.outstanding > 0)) {
          _lines.add(_Line(itemId: l.itemId, name: l.name, trackSerial: l.trackSerial, ordered: l.outstanding, qty: l.outstanding, unitCost: l.unitCost, salePrice: known[l.itemId]?.basePrice, packName: known[l.itemId]?.packName, packSize: known[l.itemId]?.packSize));
        }
      });
    });
  }

  double get _total => _lines.fold(0.0, (n, l) => n + l.total) + (double.tryParse(_tax.text) ?? 0);

  void _say(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _addLine() async {
    final Item? item = await pickItem(context);
    if (item == null) return;
    setState(() => _lines.add(_Line(itemId: item.id, name: item.name, trackSerial: item.trackSerial, unitCost: item.costPrice, salePrice: item.basePrice, packName: item.packName, packSize: item.packSize)));
  }

  /// Fills the form from a photo of the supplier's invoice, for checking.
  Future<void> _scanInvoice({bool pdf = false}) async {
    final pos = context.read<PosProvider>();
    await pos.loadItems();
    if (!mounted) return;
    final read = await captureDocument(context, 'invoice', pdf: pdf);
    if (read == null || !mounted) return;
    final data = read.data;
    final known = {for (final i in pos.items) i.id: i};
    final missed = <String>[];
    setState(() {
      if (widget.order == null) _supplierId ??= data['supplierId'] as String?;
      if (data['invoiceNumber'] != null) _invoice.text = '${data['invoiceNumber']}';
      for (final l in (data['lines'] as List).cast<Map>()) {
        final item = known[l['itemId']];
        final quantity = l['quantity'] == null ? null : toNum(l['quantity']);
        final cost = l['unitCost'] == null ? null : toNum(l['unitCost']);
        if (item == null) {
          missed.add('${l['name']}${quantity == null ? '' : ' × ${fmtQty(quantity)}'}');
          continue;
        }
        final there = _lines.where((x) => x.itemId == item.id).firstOrNull;
        if (there == null) {
          _lines.add(_Line(itemId: item.id, name: item.name, trackSerial: item.trackSerial, qty: quantity, unitCost: cost ?? item.costPrice, salePrice: item.basePrice, packName: item.packName, packSize: item.packSize));
        } else {
          if (quantity != null) there.quantity.text = fmtQty(quantity);
          if (cost != null) there.cost.text = cost.toStringAsFixed(2);
        }
      }
    });
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Check against the invoice')),
        content: SingleChildScrollView(
          child: Text([
            tr('Read by AI, so compare every line before saving.'),
            if (data['supplier'] != null) tr('Supplier on invoice: {0}', [data['supplier']]),
            if (data['total'] != null) tr('Invoice total: {0}', [toNum(data['total']).toStringAsFixed(2)]),
            if (missed.isNotEmpty) tr('\nNot matched to a product, add these yourself:\n{0}', [missed.join('\n')]),
          ].join('\n')),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _save() async {
    if (_supplierId == null) return _say(tr('Choose the supplier'));
    if (_lines.isEmpty) return _say(tr('Add what arrived'));
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final online = context.read<ConnectivityProvider>().isOnline;
    try {
      if (!online && widget.order == null) {
        // Saved on this device and sent later, without the invoice details.
        final supplier = context.read<SuppliersProvider>().suppliers.firstWhere((s) => s.id == _supplierId);
        await context.read<PurchasesProvider>().record(supplierId: supplier.id, supplierName: supplier.name, lines: [
          for (final l in _lines) PurchaseLineInput(itemId: l.itemId, itemName: l.name, batchNumber: l.batch.text.trim(), quantity: l.units, unitCost: l.unitCost, salesPrice: double.parse(l.price.text), expireDate: l.expiry),
        ]);
        if (mounted) await context.read<SyncService>().refreshCounts();
        if (!mounted) return;
        _say(tr('Saved on this device'));
        Navigator.of(context).pop(true);
        return;
      }
      final result = await context.read<ApiClient>().post('/purchases', body: {
        'supplierId': _supplierId,
        if (widget.order != null) 'purchaseOrderId': widget.order!.id,
        'clientRef': _clientRef,
        if (_invoice.text.trim().isNotEmpty) 'invoiceNumber': _invoice.text.trim(),
        if (_dueDate != null) 'dueDate': _dueDate!.toIso8601String(),
        if (_tax.text.trim().isNotEmpty) 'tax': MoneyField.read(_tax),
        if (MoneyField.read(_paid) > 0) ...{'paid': MoneyField.read(_paid), 'paidBy': _paidBy},
        'items': [
          for (final l in _lines)
            {
              'itemId': l.itemId,
              'batchNumber': l.batch.text.trim(),
              'quantity': jsonQty(l.units),
              if ((double.tryParse(l.damaged.text) ?? 0) > 0) 'damaged': jsonQty(roundQty(double.parse(l.damaged.text) * l.each)),
              'unitCost': l.unitCost,
              'salesPrice': double.parse(l.price.text),
              if (l.expiry != null) 'expireDate': l.expiry!.toIso8601String(),
              if (l.trackSerial) 'serials': l.serialList,
            },
        ],
      });
      if (!mounted) return;
      context.read<InventoryProvider>().loadAll();
      context.read<PurchasesProvider>().loadAll().catchError((_) {});
      final changes = (result['costChanges'] as List?) ?? [];
      if (changes.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(tr('Costs have gone up')),
            content: Text(tr('{0}\n\nCheck the selling prices of these products.', [changes.map((c) => '${c['itemName']}: ${toNum(c['previous']).toStringAsFixed(2)} → ${toNum(c['now']).toStringAsFixed(2)} (+${fmtQty(toNum(c['percent']))}%)').join('\n')])),
            actions: [TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('OK'))],
          ),
        );
      }
      if (!mounted) return;
      _say(tr('Goods received'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _say(e is ApiException ? e.message : tr('Could not reach the server. Try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = context.watch<SuppliersProvider>().suppliers;
    const decimal = TextInputType.numberWithOptions(decimal: true);
    const gap = SizedBox(height: AppSpace.sm);

    String? number(String? v, {bool zero = true}) {
      final n = double.tryParse(v ?? '');
      return n == null || n < 0 || (!zero && n == 0) ? tr('Required') : null;
    }

    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: AppSpace.sm), Expanded(child: b)]);

    Widget line(_Line l) => Padding(
          key: ObjectKey(l),
          padding: const EdgeInsets.only(bottom: AppSpace.md),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                if (l.ordered != null) Text(tr('Ordered {0}', [fmtQty(l.ordered!)]), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                IconButton(tooltip: tr('Remove {0}', [l.name]), icon: const Icon(LucideIcons.x, size: 18), onPressed: () => setState(() => _lines.remove(l))),
              ]),
              if (l.packSize > 0)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(tr('Count by the {0} of {1}', [l.packName, fmtQty(l.packSize)])),
                  subtitle: l.inPacks ? Text(tr('{0} to stock at {1} each', [fmtQty(l.units), l.unitCost.toStringAsFixed(2)])) : null,
                  value: l.inPacks,
                  onChanged: (v) => setState(() => l.usePacks(v)),
                ),
              pair(
                TextFormField(controller: l.quantity, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Received')), validator: number, onChanged: (_) => setState(() {})),
                TextFormField(controller: l.damaged, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Damaged'))),
              ),
              gap,
              pair(
                TextFormField(controller: l.cost, keyboardType: decimal, decoration: InputDecoration(labelText: l.inPacks ? tr('Cost per {0}', [l.packName]) : tr('Unit cost')), validator: (v) => number(v, zero: false), onChanged: (_) => setState(() {})),
                TextFormField(controller: l.price, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Selling price')), validator: (v) => number(v, zero: false)),
              ),
              gap,
              pair(
                TextFormField(controller: l.batch, decoration: InputDecoration(labelText: tr('Batch')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
                OutlinedButton(
                  onPressed: () async {
                    final picked = await showDatePicker(context: context, initialDate: l.expiry ?? DateTime.now().add(const Duration(days: 90)), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 3650)));
                    if (picked != null) setState(() => l.expiry = picked);
                  },
                  child: Text(l.expiry == null ? tr('Expiry date') : tr('Exp. {0}', [shortDate(l.expiry!)])),
                ),
              ),
              if (l.trackSerial) ...[
                gap,
                TextFormField(controller: l.serials, minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: tr('Serial numbers'), helperText: tr('One per line')), validator: (_) => l.serialList.toSet().length == l.units ? null : tr('One different serial per unit received')),
              ],
            ]),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(widget.order == null ? tr('Record purchase') : tr('Receive order {0}', [widget.order!.number]))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? tr('Saving…') : tr('Save {0}', [_total.toStringAsFixed(2)]))),
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (widget.order != null)
                  Padding(padding: const EdgeInsets.only(bottom: AppSpace.md), child: Text(widget.order!.supplierName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)))
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.md),
                    child: DropdownButtonFormField<String>(initialValue: _supplierId, decoration: InputDecoration(labelText: tr('Supplier')), items: [for (final s in suppliers) DropdownMenuItem(value: s.id, child: Text(s.name))], onChanged: (v) => setState(() => _supplierId = v)),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(children: [
                    if (context.read<BusinessProvider>().business?.aiFeatures ?? false) TextButton.icon(onPressed: _scanInvoice, icon: const Icon(LucideIcons.camera, size: 18), label: Text(tr('Fill from a photo of the invoice'))),
                    if (canPickFile && (context.read<BusinessProvider>().business?.aiFeatures ?? false)) TextButton.icon(onPressed: () => _scanInvoice(pdf: true), icon: const Icon(LucideIcons.fileText, size: 18), label: Text(tr('Or from a PDF'))),
                  ]),
                ),
                for (final l in _lines) line(l),
                OutlinedButton.icon(onPressed: _addLine, icon: const Icon(LucideIcons.plus, size: 18), label: Text(tr('Add product'))),
                const SizedBox(height: AppSpace.lg),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(tr('Invoice and payment'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: AppSpace.md),
                    pair(
                      TextFormField(controller: _invoice, decoration: InputDecoration(labelText: tr('Invoice number'))),
                      TextFormField(controller: _tax, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Tax')), onChanged: (_) => setState(() {})),
                    ),
                    gap,
                    OutlinedButton.icon(
                      icon: const Icon(LucideIcons.calendarClock, size: 18),
                      label: Text(_dueDate == null ? tr('Pay by (optional)') : tr('Pay by {0}', [shortDate(_dueDate!)])),
                      onPressed: () async {
                        final picked = await showDatePicker(context: context, initialDate: _dueDate ?? DateTime.now().add(const Duration(days: 30)), firstDate: DateTime.now().subtract(const Duration(days: 365)), lastDate: DateTime.now().add(const Duration(days: 1095)));
                        if (picked != null) setState(() => _dueDate = picked);
                      },
                    ),
                    gap,
                    TextFormField(controller: _paid, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Paid now'), helperText: tr('The rest is owed to the supplier')), validator: (v) => (double.tryParse(v ?? '') ?? 0) > _total + 0.001 ? tr('More than the invoice') : null),
                    gap,
                    FilterChips<String>(options: {'CASH': tr('Cash'), 'CARD': tr('Card'), 'BANK_TRANSFER': tr('Bank transfer'), 'OTHER': tr('Other')}, selected: _paidBy, onSelected: (v) => setState(() => _paidBy = v)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
