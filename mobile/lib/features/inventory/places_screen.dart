import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';
import '../../core/models/inventory_batch.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/states.dart';
import 'inventory_provider.dart';

/// Where stock is kept: the shop floor, the back room, a shelf. Putting a batch somewhere changes
/// nothing about how much there is or how it sells.
class PlacesScreen extends StatefulWidget {
  const PlacesScreen({super.key});

  @override
  State<PlacesScreen> createState() => _PlacesScreenState();
}

class _PlacesScreenState extends State<PlacesScreen> {
  List<Map<String, dynamic>>? _places;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final rows = await context.read<ApiClient>().get('/locations') as List;
      if (mounted) setState(() => _places = [for (final r in rows) Map<String, dynamic>.from(r)]);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'));
    }
  }

  Future<void> _add() async {
    final api = context.read<ApiClient>();
    final name = TextEditingController();
    final done = await showFormSheet(
      context,
      (_) => FormSheet(
        title: tr('New place'),
        onSave: () => api.post('/locations', body: {'name': name.text.trim()}),
        children: [TextFormField(controller: name, maxLength: 40, decoration: InputDecoration(labelText: tr('Name, e.g. Back room'), counterText: ''), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null)],
      ),
    );
    if (done && mounted) await _load();
  }

  Future<void> _open(Map<String, dynamic> place) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PlaceScreen(place: place)));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Places'))),
        floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(LucideIcons.plus), label: Text(tr('New place'))),
        body: _error != null
            ? ErrorState(message: _error!, onRetry: _load)
            : _places == null
                ? const LoadingState()
                : _places!.isEmpty
                    ? Center(child: Padding(padding: const EdgeInsets.all(AppSpace.xl), child: Text(tr('Add the places you keep stock, then say where each batch is.'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted))))
                    : ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                        for (final p in _places!)
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpace.sm),
                            child: AppCard(
                              padding: EdgeInsets.zero,
                              child: ListTile(leading: const Icon(LucideIcons.warehouse), title: Text('${p['name']}'), subtitle: Text(tr('{0} batches', [p['batches']])), trailing: const Icon(LucideIcons.chevronRight), onTap: () => _open(p)),
                            ),
                          ),
                      ]),
      );
}

/// One place: tick the batches that are kept there.
class _PlaceScreen extends StatefulWidget {
  final Map<String, dynamic> place;
  const _PlaceScreen({required this.place});

  @override
  State<_PlaceScreen> createState() => _PlaceScreenState();
}

class _PlaceScreenState extends State<_PlaceScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<InventoryProvider>().loadAll());
  }

  Future<void> _set(InventoryBatch b, bool here) async {
    final api = context.read<ApiClient>();
    final inventory = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await api.patch('/inventory/${b.id}/location', body: {'locationId': here ? widget.place['id'] : null});
      await inventory.loadAll();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'))));
    }
  }

  Future<void> _remove() async {
    final api = context.read<ApiClient>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await api.delete('/locations/${widget.place['id']}');
      navigator.pop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not remove the place'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final batches = context.watch<InventoryProvider>().batches.where((b) => b.stock != 0).toList();
    final id = widget.place['id'];
    return Scaffold(
      appBar: AppBar(title: Text('${widget.place['name']}'), actions: [IconButton(tooltip: tr('Remove this place'), icon: const Icon(LucideIcons.trash2, size: 20), onPressed: _remove)]),
      body: ListView(children: [
        Padding(padding: const EdgeInsets.all(AppSpace.lg), child: Text(tr('Tick what is kept here. Stock and selling are not affected.'), style: const TextStyle(color: AppColors.muted))),
        for (final b in batches)
          CheckboxListTile(
            value: b.locationId == id,
            onChanged: (v) => _set(b, v ?? false),
            title: Text(b.itemName),
            subtitle: Text([tr('Batch {0}', [b.batchNumber]), tr('{0} in stock', [fmtQty(b.stock)]), if (b.locationName != null && b.locationId != id) tr('now in {0}', [b.locationName!])].join(' · ')),
            controlAffinity: ListTileControlAffinity.leading,
          ),
      ]),
    );
  }
}
