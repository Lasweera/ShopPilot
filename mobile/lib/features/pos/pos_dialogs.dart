import 'package:flutter/material.dart';
import '../../core/models/cart.dart';
import '../../core/theme/app_theme.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import 'package:provider/provider.dart';
import 'pos_provider.dart';
import '../../core/i18n.dart';

class DiscountChoice {
  final Discount? discount; // null removes the discount
  DiscountChoice(this.discount);
}

/// Asks for a percentage or fixed discount on [base]. [maxAmount] is the most
/// this user may take off; null means no limit.
Future<DiscountChoice?> showDiscountDialog(
  BuildContext context, {
  required String title,
  required double base,
  Discount? current,
  double? maxAmount,
}) {
  var isPercent = current?.isPercent ?? true;
  final controller = TextEditingController(text: current == null ? '' : current.value.toString());

  return showDialog<DiscountChoice>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        final value = double.tryParse(controller.text) ?? 0;
        final discount = Discount(isPercent: isPercent, value: value);
        final amount = discount.amountOn(base);
        String? error;
        if (value < 0 || (isPercent && value > 100) || (!isPercent && value > base)) {
          error = tr('Enter a value from 0 to {0}', [isPercent ? '100' : base.toStringAsFixed(2)]);
        } else if (maxAmount != null && amount > maxAmount + 0.001) {
          error = tr('You can take off at most {0}', [maxAmount.toStringAsFixed(2)]);
        }

        return AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<bool>(
                  segments: [ButtonSegment(value: true, label: Text(tr('Percent'))), ButtonSegment(value: false, label: Text(tr('Amount')))],
                  selected: {isPercent},
                  onSelectionChanged: (s) => setState(() => isPercent = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: isPercent ? tr('Percent off') : tr('Amount off'), errorText: error, errorMaxLines: 2),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                Text(tr('Takes off {0} of {1}', [amount.toStringAsFixed(2), base.toStringAsFixed(2)]), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              ],
            ),
          ),
          actions: [
            if (current != null) TextButton(onPressed: () => Navigator.of(dialogContext).pop(DiscountChoice(null)), child: Text(tr('Remove'))),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(tr('Cancel'))),
            TextButton(
              onPressed: error != null || value <= 0 ? null : () => Navigator.of(dialogContext).pop(DiscountChoice(discount)),
              child: Text(tr('Apply')),
            ),
          ],
        );
      },
    ),
  );
}

class CustomItemInput {
  final String name;
  final double price;
  final double quantity;
  CustomItemInput(this.name, this.price, this.quantity);
}

Future<CustomItemInput?> showCustomItemDialog(BuildContext context) {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final price = TextEditingController();
  final quantity = TextEditingController(text: '1');

  return showDialog<CustomItemInput>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('Custom item')),
      content: Form(
        key: formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(controller: name, autofocus: true, maxLength: 100, decoration: InputDecoration(labelText: tr('Description')), validator: (v) => (v == null || v.trim().isEmpty) ? tr('Required') : null),
              TextFormField(controller: price, decoration: InputDecoration(labelText: tr('Price')), keyboardType: const TextInputType.numberWithOptions(decimal: true), validator: (v) => (double.tryParse(v ?? '') ?? 0) < 0.01 ? tr('Enter a price') : null),
              const SizedBox(height: 12),
              TextFormField(controller: quantity, decoration: InputDecoration(labelText: tr('Quantity')), keyboardType: const TextInputType.numberWithOptions(decimal: true), validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? tr('Above 0') : null),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(tr('Cancel'))),
        TextButton(
          onPressed: () {
            if (!formKey.currentState!.validate()) return;
            Navigator.of(dialogContext).pop(CustomItemInput(name.text.trim(), double.parse(price.text), double.parse(quantity.text)));
          },
          child: Text(tr('Add')),
        ),
      ],
    ),
  );
}

/// One line of text; null when cancelled.
Future<String?> askText(BuildContext context, {required String title, required String label, String initial = '', TextInputType? keyboard, String? Function(String)? check}) {
  final controller = TextEditingController(text: initial);
  final formKey = GlobalKey<FormState>();
  void done(BuildContext dialogContext) {
    if (formKey.currentState!.validate()) Navigator.of(dialogContext).pop(controller.text.trim());
  }

  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Form(
        key: formKey,
        child: TextFormField(
          controller: controller,
          autofocus: true,
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: label),
          validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : check?.call(v!.trim()),
          onFieldSubmitted: (_) => done(dialogContext),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(tr('Cancel'))),
        TextButton(onPressed: () => done(dialogContext), child: const Text('OK')),
      ],
    ),
  );
}

/// Adds one more of [item], first asking for the weight or serial number it needs.
Future<void> addItemToCart(BuildContext context, Item item) async {
  final pos = context.read<PosProvider>();
  if (item.trackSerial) {
    final serial = await askText(context,
        title: item.name,
        label: tr('Serial number'),
        check: (v) => pos.lineFor(item)?.serials.contains(v) ?? false ? tr('Already in the cart') : null);
    if (serial != null) pos.addToCart(item, serial: serial);
  } else if (item.isFractional) {
    await askQuantity(context, item);
  } else if (item.units.isNotEmpty) {
    await addWithUnit(context, item);
  } else {
    pos.addToCart(item);
  }
}

/// A product sold in more than one unit: asks which, then adds one of it.
Future<void> addWithUnit(BuildContext context, Item item, {ItemUnit? preselect}) async {
  final pos = context.read<PosProvider>();
  if (preselect != null) return pos.addToCart(item, unit: preselect);
  final picked = await showModalBottomSheet<Object>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.all(16), child: Text(item.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
        ListTile(title: Text(item.unit == 'pc' ? tr('Each') : item.unit), trailing: Text(item.basePrice.toStringAsFixed(2)), onTap: () => Navigator.pop(c, 'base')),
        for (final u in item.units)
          ListTile(
            title: Text('${u.name} (${fmtQty(u.factor)})'),
            trailing: Text((u.price ?? item.basePrice * u.factor).toStringAsFixed(2)),
            onTap: () => Navigator.pop(c, u),
          ),
      ]),
    ),
  );
  if (picked == null) return;
  pos.addToCart(item, unit: picked is ItemUnit ? picked : null);
}

/// Asks how much of a weighed or measured item, replacing what is in the cart.
Future<void> askQuantity(BuildContext context, Item item) async {
  final pos = context.read<PosProvider>();
  final line = pos.lineFor(item);
  final text = await askText(context,
      title: item.name,
      label: tr('Quantity ({0})', [item.unit]),
      initial: line == null ? '' : fmtQty(line.quantity),
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      check: (v) => (double.tryParse(v) ?? 0) <= 0 ? tr('Enter an amount above 0') : null);
  if (text == null) return;
  final quantity = double.parse(text);
  final current = pos.lineFor(item);
  if (current == null) {
    pos.addToCart(item, quantity: quantity);
  } else {
    pos.setQuantity(current, quantity);
  }
}
