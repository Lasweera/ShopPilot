import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models/business.dart';
import '../../core/models/numbers.dart';
import '../../core/models/tax.dart';
import '../../core/theme/app_theme.dart';
import '../business/business_provider.dart';
import '../pos/pos_provider.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import '../../core/i18n.dart';

Map<double, String> get _roundingSteps => {0.0: tr('None'), 0.05: '0.05', 0.5: '0.50', 1.0: '1', 5.0: '5'};

/// Currency, tax, rounding and invoice numbering.
Future<void> showMoneySettings(BuildContext context, Business business) async {
  final currency = TextEditingController(text: business.currencySymbol);
  final taxName = TextEditingController(text: business.taxName);
  final taxRate = TextEditingController(text: fmtQty(business.taxRate));
  final prefix = TextEditingController(text: business.invoicePrefix);
  final digits = TextEditingController(text: '${business.invoiceDigits}');
  final next = TextEditingController(text: '${business.nextInvoiceNumber}');
  var inclusive = business.taxInclusive;
  var rounding = business.cashRounding;
  final provider = context.read<BusinessProvider>();
  final pos = context.read<PosProvider>();

  await showFormSheet(
    context,
    (_) => StatefulBuilder(
      builder: (sheetContext, setState) => FormSheet(
        title: tr('Currency and tax'),
        onSave: () async {
          await provider.update(money: {
            'currencySymbol': currency.text.trim(),
            'taxName': taxName.text.trim(),
            'taxRate': double.parse(taxRate.text),
            'taxInclusive': inclusive,
            'cashRounding': rounding,
            'invoicePrefix': prefix.text.trim(),
            'invoiceDigits': int.parse(digits.text.trim()),
            'nextInvoiceNumber': int.parse(next.text.trim()),
          });
          pos.pricing = Pricing.of(provider.business);
        },
        children: [
          TextFormField(controller: currency, maxLength: 6, decoration: InputDecoration(labelText: tr('Currency symbol'), hintText: tr('Rs'), counterText: '')),
          TextFormField(controller: taxName, maxLength: 20, decoration: InputDecoration(labelText: tr('Tax name'), counterText: ''), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
          TextFormField(
            controller: taxRate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Tax rate %'), helperText: tr('0 means no tax. A product can have its own rate.')),
            validator: (v) {
              final n = double.tryParse(v ?? '');
              return n == null || n < 0 || n > 100 ? tr('0 to 100') : null;
            },
          ),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Shelf prices already include tax')), value: inclusive, onChanged: (v) => setState(() => inclusive = v)),
          Text(tr('Round bill totals to'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          FilterChips<double>(options: _roundingSteps, selected: rounding, onSelected: (v) => setState(() => rounding = v)),
          TextFormField(controller: prefix, maxLength: 10, decoration: InputDecoration(labelText: tr('Invoice number prefix'), hintText: 'INV-', counterText: ''), onChanged: (_) => setState(() {})),
          TextFormField(
            controller: digits,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('Digits in the number'), helperText: tr('3 to 9, padded with zeros'), counterText: ''),
            onChanged: (_) => setState(() {}),
            validator: (v) {
              final n = int.tryParse((v ?? '').trim());
              return n == null || n < 3 || n > 9 ? tr('3 to 9') : null;
            },
          ),
          TextFormField(
            controller: next,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('Next receipt number'), helperText: tr('It can only go up, so no number is used twice')),
            onChanged: (_) => setState(() {}),
            validator: (v) {
              final n = int.tryParse((v ?? '').trim());
              return n == null || n < business.nextInvoiceNumber ? tr('Not lower than {0}', [business.nextInvoiceNumber]) : null;
            },
          ),
          Builder(builder: (_) {
            final d = (int.tryParse(digits.text.trim()) ?? 6).clamp(3, 9), n = int.tryParse(next.text.trim()) ?? 1;
            return Text(tr('The next receipt will read {0}', ['${prefix.text.trim()}${'$n'.padLeft(d, '0')}']), style: const TextStyle(color: AppColors.muted, fontSize: 13));
          }),
        ],
      ),
    ),
  );
}
