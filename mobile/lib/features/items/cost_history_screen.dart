import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

/// What one product has cost, and how its suppliers compare.
class CostHistoryScreen extends StatefulWidget {
  final String itemId;
  final String itemName;
  const CostHistoryScreen({super.key, required this.itemId, required this.itemName});

  @override
  State<CostHistoryScreen> createState() => _CostHistoryScreenState();
}

class _CostHistoryScreenState extends State<CostHistoryScreen> {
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
      final json = await context.read<ApiClient>().get('/purchasing/costs/${widget.itemId}');
      if (mounted) setState(() => _data = Map<String, dynamic>.from(json));
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Connect to the internet and try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    String money(Object? v) => toNum(v).toStringAsFixed(2);
    Widget title(String text) => Padding(padding: const EdgeInsets.only(bottom: AppSpace.sm), child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)));

    return Scaffold(
      appBar: AppBar(title: Text(widget.itemName)),
      body: _error != null
          ? ErrorState(message: _error!, onRetry: _load)
          : data == null
              ? const LoadingState()
              : (data['history'] as List).isEmpty
                  ? Center(child: Text(tr('Never bought from a supplier'), style: const TextStyle(color: AppColors.muted)))
                  : ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                      title(tr('Suppliers, cheapest last price first')),
                      for (final s in data['suppliers'] as List)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.sm),
                          child: AppCard(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(s['supplierName'], style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(tr('Last {0} · lowest {1} · average {2}', [money(s['lastCost']), money(s['lowestCost']), money(s['averageCost'])])),
                              Text(
                                [
                                  tr(s['purchases'] == 1 ? '{0} purchase' : '{0} purchases', [s['purchases']]),
                                  if (s['leadDays'] != null) tr('{0} days to deliver', [s['leadDays']]),
                                  if ((s['terms'] ?? '') != '') '${s['terms']}',
                                ].join(' · '),
                                style: const TextStyle(color: AppColors.muted, fontSize: 12),
                              ),
                            ]),
                          ),
                        ),
                      const SizedBox(height: AppSpace.md),
                      title(tr('Every purchase')),
                      for (final h in data['history'] as List)
                        ListTile(
                          title: Text(h['supplierName']),
                          subtitle: Text(tr('{0} · {1} units', [shortDate(DateTime.parse(h['date'])), fmtQty(toNum(h['quantity']))])),
                          trailing: Text(money(h['unitCost']), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
                        ),
                    ]),
    );
  }
}
