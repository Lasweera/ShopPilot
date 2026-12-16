import '../pos/pos_dialogs.dart' show askText;
import '../widgets/last_time.dart';
import '../../core/offline/local_database.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_config.dart';
import '../../core/api/api_exception.dart';
import '../../core/csv.dart';
import '../../core/printer.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import '../widgets/search_field.dart';
import '../widgets/confirm_dialog.dart';
import '../business/business_provider.dart';
import '../../core/pick_file.dart';
import '../../core/i18n.dart';

/// The server takes up to 60 MB.
const _largestBackup = 60000000;

/// The receipt printer for this device; for the owner, also a full data copy
/// and keys for other programs.
class ConnectionsScreen extends StatefulWidget {
  const ConnectionsScreen({super.key});

  @override
  State<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends State<ConnectionsScreen> {
  final _address = TextEditingController();
  var _kind = PrinterKind.network;
  String _id = '';
  String _name = '';
  List<FoundPrinter>? _found; // null while looking
  var _columns = 32;
  var _drawer = false;
  List<Map> _keys = [];
  bool _exporting = false;
  bool _restoring = false;

  bool get _owner => context.read<AuthProvider>().role == 'OWNER';

  @override
  void initState() {
    super.initState();
    PrinterSettings.load().then((p) {
      if (!mounted) return;
      final kind = PrinterKind.available.contains(p.kind) ? p.kind : PrinterKind.network;
      setState(() {
        _kind = kind;
        if (kind == PrinterKind.network) {
          _address.text = p.address;
        } else {
          _id = p.address;
          _name = p.name;
        }
        _columns = p.columns;
        _drawer = p.openDrawer;
      });
      if (kind != PrinterKind.network) _look();
    }).catchError((_) {});
    if (_owner) _loadKeys();
  }

  void _say(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadKeys() async {
    try {
      final keys = await context.read<ApiClient>().get('/api-keys') as List;
      if (mounted) setState(() => _keys = keys.cast<Map>());
    } catch (_) {
      // offline: the list stays empty
    }
  }

  Future<void> _look() async {
    final kind = _kind;
    setState(() => _found = null);
    var found = <FoundPrinter>[];
    try {
      found = await findPrinters(kind);
    } catch (e) {
      _say(printerError(e));
    }
    if (mounted && kind == _kind) setState(() => _found = found);
  }

  void _pickKind(PrinterKind kind) {
    setState(() {
      _kind = kind;
      _id = '';
      _name = '';
    });
    if (kind != PrinterKind.network) _look();
  }

  Future<void> _savePrinter({bool test = false}) async {
    final network = _kind == PrinterKind.network;
    if (!network && _id.isEmpty) return _say(tr('Choose a printer first'));
    final settings = PrinterSettings(kind: _kind, address: network ? _address.text : _id, name: _name, columns: _columns, openDrawer: _drawer);
    try {
      await settings.save();
      if (!test) return _say(tr('Saved'));
      await sendToPrinter(settings, escpos('ShopPilot test print\n${'-' * _columns}\nThe printer works.', columns: _columns, drawer: _drawer));
      _say(tr('Sent to the printer'));
    } catch (e) {
      _say(printerError(e));
    }
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      // The file is locked with a passphrase the owner chooses, so a lost or shared copy reveals nothing.
      final passphrase = await askText(context,
          title: tr('Choose a passphrase for this backup'),
          label: tr('Passphrase (8 or more characters)'),
          check: (v) => v.length >= 8 ? null : tr('Use at least 8 characters'));
      if (passphrase == null || !mounted) return;
      final data = await context.read<ApiClient>().post('/business/export-encrypted', body: {'passphrase': passphrase});
      final path = await saveToDownloads('shoppilot-backup-locked', 'json', utf8.encode(jsonEncode(data)));
      if (path != null) await LocalDatabase.setCache('lastBackup', DateTime.now().toIso8601String());
      _say(path == null ? tr('This device would not let the file be saved. Do it on a computer.') : tr('Saved to {0}', [path]));
    } catch (e) {
      _say(e is ApiException ? e.message : tr('Exporting needs a connection.'));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _restore() async {
    final api = context.read<ApiClient>();
    final business = context.read<BusinessProvider>();
    final Uint8List? bytes;
    try {
      bytes = await pickFile(label: tr('Backup'), extension: 'json', mimeType: 'application/json', maxBytes: _largestBackup);
    } catch (_) {
      return _say(tr('Could not open the file.'));
    }
    if (bytes == null || !mounted) return;
    if (bytes.length > _largestBackup) return _say(tr('That file is too large to restore from the app.'));
    final sure = await confirmDestructive(
      context,
      title: tr('Restore this backup?'),
      message: tr('Its products, sales, customers and settings are put into this shop. This only works while the shop is empty.'),
      action: tr('Restore'),
    );
    if (!sure || !mounted) return;
    setState(() => _restoring = true);
    try {
      var text = utf8.decode(bytes);
      // A locked backup needs its passphrase, which travels with it only to be opened here.
      if (text.contains('shoppilot-backup-encrypted-v1')) {
        final passphrase = await askText(context, title: tr('This backup is locked'), label: tr('Passphrase'));
        if (passphrase == null || !mounted) {
          setState(() => _restoring = false);
          return;
        }
        text = jsonEncode({...jsonDecode(text) as Map, 'passphrase': passphrase});
      }
      final done = await api.upload('/business/restore', text) as Map;
      await business.load().catchError((_) {});
      if (!mounted) return;
      final staff = (done['staff'] as List).cast<Map>();
      final list = staff.map((s) => '${s['name']}: ${s['email']}  ${s['password']}').join('\n');
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: Text(tr('Restored')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('{0} products, {1} sales and {2} customers are back.', [done['products'], done['sales'], done['customers']])),
              if (staff.isNotEmpty) ...[
                const SizedBox(height: AppSpace.md),
                Text(tr('Staff have new passwords, shown only now. Copy them and hand each person theirs.')),
                const SizedBox(height: AppSpace.sm),
                SelectableText(list),
              ],
            ]),
          ),
          actions: [
            if (staff.isNotEmpty) TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: list)), child: Text(tr('Copy'))),
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Done'))),
          ],
        ),
      );
    } catch (e) {
      _say(e is ApiException ? e.message : tr('Restoring needs a connection. Nothing may have changed; check before trying again.'));
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _newKey() async {
    final name = TextEditingController();
    final chosen = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('New key')),
        content: TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: tr('What will use it?'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, name.text.trim()), child: Text(tr('Create'))),
        ],
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    try {
      final made = await context.read<ApiClient>().post('/api-keys', body: {'name': chosen}) as Map;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: Text(tr('Copy this key now')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('It will not be shown again. Send it in the X-Api-Key header.')),
            const SizedBox(height: AppSpace.md),
            SelectableText(made['key'] as String, style: const TextStyle(fontFamily: 'monospace')),
          ]),
          actions: [
            TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: made['key'] as String)), child: Text(tr('Copy'))),
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Done'))),
          ],
        ),
      );
      await _loadKeys();
    } catch (e) {
      _say(e is ApiException ? e.message : tr('Creating a key needs a connection.'));
    }
  }

  Future<void> _revoke(Map key) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Turn off "{0}"?', [key['name']])),
        content: Text(tr('Anything using this key stops working.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Keep'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Turn off'), style: const TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/api-keys/${key['id']}');
      await _loadKeys();
    } catch (e) {
      _say(e is ApiException ? e.message : tr('Could not turn it off'));
    }
  }

  @override
  Widget build(BuildContext context) {
    const heading = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);
    const note = TextStyle(color: AppColors.muted, fontSize: 13);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Printer and data'))),
      body: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
        Text(tr('Receipt printer'), style: heading),
        Text(tr('An ESC/POS receipt printer, which most are.'), style: note),
        const SizedBox(height: AppSpace.md),
        if (PrinterKind.available.length > 1) ...[
          FilterChips<PrinterKind>(options: {for (final k in PrinterKind.available) k: tr(k.label)}, selected: _kind, onSelected: _pickKind),
          const SizedBox(height: AppSpace.sm),
        ],
        if (_kind == PrinterKind.network)
          TextField(controller: _address, decoration: InputDecoration(labelText: tr('Printer address'), hintText: '192.168.1.50'))
        else ...[
          Text(
            switch (_kind) {
              PrinterKind.bluetooth => tr('Pair the printer in the phone\'s Bluetooth settings first.'),
              PrinterKind.usb => tr('Connect the printer with a USB (OTG) cable and switch it on.'),
              _ => tr('Choose the receipt printer set up in Windows.'),
            },
            style: note,
          ),
          if (_found == null)
            const Padding(padding: EdgeInsets.all(AppSpace.md), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (_found!.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: AppSpace.sm), child: Text(tr('No printer found.'))),
            for (final p in _found!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(p.id == _id ? LucideIcons.circleCheck : LucideIcons.circle, color: p.id == _id ? AppColors.accent : AppColors.muted),
                title: Text(p.name),
                onTap: () => setState(() {
                  _id = p.id;
                  _name = p.name;
                }),
              ),
            if (_name.isNotEmpty && !_found!.any((p) => p.id == _id)) Text(tr('Saved printer "{0}" is not there now.', [_name]), style: note),
          ],
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _look, icon: const Icon(LucideIcons.refreshCw, size: 18), label: Text(tr('Search again')))),
        ],
        const SizedBox(height: AppSpace.sm),
        FilterChips<int>(options: {32: tr('58 mm paper'), 48: tr('80 mm paper')}, selected: _columns, onSelected: (v) => setState(() => _columns = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Open the cash drawer')), subtitle: Text(tr('When a cash receipt is printed')), value: _drawer, onChanged: (v) => setState(() => _drawer = v)),
        Wrap(spacing: AppSpace.sm, children: [
          ElevatedButton(onPressed: _savePrinter, child: Text(tr('Save'))),
          OutlinedButton(onPressed: () => _savePrinter(test: true), child: Text(tr('Test print'))),
        ]),
        if (_owner) ...[
          const Divider(height: AppSpace.xxl),
          Text(tr('Your data'), style: heading),
          Text(tr('A file with everything the shop has recorded, locked with a passphrase you choose. Keep the passphrase safe: without it the file cannot be opened, by anyone.'), style: note),
          const SizedBox(height: AppSpace.sm),
          Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: _exporting ? null : _export, child: Text(_exporting ? tr('Preparing…') : tr('Download a copy')))),
          LastTime(key: ValueKey(_exporting), cacheKey: 'lastBackup', label: 'Last copy from this device: {0}', never: 'No copy has been saved from this device'),
          if (canPickFile) ...[
            const SizedBox(height: AppSpace.md),
            Text(tr('Lost the shop’s data? Register a new shop, then put a downloaded copy back into it.'), style: note),
            const SizedBox(height: AppSpace.sm),
            Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: _restoring ? null : _restore, child: Text(_restoring ? tr('Restoring…') : tr('Restore from a copy')))),
          ],
          const Divider(height: AppSpace.xxl),
          Text(tr('Other programs'), style: heading),
          Text(tr('Keys let another system read products, stock and sales from {0}/external/v1. They cannot change anything.', [ApiConfig.baseUrl]), style: note),
          for (final k in _keys)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(k['name'] as String),
              subtitle: Text('${k['prefix']}…  ${k['lastUsedAt'] == null ? 'never used' : tr('last used {0}', [(k['lastUsedAt'] as String).substring(0, 10)])}'),
              trailing: TextButton(onPressed: () => _revoke(k), child: Text(tr('Turn off'))),
            ),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _newKey, child: Text(tr('New key')))),
        ],
      ]),
    );
  }
}
