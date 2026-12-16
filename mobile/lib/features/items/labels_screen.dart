import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/barcode.dart';
import '../../core/csv.dart';
import '../../core/models/item.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// Pick products and how many labels of each; saves an A4 sheet to print.
class LabelsScreen extends StatefulWidget {
  final List<Item> items;
  final String currency;
  const LabelsScreen({super.key, required this.items, this.currency = ''});

  @override
  State<LabelsScreen> createState() => _LabelsScreenState();
}

class _LabelsScreenState extends State<LabelsScreen> {
  final _copies = <String, int>{};
  var _price = true;
  var _search = '';
  var _size = LabelSize.a4x24;

  int get _total => _copies.values.fold(0, (a, b) => a + b);

  List<Label> get labels => [
        for (final i in widget.items)
          for (var n = 0; n < (_copies[i.id] ?? 0); n++)
            Label(
              i.name,
              code: (i.barcode?.isNotEmpty ?? false) ? i.barcode : i.sku,
              price: _price ? '${widget.currency} ${i.basePrice.toStringAsFixed(2)}'.trim() : null,
            ),
      ];

  void _set(String id, int n) => setState(() => n <= 0 ? _copies.remove(id) : _copies[id] = n.clamp(1, 500));

  @override
  Widget build(BuildContext context) {
    final shown = [for (final i in widget.items) if (i.name.toLowerCase().contains(_search.toLowerCase())) i];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Print labels'))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: ElevatedButton.icon(
            onPressed: _total == 0 ? null : () => savePdf(context, 'labels', labelsPdf(labels, _size)),
            icon: const Icon(LucideIcons.printer, size: 18),
            label: Text(tr('Save sheet ({0} label{1})', [_total, _total == 1 ? '' : 's'])),
          ),
        ),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, 0),
          child: TextField(decoration: InputDecoration(hintText: tr('Search products'), prefixIcon: const Icon(LucideIcons.search, size: 18)), onChanged: (v) => setState(() => _search = v)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
          child: DropdownButtonFormField<LabelSize>(
            initialValue: _size,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Label size')),
            items: [for (final s in LabelSize.values) DropdownMenuItem(value: s, child: Text(tr(s.title)))],
            onChanged: (v) => setState(() => _size = v!),
          ),
        ),
        SwitchListTile(title: Text(tr('Show the price')), value: _price, onChanged: (v) => setState(() => _price = v)),
        Expanded(
          child: ListView.builder(
            itemCount: shown.length,
            itemBuilder: (_, n) {
              final item = shown[n];
              final copies = _copies[item.id] ?? 0;
              final code = (item.barcode?.isNotEmpty ?? false) ? item.barcode! : item.sku ?? '';
              return ListTile(
                title: Text(item.name),
                subtitle: Text(code.isEmpty ? tr('No barcode or SKU: name only') : code),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(tooltip: tr('Fewer'), icon: const Icon(LucideIcons.minus, size: 18), onPressed: copies == 0 ? null : () => _set(item.id, copies - 1)),
                  SizedBox(width: 28, child: Text('$copies', textAlign: TextAlign.center)),
                  IconButton(tooltip: tr('More'), icon: const Icon(LucideIcons.plus, size: 18), onPressed: () => _set(item.id, copies + 1)),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}
