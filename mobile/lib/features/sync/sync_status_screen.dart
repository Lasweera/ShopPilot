import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/i18n.dart';
import '../../core/models/numbers.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/local_database.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../business/business_provider.dart';
import '../widgets/app_card.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/centered_content.dart';
import '../widgets/empty_state.dart';
import '../widgets/last_time.dart';
import '../widgets/status_pill.dart';
import 'sync_problem.dart';

/// What is waiting to be sent from this device, and what the server refused. A refused change stays
/// here, with the reason in plain words, until the owner retries it or discards it.
class SyncStatusScreen extends StatefulWidget {
  const SyncStatusScreen({super.key});

  @override
  State<SyncStatusScreen> createState() => _SyncStatusScreenState();
}

class _SyncStatusScreenState extends State<SyncStatusScreen> {
  List<Map<String, dynamic>> _failed = [];
  List<Map<String, dynamic>> _pending = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final failed = await LocalDatabase.readOutbox(status: 'failed');
    final pending = await LocalDatabase.readOutbox(status: 'pending');
    if (!mounted) return;
    setState(() {
      _failed = failed;
      _pending = pending;
      _loading = false;
    });
  }

  Future<void> _syncNow() async {
    final connectivity = context.read<ConnectivityProvider>();
    if (!connectivity.isOnline) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('You\'re offline - connect to the internet to sync.'))));
      return;
    }
    await context.read<SyncService>().syncNow();
    await _load();
  }

  Future<void> _retry(String outboxId) async {
    await context.read<SyncService>().retry(outboxId);
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    await _syncNow();
  }

  Future<void> _discard(String outboxId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(tr('Discard this item?')),
        content: Text(tr('This will remove it from the sync queue permanently - it will NOT be sent to the server. Only do this if you\'re sure it shouldn\'t have happened.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Discard'), style: const TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    await context.read<SyncService>().discard(outboxId);
    await _load();
  }

  Future<void> _openDetails(Map<String, dynamic> entry) async {
    final id = entry['id'] as String;
    final sale = entry['type'] == 'CREATE_SALE' ? (await LocalDatabase.readLocalSales()).where((s) => s['id'] == id).firstOrNull : null;
    if (!mounted) return;
    final currency = context.read<BusinessProvider>().business?.currencySymbol ?? '';
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SyncEntryDetails(entry: entry, sale: sale, currency: currency),
    );
    if (!mounted) return;
    if (action == 'retry') await _retry(id);
    if (action == 'mine' && mounted) {
      final sync = context.read<SyncService>();
      await sync.sendAnyway(id);
      await sync.syncNow();
      if (mounted) await _load();
    }
    if (action == 'discard') await _discard(id);
  }

  Widget _row(Map<String, dynamic> entry) {
    final failed = entry['status'] == 'failed';
    final type = entry['type'] as String;
    final payload = queuedPayload(entry);
    final problem = failed ? explainSyncError(entry['errorMessage']?.toString()) : null;
    final color = failed ? AppColors.danger : AppColors.accent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openDetails(entry),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Row(children: [
              Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)), child: Icon(queuedIcon(type), color: color, size: 20)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(describeQueued(type, payload), style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(shortDateTime(entry['createdAt']?.toString()), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                  if (problem != null) ...[const SizedBox(height: 2), Text(problem.what, style: const TextStyle(color: AppColors.danger, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis)],
                ]),
              ),
              const SizedBox(width: 8),
              failed ? StatusPill(label: tr('Needs a look'), color: AppColors.danger, icon: LucideIcons.triangleAlert) : StatusPill(label: tr('Waiting'), color: AppColors.warning, icon: LucideIcons.clock),
              const Icon(LucideIcons.chevronRight, size: 18, color: AppColors.muted),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final connectivity = context.watch<ConnectivityProvider>();
    final empty = _failed.isEmpty && _pending.isEmpty;

    return Scaffold(
      appBar: AppTopBar(title: tr('Sync status')),
      body: CenteredContent(
        child: RefreshIndicator(
          onRefresh: _load,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    AppCard(
                      child: Row(children: [
                        Icon(connectivity.isOnline ? LucideIcons.cloud : LucideIcons.cloudOff, color: connectivity.isOnline ? AppColors.success : AppColors.danger),
                        const SizedBox(width: 12),
                        Expanded(child: Text(connectivity.isOnline ? tr('Online') : tr('Offline - changes are being saved on this device'), style: const TextStyle(fontWeight: FontWeight.w600))),
                      ]),
                    ),
                    const Padding(padding: EdgeInsets.only(top: 8), child: LastTime(cacheKey: 'lastSync', label: 'Waiting items last sent: {0}', never: 'Nothing has had to wait on this device yet')),
                    const SizedBox(height: 16),
                    if (empty)
                      EmptyState(icon: LucideIcons.cloud, title: tr('All synced'), message: tr('Nothing is waiting to sync right now.'))
                    else ...[
                      if (_failed.isNotEmpty) ...[
                        Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(tr('Needs your attention ({0})', [_failed.length]), style: Theme.of(context).textTheme.titleMedium)),
                        Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(tr('The server refused these. They stay here until you retry or discard them; nothing is lost.'), style: const TextStyle(color: AppColors.muted, fontSize: 13))),
                        ..._failed.map(_row),
                        const SizedBox(height: 12),
                      ],
                      if (_pending.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(children: [
                            Expanded(child: Text(tr('Waiting to send ({0})', [_pending.length]), style: Theme.of(context).textTheme.titleMedium)),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(onPressed: sync.isSyncing ? null : _syncNow, icon: sync.isSyncing ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(LucideIcons.refreshCw, size: 18), label: Text(sync.isSyncing ? tr('Syncing…') : tr('Sync now'))),
                          ]),
                        ),
                        ..._pending.map(_row),
                      ],
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

/// One queued change in full: when it was made, what it holds, and, if it was refused, why and what to do.
class SyncEntryDetails extends StatelessWidget {
  final Map<String, dynamic> entry;
  final Map<String, dynamic>? sale;
  final String currency;
  const SyncEntryDetails({super.key, required this.entry, required this.sale, required this.currency});

  String _money(Object? v) => '$currency ${toNum(v).toStringAsFixed(2)}'.trim();

  @override
  Widget build(BuildContext context) {
    final failed = entry['status'] == 'failed';
    final type = entry['type'] as String;
    final payload = queuedPayload(entry);
    final problem = explainSyncError(entry['errorMessage']?.toString());
    final items = [for (final i in (sale?['items'] as List? ?? const [])) i as Map];

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg + MediaQuery.of(context).viewInsets.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(describeQueued(type, payload), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 2),
          Text(tr('Made on this device {0}', [shortDateTime(entry['createdAt']?.toString())]), style: const TextStyle(color: AppColors.muted)),
          if (sale != null) ...[
            const SizedBox(height: AppSpace.md),
            for (final i in items) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [Expanded(child: Text('${fmtQty(toNum(i['quantity']))} × ${i['name']}')), Text(_money(i['total']))])),
            const Divider(),
            Row(children: [Expanded(child: Text(tr('Total'), style: const TextStyle(fontWeight: FontWeight.w700))), Text(_money(sale!['total']), style: const TextStyle(fontWeight: FontWeight.w700))]),
            if (sale!['customerName'] != null) Text(tr('Customer: {0}', ['${sale!['customerName']}']), style: const TextStyle(color: AppColors.muted)),
          ],
          if (failed) ...[
            const SizedBox(height: AppSpace.lg),
            Container(
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('What happened'), style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(problem.what),
                const SizedBox(height: AppSpace.sm),
                Text(tr('What you can do'), style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(problem.advice),
                if ((entry['errorMessage']?.toString() ?? '').isNotEmpty && problem.what != entry['errorMessage'].toString()) ...[
                  const SizedBox(height: AppSpace.sm),
                  Text(tr('The server said: {0}', ['${entry['errorMessage']}']), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ],
              ]),
            ),
            const SizedBox(height: AppSpace.lg),
            Row(children: [
              if (problem.retryHelps) Expanded(child: ElevatedButton.icon(onPressed: () => Navigator.of(context).pop('retry'), icon: const Icon(LucideIcons.refreshCw, size: 18), label: Text(tr('Try again')))),
              if (problem.retryHelps) const SizedBox(width: AppSpace.sm),
              if (problem.what.contains('changed on another device')) ...[
                Expanded(child: ElevatedButton(onPressed: () => Navigator.of(context).pop('mine'), child: Text(tr('Send mine anyway')))),
                const SizedBox(width: AppSpace.sm),
              ],
              Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.of(context).pop('discard'), icon: const Icon(LucideIcons.trash2, size: 18), label: Text(tr('Discard')))),
            ]),
          ] else ...[
            const SizedBox(height: AppSpace.md),
            Text(tr('It will be sent automatically when the connection is back.'), style: const TextStyle(color: AppColors.muted)),
          ],
        ]),
      ),
    );
  }
}
