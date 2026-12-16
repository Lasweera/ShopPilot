import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/csv.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

const _labels = {
  'APPROVAL': 'Approval',
  'PURCHASE_ORDER': 'Purchase order',
  'SUPPLIER_PAYMENT': 'Supplier paid',
  'PURCHASE_RETURN': 'Returned to supplier',
  'REFUND': 'Refund',
  'BILL_DISCOUNT': 'Discount',
  'PRICE_CHANGED': 'Price change',
  'BULK_PRICE': 'Bulk price change',
  'SETTINGS': 'Settings',
  'IMPORT': 'Import',
  'ITEM_ARCHIVED': 'Archived',
  'ITEM_RESTORED': 'Restored',
  'ITEM_DELETED': 'Deleted',
};

String actionLabel(String action) => _labels[action] ?? (action[0] + action.substring(1).toLowerCase().replaceAll('_', ' '));

/// Who did what, newest first. The server only ever adds to this list.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final rows = await context.read<ApiClient>().get('/audit') as List;
      if (mounted) setState(() => _rows = [for (final r in rows) Map<String, dynamic>.from(r)]);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Connect to the internet and try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows?.where((r) => '${actionLabel(r['action'])} ${r['summary']} ${r['userName']}'.toLowerCase().contains(_query.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Activity log')), actions: [
        if (rows != null)
          TextButton(
            onPressed: () => exportCsv(context, 'activity', [
              ['When', 'Who', 'Device', 'What', 'Detail'],
              for (final r in rows) [r['createdAt'], r['userName'], r['deviceName'], actionLabel(r['action']), r['summary']],
            ]),
            child: Text(tr('Export')),
          ),
      ]),
      body: _error != null
          ? ErrorState(message: _error!, onRetry: _load)
          : rows == null
              ? const LoadingState()
              : Column(children: [
                  Padding(padding: const EdgeInsets.all(AppSpace.lg), child: SearchField(hint: tr('Search activity'), onChanged: (v) => setState(() => _query = v))),
                  Expanded(
                    child: rows.isEmpty
                        ? Center(child: Text(tr('Nothing recorded yet'), style: const TextStyle(color: AppColors.muted)))
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final r = rows[i];
                              return ListTile(
                                title: Text('${actionLabel(r['action'])} · ${r['summary']}'),
                                subtitle: Text('${r['userName'] ?? 'Unknown'} · ${shortDateTime(DateTime.parse(r['createdAt']))}${r['deviceName'] == null ? '' : ' · ${r['deviceName']}'}'),
                              );
                            },
                          ),
                  ),
                ]),
    );
  }
}
