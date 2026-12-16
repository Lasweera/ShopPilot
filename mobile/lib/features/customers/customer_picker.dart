import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/models/accounts.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import 'customer_data.dart';
import 'customer_form.dart';
import '../../core/i18n.dart';

/// Chooses who a sale is for. Null when dismissed.
Future<Customer?> showCustomerPicker(BuildContext context) => showModalBottomSheet<Customer>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card))),
      builder: (_) => const _Picker(),
    );

class _Picker extends StatefulWidget {
  const _Picker();

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  List<Customer>? _customers;
  bool _failed = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    loadCustomers(context.read<ApiClient>()).then((c) {
      if (mounted) setState(() => _customers = c);
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  Future<void> _add() async {
    final added = await showCustomerForm(context);
    if (added != null && mounted) Navigator.of(context).pop(added);
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final shown = _customers?.where((c) => '${c.name} ${c.phone ?? ''}'.toLowerCase().contains(q)).toList();
    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.viewInsetsOf(context).bottom + 8),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SearchField(hint: tr('Search name or phone'), onChanged: (v) => setState(() => _query = v)),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _add, icon: const Icon(LucideIcons.userPlus, size: 18), label: Text(tr('New customer')))),
          Expanded(
            child: _failed
                ? Center(child: Text(tr('Customers need a connection the first time.')))
                : shown == null
                    ? const LoadingState()
                    : ListView(children: [
                        if (shown.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(tr('No customers found'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted))),
                        for (final c in shown)
                          ListTile(
                            title: Text(c.name),
                            subtitle: c.phone?.isNotEmpty ?? false ? Text(c.phone!) : null,
                            trailing: c.balance > 0 ? Text(tr('Owes {0}', [c.balance.toStringAsFixed(2)]), style: const TextStyle(color: AppColors.warning, fontSize: 12)) : null,
                            onTap: () => Navigator.of(context).pop(c),
                          ),
                      ]),
          ),
        ]),
      ),
    );
  }
}
