import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/form_sheet.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

String groupTerms(Map group) => [
      if (group['wholesale'] == true) tr('Wholesale prices'),
      if ((group['discountPercent'] ?? 0) > 0) tr('{0}% off', [group['discountPercent']]),
    ].join(' · ');

/// Groups of customers who pay differently.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key});

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  List<Map<String, dynamic>>? _groups;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final rows = await context.read<ApiClient>().get('/customer-groups') as List;
      if (mounted) setState(() => _groups = [for (final r in rows) Map<String, dynamic>.from(r)]);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Customer groups need a connection.'));
    }
  }

  Future<void> _edit([Map<String, dynamic>? group]) async {
    final api = context.read<ApiClient>();
    final name = TextEditingController(text: group?['name']);
    final percent = TextEditingController(text: '${group?['discountPercent'] ?? 0}');
    var wholesale = group?['wholesale'] == true;
    final saved = await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (_, setState) => FormSheet(
          title: group == null ? tr('New group') : tr('Edit group'),
          onSave: () {
            final body = {'name': name.text.trim(), 'discountPercent': int.parse(percent.text), 'wholesale': wholesale};
            return group == null ? api.post('/customer-groups', body: body) : api.patch('/customer-groups/${group['id']}', body: body);
          },
          children: [
            TextFormField(controller: name, decoration: InputDecoration(labelText: tr('Group name')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
            TextFormField(
              controller: percent,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('Discount on every item (%)')),
              validator: (v) {
                final n = int.tryParse(v ?? '');
                return n == null || n < 0 || n > 100 ? tr('0 to 100') : null;
              },
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Pays wholesale prices')), value: wholesale, onChanged: (v) => setState(() => wholesale = v)),
          ],
        ),
      ),
    );
    if (saved) _load();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Customer groups'))),
      floatingActionButton: FloatingActionButton.extended(onPressed: _edit, icon: const Icon(LucideIcons.plus), label: Text(tr('New group'))),
      body: _error != null
          ? ErrorState(message: _error!, onRetry: _load)
          : groups == null
              ? const LoadingState()
              : groups.isEmpty
                  ? Center(child: Text(tr('No groups yet'), style: const TextStyle(color: AppColors.muted)))
                  : ListView(children: [
                      for (final g in groups)
                        ListTile(
                          title: Text(g['name']),
                          subtitle: Text(groupTerms(g).isEmpty ? tr('Normal prices') : groupTerms(g)),
                          onTap: () => _edit(g),
                        ),
                    ]),
    );
  }
}
