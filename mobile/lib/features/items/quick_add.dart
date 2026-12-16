import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';
import '../pos/pos_provider.dart';
import 'product_form.dart';

/// Simple mode's way to add a product: a name, a price and an optional
/// barcode. Everything else takes its usual default and can be filled in later.
Future<void> showQuickAdd(BuildContext context) async {
  final name = TextEditingController(), price = TextEditingController(), barcode = TextEditingController();
  final key = GlobalKey<FormState>();
  var saving = false;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (dialog) => StatefulBuilder(builder: (dialog, setState) {
      Future<void> save() async {
        if (!key.currentState!.validate()) return;
        setState(() {
          saving = true;
          error = null;
        });
        try {
          final code = barcode.text.trim();
          await context.read<PosProvider>().createItem(name: name.text.trim(), basePrice: double.parse(price.text.trim()), barcode: code.isEmpty ? null : code);
          if (dialog.mounted) Navigator.of(dialog).pop();
        } catch (e) {
          setState(() {
            saving = false;
            error = e is ApiException ? e.message : tr('Could not add the product');
          });
        }
      }

      return AlertDialog(
        title: Text(tr('Quick add')),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(controller: name, autofocus: true, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: tr('Item name')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
              const SizedBox(height: 12),
              TextFormField(
                controller: price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Selling price')),
                validator: (v) => (double.tryParse((v ?? '').trim()) ?? -1) < 0 ? tr('Enter a price') : null,
              ),
              const SizedBox(height: 12),
              TextFormField(controller: barcode, maxLength: 64, decoration: InputDecoration(labelText: tr('Barcode (optional)'), counterText: '')),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Colors.red))),
            ]),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving
                ? null
                : () {
                    Navigator.of(dialog).pop();
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProductForm()));
                  },
            child: Text(tr('More details')),
          ),
          ElevatedButton(onPressed: saving ? null : save, child: Text(saving ? tr('Saving…') : tr('Add'))),
        ],
      );
    }),
  );
  // Not disposed here: the dialog is still animating away and would read them.
}
