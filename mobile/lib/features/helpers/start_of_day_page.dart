import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/local_database.dart';
import '../../core/offline/sync_service.dart';
import '../../core/printer.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import '../home/destinations.dart';
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';

String get _tz => '${DateTime.now().timeZoneOffset.inMinutes}';

/// What to look at before the shop opens: facts from the server, this device's own checks,
/// and the owner's own lines, ticked off for the day.
class StartOfDayPage extends StatefulWidget {
  const StartOfDayPage({super.key});

  @override
  State<StartOfDayPage> createState() => _StartOfDayPageState();
}

class _StartOfDayPageState extends State<StartOfDayPage> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _printerSet = false;
  Set<String> _ticked = {};

  String get _dayKey {
    final d = DateTime.now();
    return 'checklist:${d.year}-${d.month}-${d.day}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final printer = await PrinterSettings.load();
    final saved = await LocalDatabase.getCache(_dayKey);
    try {
      final json = await context.read<ApiClient>().get('/helpers/start-of-day', query: {'tzOffset': _tz});
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(json);
        _printerSet = printer.address.isNotEmpty;
        _ticked = saved == null ? {} : Set<String>.from(jsonDecode(saved) as List);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'));
    }
  }

  Future<void> _tick(String id, bool on) async {
    setState(() => on ? _ticked.add(id) : _ticked.remove(id));
    await LocalDatabase.setCache(_dayKey, jsonEncode(_ticked.toList()));
  }

  Future<void> _addLine() async {
    final text = TextEditingController();
    var phase = 'OPEN';
    final api = context.read<ApiClient>();
    final done = await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (context, setSheet) => FormSheet(
          title: tr('Add a checklist line'),
          action: tr('Add'),
          onSave: () => api.post('/helpers/checklist', body: {'text': text.text.trim(), 'phase': phase}),
          children: [
            TextFormField(controller: text, maxLength: 120, decoration: InputDecoration(labelText: tr('What to check'), counterText: ''), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
            FilterChips<String>(options: {'OPEN': tr('Opening'), 'CLOSE': tr('Closing')}, selected: phase, onSelected: (v) => setSheet(() => phase = v)),
          ],
        ),
      ),
    );
    text.dispose();
    if (done && mounted) await _load();
  }

  Future<void> _removeLine(String id) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<ApiClient>().delete('/helpers/checklist/$id');
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    }
  }

  void _go(String? where) {
    final place = {'shift': Destination.shift, 'approvals': Destination.approvals, 'inventory': Destination.inventory, 'specialOrders': Destination.specialOrders, 'suppliers': Destination.suppliers}[where];
    if (place == null) return;
    goTo.value = place;
  }

  Widget _line({required bool ok, required String label, required String detail, VoidCallback? onTap, Widget? trailing}) => ListTile(
        leading: Icon(ok ? LucideIcons.circleCheck : LucideIcons.circleAlert, color: ok ? AppColors.success : AppColors.warning),
        title: Text(label),
        subtitle: Text(detail),
        trailing: trailing ?? (onTap == null || ok ? null : const Icon(LucideIcons.chevronRight)),
        onTap: ok ? null : onTap,
      );

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final online = context.watch<ConnectivityProvider>().isOnline;
    final canEdit = ['OWNER', 'ADMIN'].contains(context.watch<AuthProvider>().role);
    final data = _data;

    return Scaffold(
      appBar: AppBar(title: Text(tr('Start of day'))),
      body: _error != null
          ? ErrorState(message: _error!, onRetry: _load)
          : data == null
              ? const LoadingState()
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                    Text(tr('This device'), style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: AppSpace.sm),
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(children: [
                        _line(ok: online, label: tr('Connected'), detail: online ? tr('Sales are sent as they happen') : tr('Offline: sales are kept on this device')),
                        _line(ok: sync.pendingCount + sync.failedCount == 0, label: tr('Nothing waiting to send'), detail: sync.pendingCount + sync.failedCount == 0 ? tr('All synced') : tr('{0} waiting, {1} need a look', [sync.pendingCount, sync.failedCount]), onTap: () => goTo.value = Destination.sync),
                        _line(
                          ok: !ClockCheck.isWrong,
                          label: tr('Clock is right'),
                          detail: ClockCheck.isWrong ? tr('This device is {0} minutes {1} the server. Sales get the wrong time. Fix the date and time in the device settings.', [(ClockCheck.skewSeconds!.abs() / 60).round(), ClockCheck.skewSeconds! > 0 ? tr('ahead of') : tr('behind')]) : tr('Matches the server'),
                        ),
                        _line(ok: _printerSet, label: tr('Receipt printer set up'), detail: _printerSet ? tr('Ready') : tr('Add it in Settings, Printer and data')),
                      ]),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    Text(tr('The shop'), style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: AppSpace.sm),
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(children: [
                        for (final c in data['checks'] as List) _line(ok: c['state'] == 'ok', label: tr('${c['label']}'), detail: '${c['detail']}', onTap: () => _go(c['go'] as String?)),
                      ]),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    Row(children: [
                      Expanded(child: Text(tr('Your own checklist'), style: const TextStyle(fontWeight: FontWeight.w600))),
                      if (canEdit) TextButton.icon(onPressed: _addLine, icon: const Icon(LucideIcons.plus, size: 16), label: Text(tr('Add a line'))),
                    ]),
                    const SizedBox(height: AppSpace.sm),
                    if ((data['custom'] as List).isEmpty)
                      Text(canEdit ? tr('Add lines such as "Switch on the fridge" or "Check the shutters".') : tr('Nothing added yet.'), style: const TextStyle(color: AppColors.muted))
                    else
                      AppCard(
                        padding: EdgeInsets.zero,
                        child: Column(children: [
                          for (final c in data['custom'] as List)
                            CheckboxListTile(
                              value: _ticked.contains(c['id']),
                              onChanged: (v) => _tick(c['id'], v ?? false),
                              title: Text('${c['text']}'),
                              subtitle: Text(c['phase'] == 'OPEN' ? tr('Opening') : tr('Closing')),
                              secondary: canEdit ? IconButton(tooltip: tr('Remove'), icon: const Icon(LucideIcons.trash2, size: 18), onPressed: () => _removeLine(c['id'])) : null,
                              controlAffinity: ListTileControlAffinity.leading,
                            ),
                        ]),
                      ),
                  ]),
                ),
    );
  }
}
