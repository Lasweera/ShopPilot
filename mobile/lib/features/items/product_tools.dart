import '../widgets/template_buttons.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/csv.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

const _columns = ['name', 'category', 'brand', 'unit', 'sku', 'barcode', 'basePrice', 'costPrice', 'minStock', 'stock'];
const _headings = ['Name', 'Category', 'Brand', 'Unit', 'SKU', 'Barcode', 'Price', 'Cost', 'Min stock', 'Stock'];

Future<void> exportProducts(BuildContext context, List<Item> items, Map<String, double> stock) => exportCsv(context, 'products', [
      _headings,
      for (final i in items) [i.name, i.category, i.brand, i.unit, i.sku, i.barcode, i.basePrice, i.costPrice, i.minStock, stock[i.id] ?? 0],
    ]);

/// Turns pasted rows into what the server imports. Throws [FormatException] with what to fix.
List<Map<String, dynamic>> readImport(String text) {
  final table = parseTable(text);
  if (table.length < 2) throw FormatException(tr('Paste a heading row and at least one product.'));
  String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  final keys = [for (final h in table.first) _columns.where((c) => norm(c) == norm(h) || norm(_headings[_columns.indexOf(c)]) == norm(h)).firstOrNull];
  if (!keys.contains('name') || !keys.contains('basePrice')) throw FormatException(tr('The heading row needs Name and Price.'));
  return [
    for (final (n, row) in table.skip(1).indexed)
      () {
        final out = <String, dynamic>{};
        for (var i = 0; i < row.length && i < keys.length; i++) {
          final key = keys[i];
          if (key == null || row[i].isEmpty) continue;
          if (const ['basePrice', 'costPrice', 'minStock', 'stock'].contains(key)) {
            final value = double.tryParse(row[i].replaceAll(',', ''));
            if (value == null) throw FormatException(tr('Row {0}: "{1}" is not a number.', [n + 2, row[i]]));
            out[key] = value;
          } else {
            out[key] = key == 'unit' ? row[i].toLowerCase() : row[i];
          }
        }
        if (out['name'] == null || out['basePrice'] == null) throw FormatException(tr('Row {0} needs a name and a price.', [n + 2]));
        return out;
      }(),
  ];
}

class ImportProductsScreen extends StatefulWidget {
  const ImportProductsScreen({super.key});

  @override
  State<ImportProductsScreen> createState() => _ImportProductsScreenState();
}

class _ImportProductsScreenState extends State<ImportProductsScreen> {
  final _text = TextEditingController();
  String? _message;
  bool _saving = false;

  Future<void> _import() async {
    final List<Map<String, dynamic>> rows;
    try {
      rows = readImport(_text.text);
    } on FormatException catch (e) {
      setState(() => _message = e.message);
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final api = context.read<ApiClient>();
      final result = rows.length > 200 ? await api.inBackground('/items/import', body: {'rows': rows}) : await api.post('/items/import', body: {'rows': rows});
      final errors = result['errors'] as List;
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = '${result['created']} added, ${result['updated']} updated.'
            '${errors.map((e) => '\nRow ${(e['row'] as int) + 1}: ${e['message']}').join()}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = e is ApiException ? e.message : tr('Importing needs a connection.');
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Import products'))),
        body: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
          Text(tr('Copy the cells from your spreadsheet, including the heading row, and paste them here.')),
          const SizedBox(height: AppSpace.sm),
          Text(tr('Columns: {0}. Name and Price are required. A product with the same SKU or barcode is updated.', [_headings.join(', ')]), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          TemplateButtons(label: tr('Products template'), file: 'products-template', rows: const [_headings, ['Ceylon tea 100g', 'Grocery', 'Dilmah', 'pc', 'TEA-100', '4791234567890', 450, 360, 10, 0]]),
          TemplateButtons(label: tr('Opening stock template'), file: 'opening-stock-template', rows: const [['Name', 'Price', 'Cost', 'SKU', 'Stock'], ['Ceylon tea 100g', 450, 360, 'TEA-100', 24]]),
          const SizedBox(height: AppSpace.md),
          TextField(controller: _text, minLines: 8, maxLines: 16, keyboardType: TextInputType.multiline, decoration: const InputDecoration(hintText: 'Name,Price,Barcode,Stock\nCeylon tea,450,479000,12')),
          const SizedBox(height: AppSpace.md),
          if (_message != null) Padding(padding: const EdgeInsets.only(bottom: AppSpace.md), child: Text(_message!)),
          ElevatedButton.icon(onPressed: _saving ? null : _import, icon: const Icon(LucideIcons.upload, size: 18), label: Text(_saving ? tr('Importing…') : tr('Import'))),
        ]),
      );
}

