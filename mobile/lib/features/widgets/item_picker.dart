import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models/item.dart';
import '../../core/theme/app_theme.dart';
import '../pos/pos_provider.dart';
import 'search_field.dart';
import '../../core/i18n.dart';

/// Searches the catalogue and returns the chosen product.
Future<Item?> pickItem(BuildContext context) => showDialog<Item>(context: context, builder: (_) => const _ItemPicker());

class _ItemPicker extends StatefulWidget {
  const _ItemPicker();

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final items = context.watch<PosProvider>().search(_query);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 520),
        child: Column(children: [
          Padding(padding: const EdgeInsets.all(AppSpace.md), child: SearchField(hint: tr('Search products'), onChanged: (v) => setState(() => _query = v))),
          Expanded(
            child: items.isEmpty
                ? Center(child: Text(tr('No products match'), style: const TextStyle(color: AppColors.muted)))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(items[i].name),
                      subtitle: items[i].sku == null ? null : Text(items[i].sku!),
                      onTap: () => Navigator.of(context).pop(items[i]),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}
