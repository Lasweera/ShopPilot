import 'dart:convert';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../widgets/centered_content.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/last_time.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/offline/sync_service.dart';
import '../../core/offline/local_database.dart';
import '../../core/offline/connectivity_provider.dart';
import '../widgets/empty_state.dart';
import '../widgets/app_card.dart';
import '../widgets/status_pill.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

class SyncStatusScreen extends StatefulWidget {
  const SyncStatusScreen({super.key});

  @override
  State<SyncStatusScreen> createState() => _SyncStatusScreenState();
}

class _SyncStatusScreenState extends State<SyncStatusScreen> {
  List<Map<String, dynamic>> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final pending = await LocalDatabase.readOutbox(status: 'pending');
    final failed = await LocalDatabase.readOutbox(status: 'failed');
    if (!mounted) return;
    setState(() {
      _entries = [...failed, ...pending];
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
    await context.read<SyncService>().discard(outboxId);
    await _load();
  }

  String _describe(Map<String, dynamic> entry) {
    switch (entry['type']) {
      case 'CREATE_SALE': return tr('Sale');
      case 'CREATE_ITEM': return tr('New item');
      case 'CREATE_SUPPLIER': return tr('New supplier');
      case 'CREATE_INVENTORY': return tr('Stock restock');
      case 'CREATE_PURCHASE': return tr('Purchase');
      case 'API_CALL': return '${(jsonDecode(entry['payload'] as String) as Map)['summary'] ?? tr('Change')}';
      default: return entry['type'].toString();
    }
  }

  IconData _iconFor(String type) {
    switch (type) {
      case 'CREATE_SALE': return LucideIcons.store;
      case 'CREATE_ITEM': return LucideIcons.package;
      case 'CREATE_SUPPLIER': return LucideIcons.truck;
      case 'CREATE_INVENTORY': return LucideIcons.boxes;
      case 'CREATE_PURCHASE': return LucideIcons.clipboardList;
      default: return LucideIcons.refreshCw;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final connectivity = context.watch<ConnectivityProvider>();

    return Scaffold(
      appBar: AppTopBar(title: tr('Sync status')),
      body: CenteredContent(child: RefreshIndicator(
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
                  if (_entries.isEmpty)
                    EmptyState(icon: LucideIcons.cloud, title: tr('All synced'), message: tr('Nothing is waiting to sync right now.'))
                  else ...[
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(tr('{0} item{1} waiting', [_entries.length, _entries.length == 1 ? '' : 's']), style: const TextStyle(fontWeight: FontWeight.w600)),
                      ElevatedButton.icon(onPressed: sync.isSyncing ? null : _syncNow, icon: sync.isSyncing ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(LucideIcons.refreshCw, size: 18), label: Text(sync.isSyncing ? tr('Syncing…') : tr('Sync now'))),
                    ]),
                    const SizedBox(height: 12),
                    ...(_entries.map((entry) {
                      final isFailed = entry['status'] == 'failed';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AppCard(
                          child: Row(children: [
                            Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: (isFailed ? AppColors.danger : AppColors.accent).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)), child: Icon(_iconFor(entry['type'] as String), color: isFailed ? AppColors.danger : AppColors.accent, size: 20)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(_describe(entry), style: const TextStyle(fontWeight: FontWeight.w600)),
                                if (isFailed && entry['errorMessage'] != null) ...[const SizedBox(height: 2), Text(entry['errorMessage'].toString(), style: const TextStyle(color: AppColors.danger, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis)],
                              ]),
                            ),
                            const SizedBox(width: 8),
                            if (isFailed) StatusPill(label: tr('Failed'), color: AppColors.danger) else StatusPill(label: tr('Pending'), color: AppColors.warning),
                            if (isFailed) IconButton(icon: const Icon(LucideIcons.refreshCw, size: 20, color: AppColors.muted), tooltip: tr('Retry'), onPressed: () => _retry(entry['id'] as String)),
                            if (isFailed) IconButton(icon: const Icon(LucideIcons.trash2, size: 20, color: AppColors.muted), tooltip: tr('Discard'), onPressed: () => _discard(entry['id'] as String)),
                          ]),
                        ),
                      );
                    })),
                  ],
                ],
              ),
      )),
    );
  }
}
