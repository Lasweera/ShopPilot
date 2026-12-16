import '../../core/offline/sync_service.dart';
import 'customer_data.dart';
import '../../core/api/api_exception.dart';
import '../../core/offline/local_database.dart';
import 'package:uuid/uuid.dart';
import 'package:http/http.dart' as http;
import 'dart:io';
import 'dart:async';
import '../auth/auth_provider.dart';
import '../business/business_provider.dart';
import '../home/destinations.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/models/accounts.dart';
import '../widgets/form_sheet.dart';
import '../../core/i18n.dart';

/// Adds a customer, or edits [customer]. Returns the saved one.
Future<Customer?> showCustomerForm(BuildContext context, {Customer? customer}) async {
  Customer? saved;
  await showFormSheet(context, (_) => _CustomerForm(customer: customer, onSaved: (c) => saved = c));
  return saved;
}

class _CustomerForm extends StatefulWidget {
  final Customer? customer;
  final ValueChanged<Customer> onSaved;
  const _CustomerForm({this.customer, required this.onSaved});

  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  final _ref = const Uuid().v4();
  late final _name = TextEditingController(text: widget.customer?.name);
  late final _phone = TextEditingController(text: widget.customer?.phone);
  late final _email = TextEditingController(text: widget.customer?.email);
  late final _note = TextEditingController(text: widget.customer?.note);
  late String? _groupId = widget.customer?.group?['id'] as String?;
  late bool _consent = widget.customer?.receiptConsent ?? false;
  late final _limit = TextEditingController(text: widget.customer?.creditLimit?.toStringAsFixed(2));
  late final _days = TextEditingController(text: widget.customer?.creditDays?.toString());
  List<dynamic> _groups = [];

  @override
  void initState() {
    super.initState();
    context.read<ApiClient>().get('/customer-groups').then((rows) {
      if (mounted) setState(() => _groups = rows as List);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _note, _limit, _days]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _manager => isManager(context.read<AuthProvider>().role);

  /// Groups and credit terms are Advanced options. A customer that already has
  /// them keeps them on show, so nothing is hidden that is in use.
  bool get _extras => (context.read<BusinessProvider>().business?.has('customerCredit') ?? false) || _groupId != null || _limit.text.isNotEmpty || _days.text.isNotEmpty;

  Future<void> _save() async {
    final api = context.read<ApiClient>();
    final email = _email.text.trim();
    final body = {
      'name': _name.text.trim(),
      'phone': _phone.text.trim(),
      'note': _note.text.trim(),
      'receiptConsent': _consent,
      if (_groups.isNotEmpty) 'groupId': _groupId,
      if (email.isNotEmpty) 'email': email,
      if (_manager) 'creditLimit': double.tryParse(_limit.text.trim()),
      if (_manager) 'creditDays': int.tryParse(_days.text.trim()),
    };
    final id = widget.customer?.id;
    if (id != null && LocalDatabase.isLocalId(id)) {
      // Not sent yet, so the waiting copy is simply changed.
      if (!await LocalDatabase.amendOutbox(id, body)) throw ApiException(0, tr('Let this customer sync before editing them.'));
      final changed = Customer(id: id, name: body['name'] as String, phone: body['phone'] as String?, email: body['email'] as String?);
      await changeSavedCustomers(api, id: id, balanceChange: 0, replace: changed);
      widget.onSaved(changed);
      return;
    }
    if (id == null) {
      // The same reference on every try, so a lost reply can't make two of them.
      try {
        final json = await api.post('/customers', body: {...body, 'clientRef': _ref});
        final made = Customer.fromJson(Map<String, dynamic>.from(json));
        await changeSavedCustomers(api, add: made);
        widget.onSaved(made);
        return;
      } catch (e) {
        if (e is ApiException && !e.isRetryable) rethrow;
        if (e is! ApiException && e is! SocketException && e is! TimeoutException && e is! http.ClientException) rethrow;
      }
      // No connection: made here now, with a made-up id, and sent when there is one. A sale can use it straight away.
      final localId = 'local-${DateTime.now().microsecondsSinceEpoch}';
      await LocalDatabase.enqueue(id: localId, type: 'CREATE_CUSTOMER', payload: body);
      final made = Customer(id: localId, name: body['name'] as String, phone: body['phone'] as String?, email: body['email'] as String?);
      await changeSavedCustomers(api, add: made);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Saved on this device. It will be sent when you are online.'))));
      widget.onSaved(made);
      return;
    }
    // Changed now, or kept on this device and sent when there is a connection.
    final json = await context.read<SyncService>().patchOrQueue(tr('Edit customer: {0}', [body['name']]), '/customers/$id', Map<String, dynamic>.from(body));
    if (json != null) {
      widget.onSaved(Customer.fromJson(Map<String, dynamic>.from(json)));
      return;
    }
    final changed = Customer(id: id, name: body['name'] as String, phone: body['phone'] as String?, email: body['email'] as String?);
    await changeSavedCustomers(api, id: id, balanceChange: 0, replace: changed);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Saved on this device. It will be sent when you are online.'))));
    widget.onSaved(changed);
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: widget.customer == null ? tr('New customer') : tr('Edit customer'),
        onSave: _save,
        children: [
          TextFormField(
            controller: _name,
            maxLength: 100,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: tr('Name'), counterText: ''),
            validator: (v) => (v ?? '').trim().isEmpty ? tr('Enter a name') : null,
          ),
          TextFormField(controller: _phone, maxLength: 40, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('Phone (optional)'), counterText: '')),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(labelText: tr('Email (optional)')),
            validator: (v) => (v ?? '').trim().isEmpty || v!.contains('@') ? null : tr('Enter an email address'),
          ),
          TextFormField(controller: _note, maxLength: 500, decoration: InputDecoration(labelText: tr('Note (optional)'), counterText: '')),
          if (_groups.isNotEmpty && _extras)
            DropdownButtonFormField<String?>(
              key: ValueKey(_groups.length),
              isExpanded: true,
              initialValue: _groupId,
              decoration: InputDecoration(labelText: tr('Group')),
              items: [
                DropdownMenuItem(value: null, child: Text(tr('No group'))),
                for (final g in _groups) DropdownMenuItem(value: g['id'] as String, child: Text(g['name'], overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => _groupId = v,
            ),
          if (_manager && _extras) ...[
            TextFormField(
              controller: _limit,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Credit limit (optional)')),
              validator: (v) => (v ?? '').trim().isEmpty || (double.tryParse(v!.trim()) ?? -1) >= 0 ? null : tr('Enter a number'),
            ),
            TextFormField(
              controller: _days,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('Days to pay (optional)')),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return (v ?? '').trim().isEmpty || (n != null && n >= 0 && n <= 365) ? null : tr('Enter days, up to 365');
              },
            ),
          ],
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Agreed to get receipts and statements')), value: _consent, onChanged: (v) => setState(() => _consent = v)),
        ],
      );
}
