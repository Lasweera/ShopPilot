import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../sync/sync_status_screen.dart';
import '../../core/i18n.dart';

/// Sits at the top of the POS screen. Silent when everything's normal -
/// only takes up space when there's something the cashier should know.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final connectivity = context.watch<ConnectivityProvider>();
    final sync = context.watch<SyncService>();
    final pending = sync.pendingCount + sync.failedCount;

    if (connectivity.isOnline && pending == 0) return const SizedBox.shrink();

    final isOffline = !connectivity.isOnline;
    final color = isOffline ? AppColors.warning : AppColors.accent;
    final message = isOffline
        ? tr('You\'re offline{0}', [pending > 0 ? ' - $pending sale${pending == 1 ? '' : 's'} saved on this device' : ' - sales will be saved on this device'])
        : tr('{0} item{1} waiting to sync', [pending, pending == 1 ? '' : 's']);

    return Material(
      color: color.withValues(alpha: 0.12),
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SyncStatusScreen())),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(isOffline ? LucideIcons.cloudOff : LucideIcons.refreshCw, color: color, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(message, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13))),
              Icon(LucideIcons.chevronRight, color: color, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