/// Changes the price of every chosen product at once. True when saved.
Future<bool> showBulkPrice(BuildContext context, List<Item> items) {
  final value = TextEditingController();
  var mode = 'PERCENT';
  return showFormSheet(
    context,
    (sheetContext) => StatefulBuilder(builder: (sheetContext, setState) {
      double next(double old) {
        final v = double.tryParse(value.text) ?? 0;
        return mode == 'PERCENT' ? old * (1 + v / 100) : mode == 'AMOUNT' ? old + v : v;
      }

      return FormSheet(
        title: tr('Change {0} price{1}', [items.length, items.length == 1 ? '' : 's']),
        action: tr('Change prices'),
        onSave: () async {
          await context.read<ApiClient>().post('/items/bulk-price', body: {'ids': [for (final i in items) i.id], 'mode': mode, 'value': double.parse(value.text)});
        },
        children: [
          FilterChips<String>(options: {'PERCENT': tr('By %'), 'AMOUNT': tr('By amount'), 'SET': tr('Set to')}, selected: mode, onSelected: (v) => setState(() => mode = v)),
          TextFormField(
            controller: value,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: InputDecoration(labelText: mode == 'SET' ? tr('New price') : tr('Change (use - to lower)')),
            onChanged: (_) => setState(() {}),
            validator: (v) => double.tryParse(v ?? '') == null
                ? tr('Enter a number')
                : items.any((i) => next(i.basePrice) <= 0)
                    ? tr('A price would drop to nothing')
                    : null,
          ),
          if (double.tryParse(value.text) != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView(shrinkWrap: true, children: [
                for (final i in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(i.name, style: const TextStyle(fontSize: 13)),
                          if (i.costPrice != null && next(i.basePrice) < i.costPrice!) Text(tr('Below cost'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.warning)),
                        ]),
                      ),
                      Text('${i.basePrice.toStringAsFixed(2)} → ${next(i.basePrice).toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, color: AppColors.muted, fontFeatures: tabularFigures)),
                    ]),
                  ),
              ]),
            ),
        ],
      );
    }),
  );
}

/// Archived products, with a way back.
class ArchivedProductsScreen extends StatefulWidget {
  const ArchivedProductsScreen({super.key});

  @override
  State<ArchivedProductsScreen> createState() => _ArchivedProductsScreenState();
}

class _ArchivedProductsScreenState extends State<ArchivedProductsScreen> {
  List<Item>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await context.read<ApiClient>().get('/items', query: {'archived': '1'}) as List;
      if (mounted) setState(() => _items = [for (final r in rows) Item.fromJson(Map<String, dynamic>.from(r))]);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Connect to the internet and try again.'));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Archived products'))),
        body: _error != null
            ? ErrorState(message: _error!, onRetry: _load)
            : _items == null
                ? const LoadingState()
                : _items!.isEmpty
                    ? Center(child: Text(tr('Nothing is archived'), style: const TextStyle(color: AppColors.muted)))
                    : ListView(children: [
                        for (final i in _items!)
                          ListTile(
                            title: Text(i.name),
                            subtitle: Text('${i.basePrice.toStringAsFixed(2)} · ${i.unit}${i.minStock == 0 ? '' : ' · min ${fmtQty(i.minStock)}'}'),
                            trailing: TextButton(
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                try {
                                  await context.read<ApiClient>().post('/items/${i.id}/restore');
                                  await _load();
                                } catch (e) {
                                  messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not restore'))));
                                }
                              },
                              child: Text(tr('Restore')),
                            ),
                          ),
                      ]),
      );
}
