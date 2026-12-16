import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';
import '../../core/models/accounts.dart';
import '../../core/models/cart.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../approvals/ask_manager.dart';
import '../customers/customer_picker.dart';
import '../pos/checkout_dialog.dart' show moneyMethods;
import '../pos/pos_dialogs.dart';
import '../pos/pos_provider.dart';
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/item_picker.dart';
import '../widgets/search_field.dart';

class _Line {
  final Item? item;
  final String name;
  final double usual;
  final quantity = TextEditingController();
  final price = TextEditingController();
  _Line(this.item, this.name, this.usual, [double count = 1]) {
    quantity.text = fmtQty(count);
    price.text = usual.toStringAsFixed(2);
  }
}

class SpecialOrderForm extends StatefulWidget {
  const SpecialOrderForm({super.key});

  @override
  State<SpecialOrderForm> createState() => _SpecialOrderFormState();
}

class _SpecialOrderFormState extends State<SpecialOrderForm> {
  final _formKey = GlobalKey<FormState>();
  final _clientRef = const Uuid().v4();
  final _note = TextEditingController();
  final _deposit = TextEditingController();
  final List<_Line> _lines = [];
  Customer? _customer;
  DateTime? _expected;
  String _method = 'CASH';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<PosProvider>().loadItems());
  }

  double get _total => _lines.fold(0, (n, l) => n + (double.tryParse(l.quantity.text) ?? 0) * (double.tryParse(l.price.text) ?? 0));

  double _usual(Item item) {
    final group = _customer?.group;
    return SaleCustomer(id: '', name: '', discountPercent: group?['discountPercent'] ?? 0, wholesale: group?['wholesale'] ?? false).priceOf(item);
  }

  Future<void> _addProduct() async {
    final item = await pickItem(context);
    if (item != null && mounted) setState(() => _lines.add(_Line(item, item.name, _usual(item))));
  }

  Future<void> _addOther() async {
    final custom = await showCustomItemDialog(context);
    if (custom != null && mounted) setState(() => _lines.add(_Line(null, custom.name, custom.price, custom.quantity)));
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_customer == null || _lines.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Choose a customer and add what they want'))));
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final api = context.read<ApiClient>();
    final deposit = MoneyField.read(_deposit);
    try {
      final saved = await withApproval(context, (ids) => api.post('/special-orders', body: {
            'clientRef': _clientRef,
            'customerId': _customer!.id,
            'note': _note.text.trim(),
            if (_expected != null) 'expectedAt': _expected!.toIso8601String(),
            if (ids.isNotEmpty) 'approvalIds': ids,
            if (deposit > 0) 'deposit': {'amount': deposit, 'method': _method},
            'lines': [
              for (final l in _lines)
                {
                  if (l.item != null) 'itemId': l.item!.id else 'name': l.name,
                  'quantity': jsonQty(double.parse(l.quantity.text)),
                  // Only a changed price is sent, so the usual one needs no leave.
                  if (l.item == null || double.parse(l.price.text) != l.usual) 'unitPrice': double.parse(l.price.text),
                },
            ],
          }));
      if (!mounted) return;
      if (saved == null) {
        setState(() => _saving = false);
        return;
      }
      messenger.showSnackBar(SnackBar(content: Text(tr('Order saved'))));
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    const decimal = TextInputType.numberWithOptions(decimal: true);
    String? positive(String? v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? tr('Required') : null;

    return Scaffold(
      appBar: AppBar(title: Text(tr('New special order'))),
      bottomNavigationBar: SafeArea(
        child: Padding(padding: const EdgeInsets.all(AppSpace.lg), child: ElevatedButton(onPressed: _saving ? null : _save, child: Text(tr('Save order')))),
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
                OutlinedButton.icon(
                  onPressed: () async {
                    final chosen = await showCustomerPicker(context);
                    if (chosen != null && mounted) setState(() => _customer = chosen);
                  },
                  icon: const Icon(LucideIcons.contact, size: 18),
                  label: Text(_customer?.name ?? tr('Choose customer')),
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
                          Expanded(child: TextFormField(controller: l.price, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Price')), validator: positive, onChanged: (_) => setState(() {}))),
                        ]),
                      ]),
                    ),
                  ),
                Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
                  OutlinedButton.icon(onPressed: _addProduct, icon: const Icon(LucideIcons.plus, size: 18), label: Text(tr('Add product'))),
                  OutlinedButton.icon(onPressed: _addOther, icon: const Icon(LucideIcons.packagePlus, size: 18), label: Text(tr('Something not in the list'))),
                ]),
                const SizedBox(height: AppSpace.md),
                Text(tr('Goods total {0}, before any added tax', [_total.toStringAsFixed(2)]), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: AppSpace.md),
                OutlinedButton.icon(
                  onPressed: () async {
                    final now = DateTime.now();
                    final day = await showDatePicker(context: context, initialDate: _expected ?? now, firstDate: now, lastDate: now.add(const Duration(days: 365)));
                    if (day != null && mounted) setState(() => _expected = day);
                  },
                  icon: const Icon(LucideIcons.calendar, size: 18),
                  label: Text(_expected == null ? tr('Expected date (optional)') : tr('due {0}', [shortDate(_expected!)])),
                ),
                const SizedBox(height: AppSpace.md),
                TextFormField(controller: _note, maxLength: 300, decoration: InputDecoration(labelText: tr('Note (optional)'), counterText: '')),
                TextFormField(
                  controller: _deposit,
                  keyboardType: decimal,
                  decoration: InputDecoration(labelText: tr('Deposit taken now (optional)')),
                  onChanged: (_) => setState(() {}),
                  validator: (v) => (v ?? '').trim().isEmpty || (double.tryParse(v!.trim()) ?? -1) >= 0 ? null : tr('Enter a number'),
                ),
                if (MoneyField.read(_deposit) > 0) ...[
                  const SizedBox(height: AppSpace.sm),
                  FilterChips<String>(options: moneyMethods, selected: _method, onSelected: (v) => setState(() => _method = v)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
