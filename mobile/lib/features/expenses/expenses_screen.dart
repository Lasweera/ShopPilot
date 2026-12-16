import 'package:flutter/foundation.dart' show kIsWeb;
import '../../core/offline/sync_service.dart';
import '../insights/capture.dart';
import '../../core/models/numbers.dart';
import 'dart:convert';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../business/business_provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/models/accounts.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import '../pos/checkout_dialog.dart' show moneyMethods;
import '../widgets/app_top_bar.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/data_view.dart';
import '../widgets/empty_state.dart';
import '../widgets/form_sheet.dart';
import '../widgets/list_row_card.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

const _categories = ['Rent', 'Utilities', 'Salaries', 'Supplies', 'Transport', 'Other'];
enum _Period { month, last, all }

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<Expense>? _expenses;
  bool _failed = false;
  _Period _period = _Period.month;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final rows = await context.read<ApiClient>().get('/expenses') as List;
      if (mounted) setState(() => _expenses = [for (final r in rows) Expense.fromJson(Map<String, dynamic>.from(r))]);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  bool _inPeriod(Expense e) {
    final now = DateTime.now();
    final month = _period == _Period.last ? DateTime(now.year, now.month - 1) : DateTime(now.year, now.month);
    final d = e.date.toLocal();
    return _period == _Period.all || (d.year == month.year && d.month == month.month);
  }

  Future<void> _add() async {
    if (await showFormSheet(context, (_) => const _ExpenseForm())) await _load();
  }

  Future<void> _delete(Expense e) async {
    final ok = await confirmDestructive(context, title: tr('Delete this expense?'), message: tr('{0} {1} will be removed from reports.', [tr(e.category), e.amount.toStringAsFixed(2)]), action: tr('Delete'));
    if (!ok || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/expenses/${e.id}');
      await _load();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not delete. Check your connection.'))));
    }
  }

  /// Shows the receipt, and offers deleting to those who may.
  Future<void> _openExpense(Expense e) async {
    final role = context.read<AuthProvider>().role;
    final canDelete = role == 'OWNER' || role == 'ADMIN';
    if (!e.hasAttachment) {
      if (canDelete) await _delete(e);
      return;
    }
    final api = context.read<ApiClient>();
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('${tr(e.category)} ${e.amount.toStringAsFixed(2)}'),
        content: SizedBox(
          width: 420,
          height: 420,
          child: FutureBuilder(
            future: api.get('/expenses/${e.id}/attachment'),
            builder: (_, snap) => snap.hasData
                ? InteractiveViewer(child: Image.memory(base64Decode((snap.data as Map)['attachmentBase64']), errorBuilder: (_, __, ___) => Center(child: Text(tr('The picture cannot be shown')))))
                : Center(child: snap.hasError ? Text(tr('Could not load the receipt')) : const CircularProgressIndicator()),
          ),
        ),
        actions: [
          if (canDelete) TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(tr('Delete expense'), style: const TextStyle(color: AppColors.danger))),
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Close'))),
        ],
      ),
    );
    if (remove == true && mounted) await _delete(e);
  }

  @override
  Widget build(BuildContext context) {
    final shown = _expenses?.where(_inPeriod).toList();
    final total = shown?.fold<double>(0, (s, e) => s + e.amount) ?? 0;
    String detail(Expense e) => [if (e.payee?.isNotEmpty ?? false) e.payee!, if (e.note?.isNotEmpty ?? false) e.note!].join(' · ');

    return Scaffold(
      appBar: AppTopBar(title: tr('Expenses')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(LucideIcons.plus), label: Text(tr('Add expense'))),
      body: _failed
          ? ErrorState(message: tr('Expenses need a connection. Check it and try again.'), onRetry: _load)
          : shown == null
              ? const LoadingState()
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      FilterChips<_Period>(options: {_Period.month: tr('This month'), _Period.last: tr('Last month'), _Period.all: tr('All')}, selected: _period, onSelected: (v) => setState(() => _period = v)),
                      const SizedBox(height: AppSpace.md),
                      Text(tr('Total {0}', [total.toStringAsFixed(2)]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: tabularFigures)),
                    ]),
                  ),
                  Expanded(
                    child: shown.isEmpty
                        ? EmptyState(icon: LucideIcons.wallet, title: tr('No expenses'), message: tr('Rent, bills and other costs go here.'))
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: AppDataView<Expense>(
                              items: shown,
                              onTap: _openExpense,
                              columns: [
                                TableColumn(tr('Date'), (e) => Text(shortDate(e.date))),
                                TableColumn(tr('Category'), (e) => Text(tr(e.category))),
                                TableColumn(tr('Details'), (e) => Text(detail(e).isEmpty ? '—' : detail(e)), flex: 4),
                                TableColumn(tr('Paid by'), (e) => Text(tr(moneyMethods[e.paymentMethod] ?? e.paymentMethod))),
                                TableColumn(tr('Amount'), (e) => Text(e.amount.toStringAsFixed(2)), numeric: true),
                              ],
                              card: (e) => ListRowCard(
                                onTap: () => _openExpense(e),
                                title: tr(e.category),
                                subtitle: [shortDate(e.date), tr(moneyMethods[e.paymentMethod] ?? e.paymentMethod), if (detail(e).isNotEmpty) detail(e)].join(' · '),
                                trailing: RowValue(e.amount.toStringAsFixed(2)),
                              ),
                            ),
                          ),
                  ),
                ]),
    );
  }
}

