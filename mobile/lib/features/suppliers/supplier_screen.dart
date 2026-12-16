import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/inventory_batch.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

const _entryLabels = {'PURCHASE': 'Purchase', 'PAYMENT': 'Payment', 'RETURN': 'Returned goods'};

/// What is owed to one supplier, and everything that led to it.
class SupplierScreen extends StatefulWidget {
  final String id;
  const SupplierScreen({super.key, required this.id});

  @override
  State<SupplierScreen> createState() => _SupplierScreenState();
}

class _SupplierScreenState extends State<SupplierScreen> {
  Map<String, dynamic>? _supplier;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final json = await context.read<ApiClient>().get('/purchasing/suppliers/${widget.id}');
      if (mounted) setState(() => _supplier = Map<String, dynamic>.from(json));
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Supplier accounts need a connection.'));
    }
  }

  Future<void> _pay() async {
    final api = context.read<ApiClient>();
    final amount = TextEditingController();
    final note = TextEditingController();
    final clientRef = const Uuid().v4();
    var method = 'CASH';
    final saved = await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (_, setState) => FormSheet(
          title: tr('Pay {0}', [_supplier!['name']]),
          action: tr('Record payment'),
          onSave: () => api.post('/purchasing/suppliers/${widget.id}/payments', body: {'amount': MoneyField.read(amount), 'method': method, 'note': note.text.trim(), 'clientRef': clientRef}),
          children: [
            MoneyField(controller: amount, label: tr('Amount')),
            FilterChips<String>(options: {'CASH': tr('Cash'), 'CARD': tr('Card'), 'BANK_TRANSFER': tr('Bank transfer'), 'OTHER': tr('Other')}, selected: method, onSelected: (v) => setState(() => method = v)),
            TextFormField(controller: note, decoration: InputDecoration(labelText: tr('Note (optional)'))),
          ],
        ),
      ),
    );
    if (saved) _load();
  }

  Future<void> _sendBack() async {
    final api = context.read<ApiClient>();
    final messenger = ScaffoldMessenger.of(context);
    final List<InventoryBatch> batches;
    try {
      final rows = await api.get('/inventory') as List;
      batches = [for (final r in rows) InventoryBatch.fromJson(Map<String, dynamic>.from(r))].where((b) => b.stock > 0).toList();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Returning goods needs a connection.'))));
      return;
    }
    if (!mounted) return;
    final quantity = TextEditingController();
    final reason = TextEditingController();
    final clientRef = const Uuid().v4();
    InventoryBatch? batch;
    final saved = await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (_, setState) => FormSheet(
          title: tr('Return goods'),
          subtitle: tr('Stock goes down and so does what you owe'),
          action: tr('Return to supplier'),
          onSave: () => api.post('/purchasing/returns', body: {
            'supplierId': widget.id,
            'reason': reason.text.trim(),
            'clientRef': clientRef,
            'lines': [{'inventoryId': batch!.id, 'quantity': jsonQty(double.parse(quantity.text))}],
          }),
          children: [
            DropdownButtonFormField<InventoryBatch>(
              isExpanded: true,
              initialValue: batch,
              decoration: InputDecoration(labelText: tr('From batch')),
              items: [for (final b in batches) DropdownMenuItem(value: b, child: Text('${b.itemName} · ${b.batchNumber} (${fmtQty(b.stock)})', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => batch = v),
              validator: (v) => v == null ? tr('Choose what goes back') : null,
            ),
            TextFormField(
              controller: quantity,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Quantity')),
              validator: (v) {
                final n = double.tryParse(v ?? '');
                if (n == null || n <= 0) return tr('Enter a quantity');
                return batch != null && n > batch!.stock ? tr('Only {0} in that batch', [fmtQty(batch!.stock)]) : null;
              },
            ),
            TextFormField(controller: reason, decoration: InputDecoration(labelText: tr('Reason')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
          ],
        ),
      ),
    );
    if (saved) _load();
  }

  Future<void> _edit() async {
    final api = context.read<ApiClient>();
    final s = _supplier!;
    final fields = {
      for (final (key, label) in [('name', tr('Name')), ('phone', tr('Phone')), ('email', tr('Email')), ('address', tr('Address')), ('terms', tr('Payment terms')), ('leadDays', tr('Days to deliver')), ('termDays', tr('Days to pay (optional)')), ('note', tr('Note'))])
        key: (label, TextEditingController(text: s[key]?.toString())),
    };
    final saved = await showFormSheet(
      context,
      (_) => FormSheet(
        title: tr('Supplier details'),
        onSave: () => api.patch('/suppliers/${widget.id}', body: {
          for (final e in fields.entries)
            if (e.key == 'leadDays' || e.key == 'termDays') e.key: int.tryParse(e.value.$2.text.trim()) else if (e.key != 'email' || e.value.$2.text.trim().isNotEmpty) e.key: e.value.$2.text.trim(),
        }),
        children: [
          for (final e in fields.entries)
            TextFormField(
              controller: e.value.$2,
              keyboardType: e.key == 'leadDays' || e.key == 'termDays' ? TextInputType.number : null,
              decoration: InputDecoration(labelText: e.value.$1),
              validator: e.key == 'name' ? (v) => (v ?? '').trim().isEmpty ? tr('Required') : null : null,
            ),
        ],
      ),
    );
    if (saved) _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = _supplier;
    if (s == null) {
      return Scaffold(appBar: AppBar(), body: _error != null ? ErrorState(message: _error!, onRetry: _load) : const LoadingState());
    }
    final balance = toNum(s['balance']);
    final details = [s['phone'], s['email'], s['address'], s['terms'], s['leadDays'] == null ? null : tr('{0} days to deliver', [s['leadDays']]), s['note']].where((v) => v != null && '$v'.isNotEmpty).join(' · ');

    return Scaffold(
      appBar: AppBar(title: Text(s['name']), actions: [IconButton(tooltip: tr('Edit details'), icon: const Icon(LucideIcons.pencil, size: 20), onPressed: _edit)]),
      body: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(balance < 0 ? tr('Supplier owes you') : tr('You owe'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            Text(balance.abs().toStringAsFixed(2), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, fontFeatures: tabularFigures)),
            if (toNum(s['overdue'] ?? 0) > 0) Text(tr('{0} is overdue', [toNum(s['overdue']).toStringAsFixed(2)]), style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
            if (balance > 0 && s['dueDate'] != null) Text(tr('Oldest unpaid invoice due {0}', [shortDate(DateTime.parse(s['dueDate']))]), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            if (s['termDays'] != null) Text(tr('{0} days to pay', [s['termDays']]), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            if (details.isNotEmpty) Text(details, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            const SizedBox(height: AppSpace.md),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: _sendBack, child: Text(tr('Return goods')))),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: ElevatedButton(onPressed: _pay, child: Text(tr('Pay')))),
            ]),
          ]),
        ),
        if ((s['openInvoices'] as List?)?.isNotEmpty ?? false) ...[
          const SizedBox(height: AppSpace.xl),
          Text(tr('Unpaid invoices'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: AppSpace.sm),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final o in s['openInvoices'] as List)
                ListTile(
                  title: Text('${o['label']}'.isEmpty ? tr('Invoice') : '${o['label']}'),
                  subtitle: Text(DateTime.parse(o['due']).isBefore(DateTime.now()) ? tr('Was due {0}', [shortDate(DateTime.parse(o['due']))]) : tr('Due {0}', [shortDate(DateTime.parse(o['due']))]), style: TextStyle(color: DateTime.parse(o['due']).isBefore(DateTime.now()) ? AppColors.danger : AppColors.muted)),
                  trailing: Text(toNum(o['open']).toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
                ),
            ]),
          ),
        ],
        const SizedBox(height: AppSpace.xl),
        Text(tr('History'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpace.sm),
        if ((s['statement'] as List).isEmpty)
          Text(tr('Nothing recorded yet'), style: const TextStyle(color: AppColors.muted))
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final e in s['statement'] as List)
                ListTile(
                  title: Text('${tr(_entryLabels[e['type']] ?? '${e['type']}')}${'${e['detail']}'.isEmpty ? '' : ' · ${e['detail']}'}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(tr('{0} · balance {1}', [shortDate(DateTime.parse(e['date'])), toNum(e['balance']).toStringAsFixed(2)])),
                  trailing: Text('${toNum(e['change']) > 0 ? '+' : ''}${toNum(e['change']).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
                ),
            ]),
          ),
      ]),
    );
  }
}
