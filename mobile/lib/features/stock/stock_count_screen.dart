import '../../core/offline/local_database.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../insights/insight_pages.dart';
import '../pos/barcode_scan_screen.dart';
import '../pos/pos_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/inventory_batch.dart';
import '../../core/models/numbers.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

/// Type what is on the shelf; only the differences are saved.
class StockCountScreen extends StatefulWidget {
  const StockCountScreen({super.key});

  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  final _clientRef = const Uuid().v4();
  List<InventoryBatch>? _batches;
  String? _loadError;
  final Map<String, double> _counted = {};
  String _query = '';
  bool _saving = false;

  // Expected numbers stay hidden until the count is checked, so they can't steer it.
  bool _reviewing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      // With a connection, from the server: differences are worked out against what it holds.
      // Without one, from this device, which already counts the sales rung up since.
      final rows = context.read<ConnectivityProvider>().isOnline ? await context.read<ApiClient>().get('/inventory') as List : await LocalDatabase.readCachedInventory();
      final batches = [for (final r in rows) InventoryBatch.fromJson(Map<String, dynamic>.from(r))]..sort((a, b) => a.itemName.compareTo(b.itemName));
      if (mounted) setState(() => _batches = batches);
    } catch (e) {
      if (mounted) setState(() => _loadError = e is ApiException ? e.message : tr('Counting needs a connection. Check it and try again.'));
    }
  }

  // Rows are rebuilt with the new number after a scan.
  int _scans = 0;

  /// Each scan counts one more of that product, against its first batch.
  Future<void> _scan() async {
    final messenger = ScaffoldMessenger.of(context);
    final pos = context.read<PosProvider>();
    await pos.loadItems();
    if (!mounted) return;
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final item = pos.items.where((i) => i.matchesCode(code.toLowerCase())).firstOrNull;
    final batch = item == null ? null : _batches!.where((b) => b.itemId == item.id).firstOrNull;
    if (batch == null) {
      messenger.showSnackBar(SnackBar(content: Text(item == null ? tr('No product has the code {0}', [code]) : tr('{0} has no stock batch here', [item.name]))));
      return;
    }
    setState(() {
      _counted[batch.id] = roundQty((_counted[batch.id] ?? 0) + 1);
      _scans++;
    });
    messenger.showSnackBar(SnackBar(content: Text(tr('{0}: {1} counted', [batch.itemName, fmtQty(_counted[batch.id]!)]))));
  }

  List<InventoryBatch> get _differences => [
        for (final b in _batches ?? <InventoryBatch>[])
          if (_counted[b.id] != null && _counted[b.id] != b.stock) b,
      ];

  Future<void> _save() async {
    final changes = _differences;
    final ok = await confirmDestructive(
      context,
      title: tr('Save this count?'),
      message: tr('{0} batch{1} will change to match what you counted.', [changes.length, changes.length == 1 ? '' : 'es']),
      action: tr('Save count'),
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final sent = await context.read<SyncService>().sendOrQueue(tr('Stock count'), '/stock/count', {
        'clientRef': _clientRef,
        'lines': [
          for (final b in changes) {'inventoryId': b.id, 'expected': jsonQty(b.stock), 'counted': jsonQty(_counted[b.id]!)},
        ],
      });
      if (!sent) {
        for (final b in changes) {
          await LocalDatabase.applyCachedStockChange(b.id, roundQty(_counted[b.id]! - b.stock));
        }
      }
      messenger.showSnackBar(SnackBar(content: Text(sent ? tr('Count saved') : tr('Saved on this device. It will be sent when you are online.'))));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server. Try again.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Sales still on this device haven't left the server's stock yet, so
    // counting now would take them off twice.
    final unsynced = context.watch<SyncService>().pendingCount > 0;
    final batches = _batches;
    final changes = _differences.length;
    final shown = batches?.where((b) => '${b.itemName} ${b.batchNumber}'.toLowerCase().contains(_query.toLowerCase())).toList();

    return Scaffold(
      appBar: AppBar(title: Text(tr('Count stock')), actions: [
        if (canScanWithCamera && batches != null) IconButton(tooltip: tr('Scan to count'), icon: const Icon(LucideIcons.scanBarcode), onPressed: _scan),
      ]),
      bottomNavigationBar: batches == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: ElevatedButton(
                  onPressed: !_reviewing
                      ? (_counted.isEmpty ? null : () => setState(() => _reviewing = true))
                      : !unsynced && changes > 0 && !_saving
                          ? _save
                          : null,
                  child: Text(!_reviewing
                      ? (_counted.isEmpty ? tr('Count what is on the shelf') : tr('Check {0} counted', [_counted.length]))
                      : unsynced
                          ? tr('Sync pending sales first')
                          : changes == 0
                              ? tr('No differences yet')
                              : tr('Save {0} difference{1}', [changes, changes == 1 ? '' : 's'])),
                ),
              ),
            ),
      body: _loadError != null
          ? ErrorState(message: _loadError!, onRetry: _load)
          : batches == null
              ? const LoadingState()
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.sm),
                        child: SearchField(hint: tr('Search item or batch'), onChanged: (v) => setState(() => _query = v)),
                      ),
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.all(AppSpace.lg),
                          itemCount: shown!.length,
                          separatorBuilder: (_, __) => const SizedBox(height: AppSpace.sm),
                          itemBuilder: (_, i) => _row(shown[i]),
                        ),
                      ),
                    ]),
                  ),
                ),
    );
  }

  Widget _row(InventoryBatch b) {
    final counted = _counted[b.id];
    final difference = counted == null || !_reviewing ? 0.0 : roundQty(counted - b.stock);
    return AppCard(
      key: ValueKey('${b.id}-$_scans'),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.itemName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(_reviewing ? tr('Batch {0} · system {1}', [b.batchNumber, fmtQty(b.stock)]) : tr('Batch {0}', [b.batchNumber]), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            if (difference != 0)
              Text(
                difference > 0 ? tr('{0} more than expected', [fmtQty(difference)]) : '${fmtQty(-difference)} missing',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: difference > 0 ? AppColors.success : AppColors.danger),
              ),
            if (difference != 0)
              InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TrailPage(itemId: b.itemId, name: b.itemName))),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(tr('See what changed it'), style: const TextStyle(fontSize: 12, color: AppColors.accent))),
              ),
          ]),
        ),
        const SizedBox(width: AppSpace.md),
        SizedBox(
          width: 96,
          // A form field keeps what was typed when the row scrolls away.
          child: TextFormField(
            initialValue: counted == null ? null : fmtQty(counted),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.right,
            decoration: InputDecoration(labelText: tr('Counted')),
            onChanged: (v) {
              final n = double.tryParse(v);
              setState(() => n == null || n < 0 ? _counted.remove(b.id) : _counted[b.id] = n);
            },
          ),
        ),
      ]),
    );
  }
}
