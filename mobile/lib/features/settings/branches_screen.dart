import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/form_sheet.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

class BranchesScreen extends StatefulWidget {
  const BranchesScreen({super.key});

  @override
  State<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends State<BranchesScreen> {
  List<Map>? _branches;
  List<Map> _devices = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = context.read<ApiClient>();
      final branches = await api.get('/branches') as Map;
      final devices = await api.get('/devices') as List;
      if (!mounted) return;
      setState(() {
        _branches = (branches['branches'] as List).cast<Map>();
        _devices = devices.cast<Map>();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Connect to the internet and try again.'));
    }
  }

  Future<void> _editBranch([Map? branch]) async {
    final api = context.read<ApiClient>();
    final name = TextEditingController(text: branch?['name'] as String? ?? '');
    final address = TextEditingController(text: branch?['address'] as String? ?? '');
    final cost = TextEditingController(text: branch?['transferCost'] == null ? '' : '${branch!['transferCost']}');
    final saved = await showFormSheet(
      context,
      (_) => FormSheet(
        title: branch == null ? tr('Add branch') : tr('Edit branch'),
        action: tr('Save'),
        onSave: () {
          final body = {'name': name.text.trim(), 'address': address.text.trim(), 'transferCost': double.tryParse(cost.text.trim()) ?? 0};
          return branch == null ? api.post('/branches', body: body) : api.patch('/branches/${branch['id']}', body: body);
        },
        children: [
          TextFormField(controller: name, decoration: InputDecoration(labelText: tr('Name')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
          TextFormField(controller: address, decoration: InputDecoration(labelText: tr('Address (optional)'))),
          TextFormField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Cost of one delivery trip (optional)')), validator: (v) => (v ?? '').trim().isEmpty || (double.tryParse(v!.trim()) ?? -1) >= 0 ? null : tr('A number')),
        ],
      ),
    );
    if (saved) await _load();
  }

  Future<void> _editDevice(Map device) async {
    final api = context.read<ApiClient>();
    final name = TextEditingController(text: device['name'] as String);
    var branch = device['branchId'] as String;
    var blocked = device['revokedAt'] != null;
    final saved = await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (_, setState) => FormSheet(
          title: tr('Device'),
          action: tr('Save'),
          onSave: () => api.patch('/devices/${device['id']}', body: {'name': name.text.trim(), 'branchId': branch, 'blocked': blocked}),
          children: [
            TextFormField(controller: name, decoration: InputDecoration(labelText: tr('Name')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
            DropdownButtonFormField<String>(
              initialValue: branch,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Works at')),
              items: [for (final b in _branches!) DropdownMenuItem(value: b['id'] as String, child: Text(b['name'] as String))],
              onChanged: (v) => branch = v!,
            ),
            if (device['current'] != true)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Blocked')),
                subtitle: Text(tr('Signs this device out and keeps it out')),
                value: blocked,
                onChanged: (v) => setState(() => blocked = v),
              ),
          ],
        ),
      ),
    );
    if (saved) await _load();
  }

  String _branchName(String id) => _branches!.firstWhere((b) => b['id'] == id, orElse: () => _branches!.first)['name'] as String;

  String _seen(String iso) {
    final d = DateTime.parse(iso).toLocal();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Branches and devices'))),
        body: _error != null
            ? ErrorState(message: _error!, onRetry: _load)
            : _branches == null
                ? const LoadingState()
                : ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                    Row(children: [
                      Expanded(child: Text(tr('Branches'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
                      TextButton.icon(onPressed: _editBranch, icon: const Icon(LucideIcons.plus, size: 18), label: Text(tr('Add'))),
                    ]),
                    for (final b in _branches!)
                      ListTile(
                        leading: const Icon(LucideIcons.store),
                        title: Text(b['name'] as String),
                        subtitle: (b['address'] as String?)?.isNotEmpty ?? false ? Text(b['address'] as String) : null,
                        onTap: b['id'] == '' ? null : () => _editBranch(b),
                      ),
                    const SizedBox(height: AppSpace.lg),
                    Text(tr('Devices'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    Text(tr('Every phone or computer that has signed in. A change of branch applies to what it does from then on.'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                    for (final d in _devices)
                      ListTile(
                        leading: Icon(d['revokedAt'] != null ? LucideIcons.ban : LucideIcons.smartphone, color: d['revokedAt'] != null ? AppColors.danger : null),
                        title: Text('${d['name']}${d['current'] == true ? ' (this one)' : ''}'),
                        subtitle: Text([
                          if (d['revokedAt'] != null) tr('Blocked'),
                          _branchName(d['branchId'] as String),
                          if (d['lastUser'] != null) d['lastUser'] as String,
                          tr('last used {0}', [_seen(d['lastSeenAt'] as String)]),
                        ].join(' · ')),
                        onTap: () => _editDevice(d),
                      ),
                  ]),
      );
}
