import '../../core/offline/local_database.dart';
import 'dart:convert';
import 'customer_data.dart';
import '../../core/offline/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/models/accounts.dart';
import '../../core/theme/app_theme.dart';
import '../orders/order_history_provider.dart';
import '../orders/receipt_screen.dart';
import '../pos/checkout_dialog.dart' show moneyMethods;
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import 'customer_form.dart';
import '../../core/i18n.dart';

const _entryLabels = {'SALE': 'Sale', 'RETURN': 'Return', 'PAYMENT': 'Payment'};

/// One customer: what they owe and how it got there.
class CustomerScreen extends StatefulWidget {
  final String id;
  const CustomerScreen({super.key, required this.id});

  @override
  State<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends State<CustomerScreen> {
  Customer? _customer;
  List<StatementEntry> _statement = [];
  bool _failed = false;
  bool _offline = false;
  /// When the history on screen was last fetched, when it comes from the saved copy.
  DateTime? _statementAt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final json = Map<String, dynamic>.from(await context.read<ApiClient>().get('/customers/${widget.id}'));
      if (!mounted) return;
      // Kept, so the history can still be read with no connection.
      LocalDatabase.setCache('statement:${widget.id}', jsonEncode({'at': DateTime.now().toIso8601String(), 'data': json})).catchError((_) {});
      setState(() {
        _offline = false;
        _statementAt = null;
        _customer = Customer.fromJson(json);
        _statement = [for (final e in json['statement'] as List) StatementEntry.fromJson(Map<String, dynamic>.from(e))];
      });
    } catch (_) {
      // No connection: the saved list still gives the balance, and a payment can be kept for later.
      final saved = (await loadCustomers(context.read<ApiClient>()).catchError((_) => <Customer>[])).where((c) => c.id == widget.id).firstOrNull;
      if (!mounted) return;
      // The history as it was the last time this screen had a connection.
      Map<String, dynamic>? old;
      try {
        final raw = await LocalDatabase.getCache('statement:${widget.id}');
        if (raw != null) old = Map<String, dynamic>.from(jsonDecode(raw));
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        if (old != null && saved != null) {
          final data = Map<String, dynamic>.from(old['data']);
          _offline = true;
          _customer = saved;
          _statement = [for (final e in data['statement'] as List) StatementEntry.fromJson(Map<String, dynamic>.from(e))];
          _statementAt = DateTime.tryParse('${old['at']}');
        } else if (saved == null) {
          _failed = true;
        } else {
          _offline = true;
          _customer = saved;
          _statement = [];
          _statementAt = null;
        }
      });
    }
  }

  Future<void> _pay() async {
    if (await showFormSheet(context, (_) => _Payment(customer: _customer!))) await _load();
  }

  Future<void> _edit() async {
    if (await showCustomerForm(context, customer: _customer) != null) await _load();
  }

  Future<void> _receipt(String orderId) async {
    try {
      final sale = await context.read<OrderHistoryProvider>().loadReceipt(orderId);
      if (mounted) await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(sale: sale)));
      if (mounted) await _load();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not load receipt'))));
    }
  }

  Future<void> _copy() async {
    final c = _customer!;
    final text = [
      tr('Statement for {0}', [c.name]),
      for (final e in _statement.reversed)
        tr('{0}  {1} {2}  balance {3}', [shortDate(e.date), tr(_entryLabels[e.type] ?? e.type), e.amount.toStringAsFixed(2), e.balance.toStringAsFixed(2)]),
      c.balance < 0 ? '${tr('Store credit')} ${(-c.balance).toStringAsFixed(2)}' : tr('Amount owed {0}', [c.balance.toStringAsFixed(2)]),
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Statement copied'))));
  }

  @override
  Widget build(BuildContext context) {
    final c = _customer;
    return Scaffold(
      appBar: AppBar(
        title: Text(c?.name ?? tr('Customer')),
        actions: [
          if (c != null) ...[
            IconButton(tooltip: tr('Copy statement'), onPressed: _copy, icon: const Icon(LucideIcons.copy, size: 20)),
            IconButton(tooltip: tr('Edit customer'), onPressed: _edit, icon: const Icon(LucideIcons.pencil, size: 20)),
          ],
        ],
      ),
      body: _failed
          ? ErrorState(message: tr('This needs a connection. Check it and try again.'), onRetry: _load)
          : c == null
              ? const LoadingState()
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                      AppCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text(c.balance < 0 ? tr('Store credit') : tr('Amount owed'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                          Text(c.balance.abs().toStringAsFixed(2), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, fontFeatures: tabularFigures)),
                          if ([c.phone, c.email, c.note].any((v) => v?.isNotEmpty ?? false))
                            Text([c.phone, c.email, c.note].where((v) => v?.isNotEmpty ?? false).join(' · '), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                          if (c.overdue > 0) Text(tr('{0} is overdue', [c.overdue.toStringAsFixed(2)]), style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
                          if (c.balance > 0 && c.dueDate != null) Text(tr('Oldest unpaid sale due {0}', [shortDate(c.dueDate!)]), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                          if (c.creditLimit != null) Text(tr('Credit limit {0}', [c.creditLimit!.toStringAsFixed(2)]), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                          if (c.balance > 0) ...[const SizedBox(height: AppSpace.md), ElevatedButton(onPressed: _pay, child: Text(tr('Take payment')))],
                        ]),
                      ),
                      const SizedBox(height: AppSpace.xl),
                      Text(tr('History'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: AppSpace.sm),
                      if (_offline && _statementAt != null)
                        Padding(padding: const EdgeInsets.only(bottom: AppSpace.sm), child: Text(tr('Offline: history as of {0}. Payments you take now are sent when you are online.', [shortDateTime(_statementAt!)]), style: const TextStyle(color: AppColors.warning, fontSize: 12)))
                      else if (_offline)
                        Text(tr('The history needs a connection the first time. You can still take a payment: it is sent when you are online.'), style: const TextStyle(color: AppColors.muted)),
                      if (_offline && _statementAt == null)
                        const SizedBox.shrink()
                      else if (_statement.isEmpty)
                        Text(tr('No purchases yet'), style: const TextStyle(color: AppColors.muted))
                      else
                        AppCard(
                          padding: EdgeInsets.zero,
                          child: Column(children: [
                            for (final (i, e) in _statement.indexed) ...[
                              if (i > 0) const Divider(height: 1),
                              ListTile(
                                onTap: e.orderId == null ? null : () => _receipt(e.orderId!),
                                title: Text('${tr(_entryLabels[e.type] ?? e.type)} ${e.amount.toStringAsFixed(2)}'),
                                subtitle: Text(shortDateTime(e.date)),
                                trailing: e.change == 0
                                    ? Text(tr('Paid'), style: const TextStyle(color: AppColors.muted, fontSize: 12))
                                    : Text(
                                        '${e.change > 0 ? '+' : ''}${e.change.toStringAsFixed(2)}',
                                        style: TextStyle(fontWeight: FontWeight.w600, color: e.change > 0 ? AppColors.warning : AppColors.success, fontFeatures: tabularFigures),
                                      ),
                              ),
                            ],
                          ]),
                        ),
                    ]),
                  ),
                ),
    );
  }
}

