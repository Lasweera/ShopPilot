import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/csv.dart';
import '../../core/i18n.dart';
import '../../core/theme/app_theme.dart';
import 'template_buttons.dart';

/// Heading shown to the user, and the field it fills.
const _customerColumns = {'Name': 'name', 'Phone': 'phone', 'Email': 'email', 'Note': 'note', 'Credit limit': 'creditLimit', 'Days to pay': 'creditDays'};
const _supplierColumns = {'Name': 'name', 'Phone': 'phone', 'Email': 'email', 'Address': 'address', 'Days to deliver': 'leadDays', 'Days to pay': 'termDays', 'Note': 'note'};

/// Turns pasted rows into what the server imports. Throws [FormatException] with what to fix.
List<Map<String, dynamic>> readContacts(String text, Map<String, String> columns) {
  final table = parseTable(text);
  if (table.length < 2) throw FormatException(tr('Paste a heading row and at least one line.'));
  String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  final keys = [for (final h in table.first) columns.entries.where((c) => norm(c.key) == norm(h)).firstOrNull?.value];
  if (!keys.contains('name')) throw FormatException(tr('The heading row needs Name.'));
  return [
    for (final (n, row) in table.skip(1).indexed)
      () {
        final out = <String, dynamic>{};
        for (var i = 0; i < row.length && i < keys.length; i++) {
          final key = keys[i];
          final cell = row[i].trim();
          if (key == null || cell.isEmpty) continue;
          if (const ['creditLimit', 'creditDays', 'leadDays', 'termDays'].contains(key)) {
            final value = key == 'creditLimit' ? double.tryParse(cell.replaceAll(',', '')) : int.tryParse(cell);
            if (value == null) throw FormatException(tr('Row {0}: "{1}" is not a number.', [n + 2, cell]));
            out[key] = value;
          } else {
            out[key] = cell;
          }
        }
        if (out['name'] == null) throw FormatException(tr('Row {0} needs a name.', [n + 2]));
        return out;
      }(),
  ];
}

class ImportContactsScreen extends StatefulWidget {
  final bool suppliers;
  const ImportContactsScreen.customers({super.key}) : suppliers = false;
  const ImportContactsScreen.suppliers({super.key}) : suppliers = true;

  @override
  State<ImportContactsScreen> createState() => _ImportContactsScreenState();
}

class _ImportContactsScreenState extends State<ImportContactsScreen> {
  final _text = TextEditingController();
  String? _message;
  bool _saving = false;

  Map<String, String> get _columns => widget.suppliers ? _supplierColumns : _customerColumns;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final List<Map<String, dynamic>> rows;
    try {
      rows = readContacts(_text.text, _columns);
    } on FormatException catch (e) {
      setState(() => _message = e.message);
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    String message;
    try {
      final api = context.read<ApiClient>();
      final path = widget.suppliers ? '/suppliers/import' : '/customers/import';
      final result = rows.length > 200 ? await api.inBackground(path, body: {'rows': rows}) : await api.post(path, body: {'rows': rows});
      message = [
        tr('{0} added, {1} updated.', [result['created'], result['updated']]),
        for (final e in result['errors'] as List) tr('Row {0}: {1}', [(e['row'] as int) + 1, e['message']]),
      ].join('\n');
    } catch (e) {
      message = e is ApiException ? e.message : tr('Importing needs a connection.');
    }
    if (mounted) {
      setState(() {
        _saving = false;
        _message = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.suppliers ? tr('Import suppliers') : tr('Import customers'))),
        body: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
          Text(tr('Copy the cells from your spreadsheet, including the heading row, and paste them here.')),
          const SizedBox(height: AppSpace.sm),
          Text(
            widget.suppliers
                ? tr('Columns: {0}. Name is required. A supplier with the same name is updated.', [_columns.keys.join(', ')])
                : tr('Columns: {0}. Name is required. A customer with the same phone, or name without one, is updated.', [_columns.keys.join(', ')]),
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          TemplateButtons(
            label: tr('Template'),
            file: widget.suppliers ? 'suppliers-template' : 'customers-template',
            rows: [
              _columns.keys.toList(),
              widget.suppliers ? ['Lanka Mills', '0112345678', 'sales@example.com', 'Colombo', 3, 30, ''] : ['Nimal Perera', '0771234567', 'nimal@example.com', '', 25000, 30],
            ],
          ),
          const SizedBox(height: AppSpace.md),
          TextField(controller: _text, minLines: 8, maxLines: 16, keyboardType: TextInputType.multiline, decoration: const InputDecoration(hintText: 'Name,Phone\nNimal Perera,0771234567')),
          const SizedBox(height: AppSpace.md),
          if (_message != null) Padding(padding: const EdgeInsets.only(bottom: AppSpace.md), child: Text(_message!)),
          ElevatedButton.icon(onPressed: _saving ? null : _import, icon: const Icon(LucideIcons.upload, size: 18), label: Text(_saving ? tr('Importing…') : tr('Import'))),
        ]),
      );
}
