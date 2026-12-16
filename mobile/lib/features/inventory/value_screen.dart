import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/csv.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

/// What the stock on hand cost, and what it would sell for.
class StockValueScreen extends StatefulWidget {
  const StockValueScreen({super.key});

  @override
  State<StockValueScreen> createState() => _StockValueScreenState();
}

class _StockValueScreenState extends State<StockValueScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final json = await context.read<ApiClient>().get('/reports/valuation');
      if (mounted) setState(() => _data = Map<String, dynamic>.from(json));
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Connect to the internet and try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final items = (data?['items'] as List?) ?? [];
    Widget figure(String label, Object? value) => Expanded(
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              FittedBox(child: Text(toNum(value).toStringAsFixed(2), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, fontFeatures: tabularFigures))),
            ]),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(tr('Stock value')), actions: [
        if (data != null)
          TextButton(
            onPressed: () => exportCsv(context, 'stock-value', [
              ['Product', 'Category', 'Stock', 'Cost value', 'Sales value'],
              for (final r in items) [r['name'], r['category'], r['stock'], r['cost'], r['retail']],
            ]),
            child: Text(tr('Export')),
          ),
      ]),
      body: _error != null
          ? ErrorState(message: _error!, onRetry: _load)
          : data == null
              ? const LoadingState()
              : ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                  Row(children: [figure(tr('At cost'), data['cost']), const SizedBox(width: AppSpace.md), figure(tr('At selling price'), data['retail'])]),
                  const SizedBox(height: AppSpace.sm),
                  Text(tr('Each batch is valued at what it cost.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                  const SizedBox(height: AppSpace.md),
                  for (final r in items)
                    ListTile(
                      title: Text(r['name']),
                      subtitle: Text(tr('{0} in stock · sells for {1}', [fmtQty(toNum(r['stock'])), toNum(r['retail']).toStringAsFixed(2)])),
                      trailing: Text(toNum(r['cost']).toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
                    ),
                ]),
    );
  }
}
