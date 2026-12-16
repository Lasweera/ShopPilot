import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/form_sheet.dart';
import '../widgets/states.dart';
import '../widgets/status_pill.dart';
import '../../core/i18n.dart';

/// Stock moving between shops: sent here, counted in at the other end.
class TransfersScreen extends StatefulWidget {
  const TransfersScreen({super.key});

  @override
  State<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends State<TransfersScreen> {
  List<Map>? _transfers;
  List<Map> _branches = [];
  List<Map> _tips = [];
  String _current = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = context.read<ApiClient>();
      final branches = await api.get('/branches') as Map;
      final transfers = await api.get('/transfers') as List;
      final tips = await api.get('/transfers/suggestions') as List;
      if (!mounted) return;
      setState(() {
        _branches = (branches['branches'] as List).cast<Map>();
        _current = branches['current'] as String;
        _transfers = transfers.cast<Map>();
        _tips = tips.cast<Map>();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Connect to the internet and try again.'));
    }
  }

  Future<void> _send({Map? tip}) async {
    final api = context.read<ApiClient>();
    final messenger = ScaffoldMessenger.of(context);
    final others = [for (final b in _branches) if (b['id'] != _current) b];
    if (others.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Add a second branch first, under Settings.'))));
      return;
    }
    final List<Map> batches;
    try {
      batches = [for (final b in await api.get('/inventory') as List) if (toNum(b['stock']) > 0) b as Map];
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Connect to the internet and try again.'))));
      return;
    }
    if (!mounted) return;
    final wanted = tip == null ? null : batches.where((b) => b['itemId'] == tip['itemId']).firstOrNull;
    var batch = wanted?['id'] as String?;
    var to = tip == null ? others.first['id'] as String : tip['toId'] as String;
    final quantity = TextEditingController(text: wanted == null ? '' : fmtQty(toNum(tip!['quantity']).clamp(0, toNum(wanted['stock'])).toDouble()));
    final ref = const Uuid().v4();
    final saved = await showFormSheet(
      context,
      (_) => FormSheet(
        title: tr('Send stock'),
        action: tr('Send'),
        onSave: () => api.post('/transfers', body: {
          'toBranchId': to,
          'clientRef': ref,
          'lines': [
            {'inventoryId': batch, 'quantity': double.parse(quantity.text)},
          ],
        }),
        children: [
          DropdownButtonFormField<String>(
            initialValue: batch,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Product and batch')),
            items: [
              for (final b in batches)
                DropdownMenuItem(value: b['id'] as String, child: Text('${b['item']['name']} · ${b['batchNumber']} (${fmtQty(toNum(b['stock']))})', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => batch = v,
            validator: (v) => v == null ? tr('Choose what to send') : null,
          ),
          DropdownButtonFormField<String>(
            initialValue: to,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Send to')),
            items: [for (final b in others) DropdownMenuItem(value: b['id'] as String, child: Text(b['name'] as String))],
            onChanged: (v) => to = v!,
          ),
          TextFormField(
            controller: quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Quantity')),
            validator: (v) {
              final n = double.tryParse(v ?? '') ?? 0;
              final have = batches.where((b) => b['id'] == batch).map((b) => toNum(b['stock'])).firstOrNull ?? 0;
              return n <= 0 ? tr('Enter a quantity') : (batch != null && n > have ? tr('Only {0} here', [fmtQty(have)]) : null);
            },
          ),
        ],
      ),
    );
    if (saved) await _load();
  }

  Future<void> _receive(Map transfer) async {
    final api = context.read<ApiClient>();
    final lines = (transfer['lines'] as List).cast<Map>();
    final counted = [for (final l in lines) TextEditingController(text: fmtQty(toNum(l['quantity'])))];
    final saved = await showFormSheet(
      context,
      (_) => FormSheet(
        title: tr('Count what arrived'),
        action: tr('Receive'),
        onSave: () => api.post('/transfers/${transfer['id']}/receive', body: {
          'lines': [for (final (i, l) in lines.indexed) {'lineId': l['id'], 'quantity': double.parse(counted[i].text)}],
        }),
        children: [
          for (final (i, l) in lines.indexed)
            TextFormField(
              controller: counted[i],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('{0} ({1} sent)', [l['itemName'], fmtQty(toNum(l['quantity']))])),
              validator: (v) {
                final n = double.tryParse(v ?? '');
                return n == null || n < 0 || n > toNum(l['quantity']) ? tr('0 to {0}', [fmtQty(toNum(l['quantity']))]) : null;
              },
            ),
        ],
      ),
    );
    if (saved) await _load();
  }

  Future<void> _cancel(Map transfer) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<ApiClient>().post('/transfers/${transfer['id']}/cancel');
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not cancel'))));
    }
  }

  Widget _transfer(Map t) {
    final status = t['status'] as String;
    final lines = (t['lines'] as List).cast<Map>();
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${t['from']} → ${t['to']}', style: const TextStyle(fontWeight: FontWeight.w600))),
            StatusPill(
              label: status == 'SENT' ? tr('On the way') : status == 'RECEIVED' ? tr('Received') : tr('Cancelled'),
              color: status == 'SENT' ? AppColors.warning : status == 'RECEIVED' ? AppColors.success : AppColors.muted,
            ),
          ]),
          for (final l in lines)
            Text(
              '${fmtQty(toNum(l['quantity']))} × ${l['itemName']}'
              '${l['received'] != null && toNum(l['received']) < toNum(l['quantity']) ? ' (only ${fmtQty(toNum(l['received']))} arrived)' : ''}',
            ),
          Text(tr('Sent by {0}{1}', [t['sentBy'], t['receivedBy'] == null ? '' : ', received by ${t['receivedBy']}']), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          if (t['canReceive'] == true || t['canCancel'] == true)
            Align(
              alignment: Alignment.centerRight,
              child: t['canReceive'] == true
                  ? ElevatedButton(onPressed: () => _receive(t), child: Text(tr('Receive')))
                  : TextButton(onPressed: () => _cancel(t), child: Text(tr('Cancel and take back'))),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Transfers'))),
        floatingActionButton: _transfers == null ? null : FloatingActionButton.extended(onPressed: _send, icon: const Icon(LucideIcons.send), label: Text(tr('Send stock'))),
        body: _error != null
            ? ErrorState(message: _error!, onRetry: _load)
            : _transfers == null
                ? const LoadingState()
                : ListView(padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, 88), children: [
                    if (_tips.isNotEmpty) ...[
                      Text(tr('Suggested moves'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      Text(tr('From the last 30 days of sales, weighed against the trip cost set on each branch.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                      for (final tip in _tips.take(10))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${fmtQty(toNum(tip['quantity']))} × ${tip['itemName']}: ${tip['from']} → ${tip['to']}'),
                          subtitle: Text([
                            tip['reason'] as String,
                            if (tip['worthIt'] == false) tr('Probably not worth a trip: it costs {0}, more than these goods would earn.', [toNum(tip['tripCost']).toStringAsFixed(2)]),
                          ].join('. ')),
                          trailing: tip['fromId'] == _current ? TextButton(onPressed: () => _send(tip: tip), child: Text(tr('Send'))) : null,
                        ),
                      const Divider(),
                    ],
                    if (_transfers!.isEmpty) Padding(padding: const EdgeInsets.all(AppSpace.xl), child: Center(child: Text(tr('Nothing has been moved yet'), style: const TextStyle(color: AppColors.muted)))),
                    for (final t in _transfers!) _transfer(t),
                  ]),
      );
}
