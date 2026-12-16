import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import 'staff_provider.dart';

const _bases = {'CASHIER': 'Cashier', 'MANAGER': 'Manager', 'INVENTORY': 'Stock staff', 'ACCOUNTANT': 'Accountant'};

/// Roles the owner makes, such as "Senior cashier": what it is built on, and what it may do without asking.
class RolesScreen extends StatefulWidget {
  const RolesScreen({super.key});

  @override
  State<RolesScreen> createState() => _RolesScreenState();
}

class _RolesScreenState extends State<RolesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<StaffProvider>().loadRoles());
  }

  Future<void> _edit([Map<String, dynamic>? role]) async {
    final provider = context.read<StaffProvider>();
    final name = TextEditingController(text: role?['name'] as String?);
    final percent = TextEditingController(text: '${role?['maxDiscountPercent'] ?? 0}');
    var base = (role?['baseRole'] as String?) ?? 'CASHIER';
    var refund = role?['canRefund'] == true;
    var credit = role?['canSellOnCredit'] == true;
    var custom = role?['canAddCustomItem'] == true;
    var price = role?['canOverridePrice'] == true;
    final done = await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (context, setSheet) => FormSheet(
          title: role == null ? tr('New role') : tr('Edit role'),
          subtitle: tr('Built on a kind of access. For cashier roles, choose what they may do without asking a manager.'),
          onSave: () => provider.saveRole(role?['id'] as String?, {
            'name': name.text.trim(),
            'baseRole': base,
            if (base == 'CASHIER') ...{
              'maxDiscountPercent': int.parse(percent.text.trim().isEmpty ? '0' : percent.text.trim()),
              'canRefund': refund,
              'canSellOnCredit': credit,
              'canAddCustomItem': custom,
              'canOverridePrice': price,
            },
          }),
          children: [
            TextFormField(controller: name, maxLength: 40, decoration: InputDecoration(labelText: tr('Role name'), counterText: ''), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
            FilterChips<String>(options: {for (final e in _bases.entries) e.key: tr(e.value)}, selected: base, onSelected: (v) => setSheet(() => base = v)),
            if (base == 'CASHIER') ...[
              TextFormField(controller: percent, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Biggest discount without asking (%)')), validator: (v) {
                final n = int.tryParse((v ?? '').trim().isEmpty ? '0' : v!.trim());
                return n == null || n < 0 || n > 100 ? tr('0 to 100') : null;
              }),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Can give refunds')), value: refund, onChanged: (v) => setSheet(() => refund = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Can sell on credit')), value: credit, onChanged: (v) => setSheet(() => credit = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Can add a one-off item')), value: custom, onChanged: (v) => setSheet(() => custom = v)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Can change a price')), value: price, onChanged: (v) => setSheet(() => price = v)),
            ] else
              Text(tr('This kind of access has no limits to set: it is as the name says.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          ],
        ),
      ),
    );
    // The sheet is still sliding away, so the fields are left to be cleaned up with it.
    if (done && mounted) await provider.loadRoles();
  }

  Future<void> _remove(Map<String, dynamic> role) async {
    final provider = context.read<StaffProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await provider.removeRole(role['id'] as String);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not remove the role'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final roles = context.watch<StaffProvider>().roles;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Roles'))),
      floatingActionButton: FloatingActionButton.extended(onPressed: _edit, icon: const Icon(LucideIcons.plus), label: Text(tr('New role'))),
      body: roles.isEmpty
          ? Center(child: Padding(padding: const EdgeInsets.all(AppSpace.xl), child: Text(tr('No roles of your own yet. Make one, then give it to a person from the Employees list.'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted))))
          : ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
              for (final r in roles)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.sm),
                  child: AppCard(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      onTap: () => _edit(r),
                      title: Text('${r['name']}'),
                      subtitle: Text([tr(_bases[r['baseRole']] ?? '${r['baseRole']}'), tr('{0} people', [r['people']]), if (r['baseRole'] == 'CASHIER') tr('discount up to {0}%', [r['maxDiscountPercent']])].join(' · ')),
                      trailing: IconButton(tooltip: tr('Remove'), icon: const Icon(LucideIcons.trash2, size: 18), onPressed: () => _remove(r)),
                    ),
                  ),
                ),
            ]),
    );
  }
}
