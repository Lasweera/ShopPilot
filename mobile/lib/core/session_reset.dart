import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../features/auth/auth_provider.dart';
import '../features/pos/pos_provider.dart';
import '../features/inventory/inventory_provider.dart';
import '../features/suppliers/suppliers_provider.dart';
import '../features/purchases/purchases_provider.dart';
import '../features/staff/staff_provider.dart';
import '../features/orders/order_history_provider.dart';
import '../features/business/business_provider.dart';
import '../features/dashboard/dashboard_provider.dart';
import 'license/license_provider.dart';
import 'offline/local_database.dart';
import 'offline/sync_service.dart';
import '../features/auth/login_screen.dart';
import 'i18n.dart';

/// Clears every provider's in-memory data and the saved session, plus the
/// on-device read-through cache. Deliberately does NOT touch the outbox
/// or local_sales tables - those represent real pending transactions.
Future<void> resetSessionAndData(BuildContext context) async {
  await context.read<AuthProvider>().logout();
  await LocalDatabase.clearCachesOnly();
  context.read<PosProvider>().reset();
  context.read<InventoryProvider>().reset();
  context.read<SuppliersProvider>().reset();
  context.read<PurchasesProvider>().reset();
  context.read<StaffProvider>().reset();
  context.read<OrderHistoryProvider>().reset();
  context.read<BusinessProvider>().reset();
  context.read<LicenseProvider>().reset();
  context.read<DashboardProvider>().reset();
}

enum _LogoutChoice { cancel, syncFirst, logoutAnyway }

/// The actual "Log out" action from the drawer - checks for unsynced
/// offline data first and warns before proceeding if there's anything
/// pending, since a different business logging in before it syncs could
/// otherwise send it under the wrong account.
Future<void> attemptLogout(BuildContext context) async {
  final sync = context.read<SyncService>();
  await sync.refreshCounts();
  final pending = sync.pendingCount + sync.failedCount;

  if (pending > 0) {
    final choice = await showDialog<_LogoutChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(LucideIcons.triangleAlert, color: AppColors.warning, size: 32),
        title: Text(tr('Unsynced data on this device')),
        content: Text(
          tr('There {0} {1} item{2} (sales, restocks, etc.) ' 'that haven\'t synced to the server yet. If a different account logs in on this device before they sync, ' 'they could be sent under the wrong business.\n\nWe recommend staying online until syncing finishes.', [pending == 1 ? 'is' : 'are', pending, pending == 1 ? '' : 's']),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(_LogoutChoice.cancel), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(_LogoutChoice.syncFirst), child: Text(tr('Sync now'))),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(_LogoutChoice.logoutAnyway), child: Text(tr('Log out anyway'), style: const TextStyle(color: AppColors.danger))),
        ],
      ),
    );

    if (choice == null || choice == _LogoutChoice.cancel) return;

    if (choice == _LogoutChoice.syncFirst) {
      await sync.syncNow();
      if (!context.mounted) return;
      if (sync.pendingCount + sync.failedCount > 0) {
        if (context.mounted) await attemptLogout(context);
        return;
      }
    }
  }

  if (!context.mounted) return;
  await resetSessionAndData(context);
  if (context.mounted) {
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (r) => false);
  }
}
