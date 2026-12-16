import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/i18n.dart';
import '../widgets/form_sheet.dart' show shortDate;
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../pos/barcode_scan_screen.dart';
import '../pos/pos_provider.dart';
import '../widgets/search_field.dart';

/// Everything about one product, at a glance. Cost and suppliers show only to those allowed.
Future<void> showProductCard(BuildContext context, Item item) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card))),
      builder: (_) => _CardSheet(item: item),
    );

class _CardSheet extends StatefulWidget {
  final Item item;
  const _CardSheet({required this.item});

  @override
  State<_CardSheet> createState() => _CardSheetState();
}

class _CardSheetState extends State<_CardSheet> {
  Map<String, dynamic>? _card;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final json = await context.read<ApiClient>().get('/items/${widget.item.id}/card');
      if (mounted) setState(() => _card = Map<String, dynamic>.from(json));
    } catch (e) {
      // With no connection the saved copy still gives the price and what is on the shelf.
      if (mounted) setState(() => _offline = true);
    }
  }

  Widget _row(String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(color: AppColors.muted))),
          Text(value, style: TextStyle(fontWeight: FontWeight.w600, color: color, fontFeatures: tabularFigures)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final c = _card;
    final pos = context.read<PosProvider>();
    final stock = c == null ? (pos.stock[item.id] ?? 0) : toNum(c['stock']);
    final reserved = c == null ? 0.0 : toNum(c['reserved']);
    final onOrder = c == null ? 0.0 : toNum(c['onOrder']);
    final unit = item.unit == 'pc' ? '' : ' ${item.unit}';
    String qty(Object? v) => '${fmtQty(toNum(v))}$unit';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (_, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(AppSpace.lg), children: [
        Text(item.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        Text([if (item.sku != null) item.sku!, if (item.barcode != null) item.barcode!, if (item.category != null) item.category!].join(' · '), style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: AppSpace.md),
        _row(tr('Price'), item.basePrice.toStringAsFixed(2)),
        if (item.wholesalePrice != null && item.wholesalePrice! > 0) _row(tr('Wholesale price'), item.wholesalePrice!.toStringAsFixed(2)),
        _row(tr('In stock'), qty(stock), color: stock <= 0 ? AppColors.danger : null),
        if (c != null) ...[
          if (reserved > 0) _row(tr('Promised to special orders'), qty(reserved)),
          _row(tr('Available to sell'), qty(stock - reserved)),
          if (onOrder > 0) _row(tr('On order from suppliers'), qty(onOrder)),
          const Divider(),
          _row(tr('Sold in 7 days'), qty(c['sold7'])),
          _row(tr('Sold in 30 days'), qty(c['sold30'])),
          _row(tr('Last sold'), c['lastSoldAt'] == null ? tr('Never') : shortDate(DateTime.parse(c['lastSoldAt']))),
          if (c['cost'] != null) ...[
            const Divider(),
            _row(tr('Cost'), toNum(c['cost']).toStringAsFixed(2)),
            if (c['margin'] != null) _row(tr('Margin'), '${c['margin']}%', color: (c['margin'] as num) < 0 ? AppColors.danger : null),
          ],
          if (c['lastPurchase'] != null) ...[
            _row(tr('Last bought'), '${shortDate(DateTime.parse(c['lastPurchase']['date']))} · ${toNum(c['lastPurchase']['unitCost']).toStringAsFixed(2)} each'),
            _row(tr('From'), '${c['lastPurchase']['supplier']}'),
          ],
          if ((c['suppliers'] as List? ?? []).length > 1) _row(tr('Also bought from'), (c['suppliers'] as List).skip(1).join(', ')),
          if ((c['batches'] as List).isNotEmpty) ...[
            const Divider(),
            Text(tr('Batches'), style: const TextStyle(fontWeight: FontWeight.w600)),
            for (final b in c['batches'] as List) _row('${b['batchNumber']}${b['expireDate'] == null ? '' : ' · ${tr('expires {0}', [shortDate(DateTime.parse(b['expireDate']))])}'}', qty(b['stock'])),
          ],
        ] else ...[
          const SizedBox(height: AppSpace.md),
          if (_offline) Text(tr('Offline: showing what is saved on this device.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)) else const LinearProgressIndicator(),
        ],
      ]),
    );
  }
}

/// Scan or type to see a product's card, without selling or editing it.
class LookupScreen extends StatefulWidget {
  const LookupScreen({super.key});

  @override
  State<LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends State<LookupScreen> {
  final _field = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<PosProvider>().loadItems());
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  /// A scanner types the code and presses Enter; an exact code opens the card at once.
  void _submit(String text) {
    final item = context.read<PosProvider>().findByCode(text);
    if (item != null) {
      _field.clear();
      setState(() => _query = '');
      showProductCard(context, item);
    }
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final item = context.read<PosProvider>().findByCode(code);
    if (item == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('No product has the code {0}', [code]))));
      return;
    }
    showProductCard(context, item);
  }

  @override
  Widget build(BuildContext context) {
    final results = _query.trim().isEmpty ? <Item>[] : context.watch<PosProvider>().search(_query).take(30).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Look up a product')), actions: [if (canScanWithCamera) IconButton(tooltip: tr('Scan'), icon: const Icon(LucideIcons.scanBarcode), onPressed: _scan)]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: SearchField(hint: tr('Scan a barcode or type a name'), controller: _field, autofocus: true, onChanged: (v) => setState(() => _query = v), onSubmitted: _submit),
        ),
        Expanded(
          child: results.isEmpty
              ? Center(child: Text(_query.trim().isEmpty ? tr('Price, stock, cost and history in one place.') : tr('No products match'), style: const TextStyle(color: AppColors.muted)))
              : ListView(children: [
                  for (final i in results)
                    ListTile(
                      title: Text(i.name),
                      subtitle: Text([if (i.sku != null) i.sku!, i.basePrice.toStringAsFixed(2)].join(' · ')),
                      trailing: const Icon(LucideIcons.chevronRight),
                      onTap: () => showProductCard(context, i),
                    ),
                ]),
        ),
      ]),
    );
  }
}
