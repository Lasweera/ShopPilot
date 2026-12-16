import '../auth/auth_provider.dart';
import '../home/destinations.dart';
import '../widgets/import_contacts_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/models/supplier.dart';
import '../widgets/states.dart';
import '../widgets/search_field.dart';
import '../widgets/data_view.dart';
import '../widgets/app_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'suppliers_provider.dart';
import 'supplier_screen.dart';
import '../../core/api/api_client.dart';
import '../../core/models/numbers.dart';
import '../../core/offline/local_database.dart';
import '../widgets/empty_state.dart';
import '../widgets/list_row_card.dart';
import '../../core/api/api_exception.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key});

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  String _query = '';
  /// What is owed, per supplier id. Empty when offline.
  Map<String, double> _owed = {};
  Map<String, double> _overdue = {};

  Future<void> _loadBalances() async {
    try {
      final json = await context.read<ApiClient>().get('/purchasing/balances') as Map;
      if (mounted) setState(() => _owed = {for (final e in json.entries) e.key as String: toNum(e.value)});
      if (!mounted) return;
      final late = await context.read<ApiClient>().get('/purchasing/overdue') as Map;
      if (mounted) setState(() => _overdue = {for (final e in late.entries) e.key as String: toNum(e.value)});
    } catch (_) {
      // the list still works without them
    }
  }

  Future<void> _open(Supplier s) async {
    if (LocalDatabase.isLocalId(s.id)) return;
    final suppliers = context.read<SuppliersProvider>();
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SupplierScreen(id: s.id)));
    if (!mounted) return;
    await suppliers.loadAll().catchError((_) {});
    await _loadBalances();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SuppliersProvider>().loadAll().catchError((_) {});
      _loadBalances();
    });
  }

  void _showAddSheet() {
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final emailController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool submitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('Add Supplier'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 16),
                TextFormField(controller: nameController, decoration: InputDecoration(labelText: tr('Supplier name')), validator: (v) => (v == null || v.isEmpty) ? tr('Required') : null),
                const SizedBox(height: 12),
                TextFormField(controller: phoneController, decoration: InputDecoration(labelText: tr('Phone (optional)')), keyboardType: TextInputType.phone),
                const SizedBox(height: 12),
                TextFormField(controller: emailController, decoration: InputDecoration(labelText: tr('Email (optional)')), keyboardType: TextInputType.emailAddress),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setSheetState(() => submitting = true);
                          try {
                            await context.read<SuppliersProvider>().create(name: nameController.text.trim(), phone: phoneController.text.trim(), email: emailController.text.trim());
                            if (context.mounted) await context.read<SyncService>().refreshCounts();
                            if (mounted) Navigator.of(sheetContext).pop();
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Supplier added'))));
                          } catch (e) {
                            final message = e is ApiException ? e.message : tr('Could not add supplier');
                            if (mounted) ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text(message), backgroundColor: AppColors.danger));
                          } finally {
                            if (mounted) setSheetState(() => submitting = false);
                          }
                        },
                  child: submitting ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(tr('Add Supplier')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = context.watch<SuppliersProvider>();
    final query = _query.trim().toLowerCase();
    final matches = suppliers.suppliers.where((s) => '${s.name} ${s.phone ?? ''} ${s.email ?? ''}'.toLowerCase().contains(query)).toList();

    return Scaffold(
      appBar: AppTopBar(title: tr('Suppliers'), actions: [
        if (isManager(context.watch<AuthProvider>().role))
          IconButton(
            tooltip: tr('Import suppliers'),
            icon: const Icon(LucideIcons.upload),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportContactsScreen.suppliers()));
              if (!context.mounted) return;
              await context.read<SuppliersProvider>().loadAll().catchError((_) {});
              await _loadBalances();
            },
          ),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _showAddSheet, icon: const Icon(LucideIcons.plus), label: Text(tr('Add supplier'))),
      body: suppliers.isLoading && suppliers.suppliers.isEmpty
          ? const LoadingState()
          : suppliers.suppliers.isEmpty
              ? EmptyState(icon: LucideIcons.truck, title: tr('No suppliers yet'), message: tr('Add a supplier before recording purchases from them.'), action: ElevatedButton(onPressed: _showAddSheet, child: Text(tr('Add supplier'))))
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, 0),
                    child: SearchField(hint: tr('Search suppliers'), onChanged: (v) => setState(() => _query = v)),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: suppliers.loadAll,
                      child: AppDataView<Supplier>(
                        items: matches,
                        noMatches: tr('No suppliers match'),
                        onTap: _open,
                        columns: [
                          TableColumn(tr('Supplier'), (s) => Text(s.name), flex: 3),
                          TableColumn(tr('Phone'), (s) => Text(s.phone?.isNotEmpty == true ? s.phone! : '—')),
                          TableColumn(tr('Email'), (s) => Text(s.email?.isNotEmpty == true ? s.email! : '—'), flex: 3),
                          TableColumn(tr('Owed'), (s) => Text((_owed[s.id] ?? 0).toStringAsFixed(2), style: TextStyle(color: _overdue.containsKey(s.id) ? AppColors.danger : null)), numeric: true),
                        ],
                        card: (s) => ListRowCard(
                          onTap: () => _open(s),
                          title: s.name,
                          subtitle: [if (_overdue.containsKey(s.id)) tr('{0} is overdue', [_overdue[s.id]!.toStringAsFixed(2)]), s.phone, s.email].where((v) => v != null && v.isNotEmpty).join(' · '),
                          trailing: (_owed[s.id] ?? 0) == 0 ? null : RowValue(_owed[s.id]!.toStringAsFixed(2)),
                        ),
                      ),
                    ),
                  ),
                ]),
    );
  }
}
