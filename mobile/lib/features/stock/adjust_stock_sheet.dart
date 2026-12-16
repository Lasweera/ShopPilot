import '../../core/offline/local_database.dart';
import '../../core/offline/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/inventory_batch.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/search_field.dart';
import '../../core/i18n.dart';

/// Takes damaged, lost or wasted stock off a batch, or corrects its quantity.
/// Returns true when something changed.
Future<bool> showAdjustStockSheet(BuildContext context, InventoryBatch batch) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card))),
    builder: (_) => _AdjustStock(batch: batch),
  );
  return done == true;
}

const _types = {'DAMAGE': 'Damaged', 'LOSS': 'Lost', 'WASTAGE': 'Wasted', 'ADJUSTMENT': 'Correction'};

class _AdjustStock extends StatefulWidget {
  final InventoryBatch batch;
  const _AdjustStock({required this.batch});

  @override
  State<_AdjustStock> createState() => _AdjustStockState();
}

class _AdjustStockState extends State<_AdjustStock> {
  final _formKey = GlobalKey<FormState>();
  final _clientRef = const Uuid().v4();
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  String _type = 'DAMAGE';
  bool _adding = false; // corrections can go either way
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  bool get _removing => _type != 'ADJUSTMENT' || !_adding;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final n = jsonQty(double.parse(_quantity.text));
    try {
      final signed = _type == 'ADJUSTMENT' && !_adding ? -n : n;
      final sent = await context.read<SyncService>().sendOrQueue(tr('Stock change: {0}', [widget.batch.itemName]), '/stock/adjust', {
        'inventoryId': widget.batch.id,
        'type': _type,
        'quantity': signed,
        'reason': _reason.text.trim(),
        'clientRef': _clientRef,
      });
      if (!sent) {
        // Shown at once; the server gets it when there is a connection.
        await LocalDatabase.applyCachedStockChange(widget.batch.id, _type == 'ADJUSTMENT' ? signed.toDouble() : -signed.abs().toDouble());
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Saved on this device. It will be sent when you are online.'))));
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : tr('Could not reach the server. Try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final batch = widget.batch;
    return Padding(
      padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Adjust stock'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            Text(tr('{0} · batch {1} · {2} in stock', [batch.itemName, batch.batchNumber, fmtQty(batch.stock)]), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            const SizedBox(height: AppSpace.lg),
            FilterChips<String>(options: _types, selected: _type, onSelected: (v) => setState(() => _type = v)),
            if (_type == 'ADJUSTMENT') ...[
              const SizedBox(height: AppSpace.md),
              FilterChips<bool>(options: {false: tr('Remove'), true: tr('Add')}, selected: _adding, onSelected: (v) => setState(() => _adding = v)),
            ],
            const SizedBox(height: AppSpace.md),
            TextFormField(
              controller: _quantity,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: _removing ? tr('Quantity to remove') : tr('Quantity to add')),
              validator: (v) {
                final n = double.tryParse(v ?? '');
                if (n == null || n <= 0) return tr('Enter a number above 0');
                if (_removing && n > batch.stock) return tr('Only {0} in stock', [fmtQty(batch.stock)]);
                return null;
              },
            ),
            const SizedBox(height: AppSpace.md),
            TextFormField(
              controller: _reason,
              maxLength: 200,
              decoration: InputDecoration(labelText: tr('Reason'), counterText: ''),
              validator: (v) => (v ?? '').trim().isEmpty ? tr('Say why, so it can be checked later') : null,
            ),
            const SizedBox(height: AppSpace.lg),
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: AppSpace.sm), child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
            ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? tr('Saving…') : tr('Save'))),
          ]),
        ),
      ),
    );
  }
}
