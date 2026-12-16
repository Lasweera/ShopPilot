import '../../core/license/license_provider.dart';
import '../license/license_screen.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'app_sidebar.dart';
import 'destinations.dart';
import 'more_screen.dart';
import '../auth/auth_provider.dart';
import '../approvals/approvals_screen.dart';
import '../../core/api/api_client.dart';
import '../business/business_provider.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// A sidebar on a desktop; a bottom bar on a phone, with the rest under More.
/// Owners and managers start on the dashboard, cashiers on the till.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  /// Null until the user picks somewhere.
  Destination? _selected;
  bool _more = false;
  bool? _collapsed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final business = context.read<BusinessProvider>();
      final license = context.read<LicenseProvider>();
      await business.load();
      if (business.business != null) await license.load(business.business!.id);
    });
    openSalesScreen.addListener(_openSales);
    goTo.addListener(_goTo);
    _approvalTimer = Timer.periodic(const Duration(seconds: 20), (_) => _checkApprovals());
  }

  @override
  void dispose() {
    openSalesScreen.removeListener(_openSales);
    goTo.removeListener(_goTo);
    _approvalTimer?.cancel();
    super.dispose();
  }

  Timer? _approvalTimer;
  final _seenApprovals = <String>{};

  void _openSales() => _open(Destination.pos);

  void _goTo() {
    final d = goTo.value;
    if (d == null || !mounted) return;
    goTo.value = null;
    Navigator.of(context).popUntil((route) => route.isFirst);
    _open(d);
  }

  /// Tells a manager, wherever they are in the app, that someone is waiting.
  Future<void> _checkApprovals() async {
    if (!mounted || !Destination.approvals.allows(context.read<AuthProvider>().role)) return;
    try {
      final rows = await context.read<ApiClient>().get('/approvals/pending') as List;
      final fresh = [for (final r in rows) if (_seenApprovals.add(r['id'] as String)) r];
      if (!mounted || fresh.isEmpty) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 10),
        content: Text(tr('{0} is asking for approval', [fresh.first['requestedBy']])),
        action: SnackBarAction(label: tr('View'), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ApprovalsScreen()))),
      ));
    } catch (_) {
      // offline: nobody can be asking from here
    }
  }

  void _open(Destination d) => setState(() {
        _selected = d;
        _more = false;
      });

  @override
  Widget build(BuildContext context) {
    final role = context.watch<AuthProvider>().role;
    final sync = context.watch<SyncService>();
    final waiting = sync.pendingCount + sync.failedCount;
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= AppBreakpoints.desktop;

    if (context.watch<LicenseProvider>().locked) return const LicenseScreen(gate: true);
    final business = context.watch<BusinessProvider>().business;
    final allowed = Destination.values.where((d) => d.allows(role) && d.shownIn(business)).toList();
    final start = [Destination.dashboard, Destination.pos, Destination.inventory].firstWhere(allowed.contains);
    final selected = allowed.contains(_selected) ? _selected! : start;

    // Built fresh on each visit, so a list is reloaded when it's opened.
    Widget page(Destination d) => KeyedSubtree(key: ValueKey(d), child: d.screen(_open));

    final Widget body;
    Widget? bottomBar;
    if (desktop) {
      final collapsed = _collapsed ?? width < AppBreakpoints.wide;
      body = SafeArea(
        child: Row(children: [
          AppSidebar(
            business: context.watch<BusinessProvider>().business,
            destinations: allowed,
            selected: selected,
            onSelected: _open,
            collapsed: collapsed,
            onToggle: () => setState(() => _collapsed = !collapsed),
            waiting: waiting,
          ),
          const VerticalDivider(width: 1),
          Expanded(child: page(selected)),
        ]),
      );
    } else {
      final tabs = [
        for (final d in [Destination.dashboard, Destination.pos, Destination.products, Destination.inventory, if (!allowed.contains(Destination.dashboard)) Destination.history, if (!allowed.contains(Destination.pos)) Destination.purchases])
          if (allowed.contains(d)) d,
      ];
      final onMore = _more || !tabs.contains(selected);
      body = _more
          ? MoreScreen(destinations: [for (final d in allowed) if (!tabs.contains(d)) d], open: _open)
          : page(selected);
      bottomBar = DecoratedBox(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
        child: NavigationBar(
          height: 64,
          selectedIndex: onMore ? tabs.length : tabs.indexOf(selected),
          onDestinationSelected: (i) => i == tabs.length ? setState(() => _more = true) : _open(tabs[i]),
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          indicatorColor: AppColors.accentSoft,
          destinations: [
            for (final d in tabs) NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.icon, color: AppColors.accent), label: tr(d.shortLabel)),
            NavigationDestination(icon: Badge(isLabelVisible: waiting > 0, label: Text('$waiting'), child: const Icon(LucideIcons.ellipsis)), label: tr('More')),
          ],
        ),
      );
    }

    return PopScope(
      canPop: !_more && selected == start,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _open(start);
      },
      child: Scaffold(body: body, bottomNavigationBar: bottomBar),
    );
  }
}
