import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../pos/pos_provider.dart';
import 'inventory_provider.dart';
import '../items/items_screen.dart';
import '../../core/models/item.dart';
import '../../core/api/api_exception.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

class AddStockSheet extends StatefulWidget {
  const AddStockSheet({super.key});

  @override
  State<AddStockSheet> createState() => _AddStockSheetState();
}

class _AddStockSheetState extends State<AddStockSheet> {
  Item? _selectedItem;
  final _batchController = TextEditingController();
  final _purchasePriceController = TextEditingController();
  final _salesPriceController = TextEditingController();
  final _stockController = TextEditingController();
  final _serialController = TextEditingController();
  DateTime? _expireDate;
  final _formKey = GlobalKey<FormState>();
  bool _submitting = false;

  Future<void> _pickExpireDate() async {
    final picked = await showDatePicker(context: context, initialDate: DateTime.now().add(const Duration(days: 30)), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 3650)));
    if (picked != null) setState(() => _expireDate = picked);
  }

  List<String> get _serials => _selectedItem?.trackSerial ?? false
      ? _serialController.text.split(RegExp(r'[,\n]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
      : const [];

  Future<void> _submit() async {
    if (_selectedItem == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Select an item'))));
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    try {
      await context.read<InventoryProvider>().addStock(
            itemId: _selectedItem!.id,
            batchNumber: _batchController.text.trim(),
            purchasePrice: double.parse(_purchasePriceController.text),
            salesPrice: double.parse(_salesPriceController.text),
            stock: double.parse(_stockController.text),
            serials: _serials,
            expireDate: _expireDate,
          );
      if (mounted) await context.read<SyncService>().refreshCounts();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      final message = e is ApiException ? e.message : tr('Could not add stock');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = context.watch<PosProvider>().items;

    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.package, size: 40, color: AppColors.muted),
            const SizedBox(height: 12),
            Text(tr('No items yet'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(tr('Add at least one item before stocking inventory for it.'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ItemsScreen()));
              },
              child: Text(tr('Add an item')),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Add Stock'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            DropdownButtonFormField<Item>(
              initialValue: _selectedItem,
              decoration: InputDecoration(labelText: tr('Item')),
              items: items.map((i) => DropdownMenuItem(value: i, child: Text(i.name))).toList(),
              onChanged: (v) => setState(() => _selectedItem = v),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _batchController, decoration: InputDecoration(labelText: tr('Batch number')), validator: (v) => (v == null || v.isEmpty) ? tr('Required') : null),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(controller: _purchasePriceController, decoration: InputDecoration(labelText: tr('Purchase price')), keyboardType: const TextInputType.numberWithOptions(decimal: true), validator: (v) => (v == null || double.tryParse(v) == null) ? tr('Required') : null)),
              const SizedBox(width: 10),
              Expanded(child: TextFormField(controller: _salesPriceController, decoration: InputDecoration(labelText: tr('Sales price')), keyboardType: const TextInputType.numberWithOptions(decimal: true), validator: (v) => (v == null || double.tryParse(v) == null) ? tr('Required') : null)),
            ]),
            const SizedBox(height: 12),
            TextFormField(controller: _stockController, decoration: InputDecoration(labelText: tr('Stock quantity')), keyboardType: const TextInputType.numberWithOptions(decimal: true), validator: (v) {
              final n = double.tryParse(v ?? '');
              if (n == null || n < 0) return tr('Required');
              if (!(_selectedItem?.isFractional ?? false) && n != n.roundToDouble()) return tr('Whole numbers only');
              return null;
            }),
            if (_selectedItem?.trackSerial ?? false) ...[
              const SizedBox(height: 12),
              TextFormField(controller: _serialController, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: tr('Serial numbers'), helperText: tr('One per line')), validator: (_) => _serials.toSet().length == (double.tryParse(_stockController.text) ?? 0) ? null : tr('Enter one different serial per unit')),
            ],
            const SizedBox(height: 12),
            InkWell(
              onTap: _pickExpireDate,
              child: InputDecorator(
                decoration: InputDecoration(labelText: tr('Expire date (optional)')),
                child: Text(_expireDate != null ? '${_expireDate!.year}-${_expireDate!.month.toString().padLeft(2, '0')}-${_expireDate!.day.toString().padLeft(2, '0')}' : tr('Select date')),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(tr('Add Inventory')),
            ),
          ],
        ),
      )),
    );
  }
}