class _ExpenseForm extends StatefulWidget {
  const _ExpenseForm();

  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  final _clientRef = const Uuid().v4();
  final _amount = TextEditingController();
  final _payee = TextEditingController();
  final _note = TextEditingController();
  String _category = _categories.first;
  String _method = 'CASH';
  bool _fromDrawer = false;
  DateTime _date = DateTime.now();
  String? _photo;

  Future<void> _pickPhoto() async {
    final picker = ImagePicker();
    // A phone has a camera; a computer picks a file.
    final source = !kIsWeb && (Platform.isAndroid || Platform.isIOS) ? ImageSource.camera : ImageSource.gallery;
    try {
      final file = await picker.pickImage(source: source, maxWidth: 1400, maxHeight: 1400, imageQuality: 70);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 1400000) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('That picture is too large. Take a smaller one.'))));
        return;
      }
      if (mounted) setState(() => _photo = base64Encode(bytes));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not open the camera or file.'))));
    }
  }

  Future<void> _readPhoto() async {
    final read = await captureDocument(context, 'receipt');
    if (read == null || !mounted) return;
    final d = read.data;
    final date = DateTime.tryParse('${d['date']}');
    final category = _categories.where((c) => c.toLowerCase() == '${d['category']}'.toLowerCase()).firstOrNull;
    setState(() {
      if (d['total'] != null) _amount.text = toNum(d['total']).toStringAsFixed(2);
      if (d['merchant'] != null) _payee.text = '${d['merchant']}';
      if (date != null && !date.isAfter(DateTime.now())) _date = date;
      _category = category ?? 'Other';
      if (read.photo.length < 1800000) _photo = read.photo;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Filled from the picture. Check it before saving.'))));
  }

  @override
  void dispose() {
    for (final c in [_amount, _payee, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (picked != null) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: tr('Add expense'),
        onSave: () => context.read<SyncService>().sendOrQueue(tr('Expense'), '/expenses', {
          'amount': MoneyField.read(_amount),
          'category': _category,
          'payee': _payee.text.trim(),
          'note': _note.text.trim(),
          'paymentMethod': _method,
          'fromDrawer': _method == 'CASH' && _fromDrawer,
          'date': _date.toUtc().toIso8601String(),
          'clientRef': _clientRef,
          if (_photo != null) 'attachmentBase64': _photo,
        }),
        children: [
          if (context.read<BusinessProvider>().business?.aiFeatures ?? false) TextButton.icon(onPressed: _readPhoto, icon: const Icon(LucideIcons.camera, size: 18), label: Text(tr('Fill from a photo of the receipt'))),
          MoneyField(controller: _amount, label: tr('Amount')),
          FilterChips<String>(options: {for (final c in _categories) c: c}, selected: _category, onSelected: (v) => setState(() => _category = v)),
          Text(tr('Paid by'), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          FilterChips<String>(options: moneyMethods, selected: _method, onSelected: (v) => setState(() => _method = v)),
          if (_method == 'CASH')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Taken from the cash drawer')),
              value: _fromDrawer,
              onChanged: (v) => setState(() => _fromDrawer = v),
            ),
          TextFormField(controller: _payee, maxLength: 100, decoration: InputDecoration(labelText: tr('Paid to (optional)'), counterText: '')),
          TextFormField(controller: _note, maxLength: 500, decoration: InputDecoration(labelText: tr('Note (optional)'), counterText: '')),
          OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(LucideIcons.calendar, size: 18), label: Text(shortDate(_date))),
        OutlinedButton.icon(
          onPressed: _pickPhoto,
          icon: Icon(_photo == null ? LucideIcons.paperclip : LucideIcons.check, size: 18),
          label: Text(_photo == null ? tr('Attach receipt') : tr('Receipt attached. Change')),
        ),
      ],
      );
}