class _Payment extends StatefulWidget {
  final Customer customer;
  const _Payment({required this.customer});

  @override
  State<_Payment> createState() => _PaymentState();
}

class _PaymentState extends State<_Payment> {
  final _clientRef = const Uuid().v4();
  late final _amount = TextEditingController(text: widget.customer.balance.toStringAsFixed(2));
  String _method = 'CASH';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: tr('Take payment'),
        subtitle: tr('{0} owes {1}', [widget.customer.name, widget.customer.balance.toStringAsFixed(2)]),
        action: tr('Record payment'),
        onSave: () async {
          final api = context.read<ApiClient>();
          final amount = MoneyField.read(_amount);
          final sent = await context.read<SyncService>().sendOrQueue(tr('Customer payment'), '/customers/${widget.customer.id}/payments', {'amount': amount, 'method': _method, 'clientRef': _clientRef});
          // Either way the saved list shows the new balance at once.
          await changeSavedCustomers(api, id: widget.customer.id, balanceChange: -amount);
          if (!sent && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Saved on this device. It will be sent when you are online.'))));
        },
        children: [
          MoneyField(controller: _amount, label: tr('Amount'), max: widget.customer.balance),
          FilterChips<String>(options: moneyMethods, selected: _method, onSelected: (v) => setState(() => _method = v)),
        ],
      );
}
