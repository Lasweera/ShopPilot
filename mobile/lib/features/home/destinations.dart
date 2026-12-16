import '../insights/insights_screen.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../approvals/approvals_screen.dart';
import '../customers/customers_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../expenses/expenses_screen.dart';
import '../shifts/shift_screen.dart';
import '../inventory/inventory_screen.dart';
import '../items/items_screen.dart';
import '../orders/order_history_screen.dart';
import '../pos/pos_screen.dart';
import '../purchases/purchases_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../special_orders/special_orders_screen.dart';
import '../staff/staff_screen.dart';
import '../suppliers/suppliers_screen.dart';
import '../sync/sync_status_screen.dart';
import '../../core/i18n.dart';
import '../../core/models/business.dart';

const stockRole = 'INVENTORY';

bool isManager(String role) => role == 'OWNER' || role == 'ADMIN' || role == 'MANAGER';

String roleLabel(String role) => role == stockRole ? tr('Stock staff') : (role.isEmpty ? '' : tr(role[0] + role.substring(1).toLowerCase()));

/// Set to move to a place from anywhere, such as by voice.
final goTo = ValueNotifier<Destination?>(null);

/// Bumped to bring the sales screen forward from a page on top of it.
final openSalesScreen = ValueNotifier<int>(0);

/// Every place in the app, in sidebar order, under one name everywhere.
enum Destination {
  dashboard('Dashboard', 'Home', LucideIcons.layoutDashboard),
  pos('Point of Sale', 'Sell', LucideIcons.store),
  history('Transactions', 'History', LucideIcons.receipt),
  products('Products', 'Products', LucideIcons.package),
  inventory('Inventory', 'Stock', LucideIcons.boxes),
  purchases('Purchases', 'Purchases', LucideIcons.clipboardList),
  suppliers('Suppliers', 'Suppliers', LucideIcons.truck),
  customers('Customers', 'Customers', LucideIcons.contact),
  specialOrders('Special orders', 'Orders', LucideIcons.packageCheck),
  shift('Cash shift', 'Shift', LucideIcons.banknote),
  expenses('Expenses', 'Expenses', LucideIcons.wallet),
  employees('Employees', 'Employees', LucideIcons.users),
  reports('Reports', 'Reports', LucideIcons.chartColumn),
  assistant('Shop helpers', 'Helpers', LucideIcons.listChecks),
  approvals('Approvals', 'Approvals', LucideIcons.shieldCheck),
  sync('Sync status', 'Sync', LucideIcons.refreshCw),
  settings('Settings', 'Settings', LucideIcons.settings);

  final String label;
  final String shortLabel;
  final IconData icon;
  const Destination(this.label, this.shortLabel, this.icon);

  /// Whether this shop's mode and settings show the place at all.
  bool shownIn(Business? b) => switch (this) {
        specialOrders => b?.has('specialOrders') ?? false,
        _ => true,
      };

  /// Mirrors what the server lets each role do.
  bool allows(String role) {
    // The accountant looks at records and reports and changes nothing.
    if (role == 'ACCOUNTANT') {
      return switch (this) { dashboard || reports || history || customers || suppliers || expenses || products || inventory || sync || settings => true, _ => false };
    }
    final manages = role == 'OWNER' || role == 'ADMIN' || role == 'MANAGER';
    return switch (this) {
      dashboard || suppliers || reports || assistant || expenses || approvals => manages,
      // Stock staff book goods in, but never sell or see money or customers.
      purchases => manages || role == stockRole,
      pos || history || customers || specialOrders || shift => role != stockRole,
      employees => role == 'OWNER' || role == 'ADMIN',
      _ => true,
    };
  }

  Widget screen(void Function(Destination) open) => switch (this) {
        dashboard => DashboardScreen(open: open),
        pos => const PosScreen(),
        history => const OrderHistoryScreen(),
        products => const ItemsScreen(),
        inventory => const InventoryScreen(),
        purchases => const PurchasesScreen(),
        suppliers => const SuppliersScreen(),
        customers => const CustomersScreen(),
        specialOrders => const SpecialOrdersScreen(),
        shift => const ShiftScreen(),
        expenses => const ExpensesScreen(),
        approvals => const ApprovalsScreen(),
        employees => const StaffScreen(),
        reports => const ReportsScreen(),
        assistant => const InsightsScreen(),
        sync => const SyncStatusScreen(),
        settings => const SettingsScreen(),
      };
}
