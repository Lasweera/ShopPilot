import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../business/business_provider.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/business.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// Owner and admin settings: what receipts show, and what cashiers may do.
void showReceiptSettingsSheet(BuildContext context, Business business) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _ReceiptSettings(business: business),
  );
}

class _ReceiptSettings extends StatefulWidget {
  final Business business;
  const _ReceiptSettings({required this.business});

  @override
  State<_ReceiptSettings> createState() => _ReceiptSettingsState();
}

class _ReceiptSettingsState extends State<_ReceiptSettings> {
  final _formKey = GlobalKey<FormState>();
  late final _address = TextEditingController(text: widget.business.address);
  late final _phone = TextEditingController(text: widget.business.phone);
  late final _footer = TextEditingController(text: widget.business.receiptFooter);
  late final _percent = TextEditingController(text: '${widget.business.cashierMaxDiscountPercent}');
  late bool _customItems = widget.business.cashierCanAddCustomItem;
  late bool _refunds = widget.business.cashierCanRefund;
  late bool _credit = widget.business.cashierCanSellOnCredit;
  late bool _prices = widget.business.cashierCanOverridePrice;
  late bool _loyalty = widget.business.loyaltyEnabled;
  late final _per = TextEditingController(text: widget.business.pointsPerAmount.toStringAsFixed(2));
  late final _value = TextEditingController(text: widget.business.pointValue.toStringAsFixed(2));
  late bool _links = widget.business.publicReceipts;
  late final _header = TextEditingController(text: widget.business.receiptHeader);
  late bool _showLogo = widget.business.receiptShowLogo;
  late bool _showCashier = widget.business.receiptShowCashier;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_address, _phone, _footer, _percent, _per, _value, _header]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<BusinessProvider>().update(
            address: _address.text.trim(),
            phone: _phone.text.trim(),
            receiptFooter: _footer.text.trim(),
            cashierMaxDiscountPercent: int.parse(_percent.text),
            cashierCanAddCustomItem: _customItems,
            cashierCanRefund: _refunds,
            cashierCanSellOnCredit: _credit,
            money: {
              'cashierCanOverridePrice': _prices,
              'publicReceipts': _links,
              'receiptHeader': _header.text.trim(),
              'receiptShowLogo': _showLogo,
              'receiptShowCashier': _showCashier,
              'loyaltyEnabled': _loyalty,
              if (_loyalty) ...{'pointsPerAmount': double.parse(_per.text), 'pointValue': double.parse(_value.text)},
            },
          );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : tr('Could not save. Check your connection.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Receipt and checkout'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              TextFormField(controller: _address, maxLength: 200, decoration: InputDecoration(labelText: tr('Address'), counterText: '')),
              const SizedBox(height: 12),
              TextFormField(controller: _phone, maxLength: 40, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('Phone'), counterText: '')),
              const SizedBox(height: 12),
              TextFormField(controller: _header, maxLength: 100, decoration: InputDecoration(labelText: tr('Line above the items (optional)'), counterText: '')),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Show the logo')), value: _showLogo, onChanged: (v) => setState(() => _showLogo = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Show who served')), value: _showCashier, onChanged: (v) => setState(() => _showCashier = v)),
              const SizedBox(height: 12),
              TextFormField(controller: _footer, maxLength: 200, maxLines: 2, decoration: InputDecoration(labelText: tr('Receipt footer'), hintText: tr('Thank you for your visit'))),
              const SizedBox(height: 12),
              TextFormField(
                controller: _percent,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('Most a cashier may discount (%)')),
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  return n == null || n < 0 || n > 100 ? tr('Enter a whole number from 0 to 100') : null;
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Cashiers may add custom items')),
                value: _customItems,
                onChanged: (v) => setState(() => _customItems = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Cashiers may give refunds')),
                value: _refunds,
                onChanged: (v) => setState(() => _refunds = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Cashiers may sell on account')),
                value: _credit,
                onChanged: (v) => setState(() => _credit = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Cashiers may change prices')),
                value: _prices,
                onChanged: (v) => setState(() => _prices = v),
              ),
              Text(tr('A cashier who is not allowed can still ask a manager.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Loyalty points')),
                value: _loyalty,
                onChanged: (v) => setState(() => _loyalty = v),
              ),
              if (_loyalty) ...[
                TextFormField(controller: _per, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Spend this much to earn 1 point')), validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? tr('More than zero') : null),
                const SizedBox(height: 12),
                TextFormField(controller: _value, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Each point is worth')), validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? tr('More than zero') : null),
                const SizedBox(height: 12),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Receipt links for customers')),
                subtitle: Text(tr('Anyone with a link can see that receipt and its warranty')),
                value: _links,
                onChanged: (v) => setState(() => _links = v),
              ),
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                child: _saving ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(tr('Save')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
