import '../home/destinations.dart';
import '../widgets/import_contacts_screen.dart';
import 'groups_screen.dart';
import '../auth/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../business/business_provider.dart';
import '../../core/api/api_client.dart';
import '../../core/models/accounts.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/data_view.dart';
import '../widgets/empty_state.dart';
import '../widgets/list_row_card.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import 'customer_data.dart';
import 'customer_form.dart';
import 'customer_screen.dart';
import '../../core/i18n.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  List<Customer>? _customers;
  bool _failed = false;
  String _query = '';
  bool _owingOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final c = await loadCustomers(context.read<ApiClient>());
      if (mounted) setState(() => _customers = c);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _add() async {
    if (await showCustomerForm(context) != null) await _load();
  }

  Future<void> _open(Customer c) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CustomerScreen(id: c.id)));
    if (mounted) await _load();
  }

  Widget _owed(Customer c) => c.balance > 0
      ? Text(c.balance.toStringAsFixed(2), style: TextStyle(color: c.overdue > 0 ? AppColors.danger : AppColors.warning, fontWeight: FontWeight.w600, fontFeatures: tabularFigures))
      : c.balance < 0
          ? Text(tr('Credit {0}', [(-c.balance).toStringAsFixed(2)]), style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600, fontFeatures: tabularFigures))
          : const Text('—', style: TextStyle(color: AppColors.muted));

  @override
  Widget build(BuildContext context) {
    final all = _customers;
    final q = _query.toLowerCase();
    final shown = all?.where((c) => (!_owingOnly || c.balance > 0) && '${c.name} ${c.phone ?? ''} ${c.email ?? ''}'.toLowerCase().contains(q)).toList();
    final owed = all?.fold<double>(0, (s, c) => s + (c.balance > 0 ? c.balance : 0)) ?? 0;

    return Scaffold(
      appBar: AppTopBar(title: tr('Customers'), actions: [
        if (isManager(context.watch<AuthProvider>().role))
          IconButton(
            tooltip: tr('Import customers'),
            icon: const Icon(LucideIcons.upload),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportContactsScreen.customers()));
              if (mounted) _load();
            },
          ),
        if (context.watch<AuthProvider>().role != 'CASHIER' && (context.watch<BusinessProvider>().business?.has('customerCredit') ?? false))
          IconButton(tooltip: tr('Customer groups'), icon: const Icon(LucideIcons.usersRound), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GroupsScreen()))),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(LucideIcons.plus), label: Text(tr('Add customer'))),
      body: _failed
          ? ErrorState(message: tr('Customers need a connection. Check it and try again.'), onRetry: _load)
          : all == null
              ? const LoadingState()
              : all.isEmpty
                  ? EmptyState(icon: LucideIcons.contact, title: tr('No customers yet'), message: tr('Add one to keep their purchases and what they owe.'))
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          SearchField(hint: tr('Search name, phone or email'), onChanged: (v) => setState(() => _query = v)),
                          const SizedBox(height: AppSpace.sm),
                          FilterChips<bool>(options: {false: tr('All'), true: tr('Owing {0}', [owed.toStringAsFixed(2)])}, selected: _owingOnly, onSelected: (v) => setState(() => _owingOnly = v)),
                        ]),
                      ),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: _load,
                          child: AppDataView<Customer>(
                            items: shown!,
                            onTap: _open,
                            columns: [
                              TableColumn(tr('Customer'), (c) => Text(c.name), flex: 4),
                              TableColumn(tr('Phone'), (c) => Text(c.phone?.isNotEmpty ?? false ? c.phone! : '—')),
                              TableColumn(tr('Purchases'), (c) => Text('${c.saleCount}'), numeric: true),
                              TableColumn(tr('Owes'), _owed, numeric: true),
                            ],
                            card: (c) => ListRowCard(
                              onTap: () => _open(c),
                              title: c.name,
                              subtitle: [if (c.phone?.isNotEmpty ?? false) c.phone!, tr(c.saleCount == 1 ? '{0} purchase' : '{0} purchases', [c.saleCount])].join(' · '),
                              trailing: c.overdue > 0 ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [_owed(c), Text(tr('Overdue'), style: const TextStyle(color: AppColors.danger, fontSize: 12))]) : _owed(c),
                            ),
                          ),
                        ),
                      ),
                    ]),
    );
  }
}
