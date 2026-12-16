import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';
import '../../core/models/numbers.dart';
import '../../core/models/special_order.dart';
import '../../core/theme/app_theme.dart';
import '../approvals/ask_manager.dart';
import '../pos/checkout_dialog.dart' show moneyMethods;
import '../widgets/app_card.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/empty_state.dart';
import '../widgets/form_sheet.dart';
import '../widgets/list_row_card.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../widgets/status_pill.dart';
import 'special_order_form.dart';

const _statusNames = {'OPEN': 'Taken', 'ORDERED': 'On order', 'READY': 'Ready for pickup', 'COLLECTED': 'Collected', 'CANCELLED': 'Cancelled'};

StatusPill _pill(String status) => StatusPill(
      label: tr(_statusNames[status] ?? status),
      color: switch (status) { 'READY' || 'COLLECTED' => AppColors.success, 'CANCELLED' => AppColors.danger, 'OPEN' => AppColors.muted, _ => AppColors.warning },
    );

/// What customers are waiting for, and what they have paid towards it.
class SpecialOrdersScreen extends StatefulWidget {
  const SpecialOrdersScreen({super.key});

  @override
  State<SpecialOrdersScreen> createState() => _SpecialOrdersScreenState();
}

class _SpecialOrdersScreenState extends State<SpecialOrdersScreen> {
  List<SpecialOrder>? _orders;
  String? _error;
  String _query = '';
  bool _active = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final rows = await context.read<ApiClient>().get('/special-orders') as List;
      if (mounted) setState(() => _orders = [for (final r in rows) SpecialOrder.fromJson(Map<String, dynamic>.from(r))]);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'));
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final shown = _orders?.where((o) => o.active == _active && '${o.number} ${o.customerName} ${o.customerPhone ?? ''} ${o.lines.map((l) => l.name).join(' ')}'.toLowerCase().contains(q)).toList();

    return Scaffold(
      appBar: AppTopBar(title: tr('Special orders')),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _open(const SpecialOrderForm()), icon: const Icon(LucideIcons.plus), label: Text(tr('New order'))),
      body: _error != null
          ? ErrorState(message: _error!, onRetry: _load)
          : shown == null
              ? const LoadingState()
              : _orders!.isEmpty
                  ? EmptyState(icon: LucideIcons.packageCheck, title: tr('No special orders yet'), message: tr('Take one when a customer wants something you have to get or keep for them.'))
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 96), children: [
                            SearchField(hint: tr('Search name, phone or product'), onChanged: (v) => setState(() => _query = v)),
                            const SizedBox(height: AppSpace.sm),
                            FilterChips<bool>(options: {true: tr('Waiting'), false: tr('Finished')}, selected: _active, onSelected: (v) => setState(() => _active = v)),
                            const SizedBox(height: AppSpace.md),
                            for (final o in shown)
                              Padding(
                                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                                child: ListRowCard(
                                  onTap: () => _open(SpecialOrderScreen(order: o)),
                                  title: '#${o.number} · ${o.customerName}',
                                  subtitle: [o.lines.map((l) => '${fmtQty(l.quantity)} x ${l.name}').join(', '), if (o.expectedAt != null) tr('due {0}', [shortDate(o.expectedAt!)])].join(' · '),
                                  trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                                    _pill(o.status),
                                    if (o.due > 0) Text(tr('{0} to pay', [o.due.toStringAsFixed(2)]), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                                  ]),
                                ),
                              ),
                          ]),
                        ),
                      ),
                    ),
    );
  }
}

class SpecialOrderScreen extends StatefulWidget {
  final SpecialOrder order;
  const SpecialOrderScreen({super.key, required this.order});

  @override
  State<SpecialOrderScreen> createState() => _SpecialOrderScreenState();
}

class _SpecialOrderScreenState extends State<SpecialOrderScreen> {
  late SpecialOrder _order = widget.order;
  bool _busy = false;

  Future<void> _post(String action, Map<String, dynamic> body) async {
    final api = context.read<ApiClient>();
    final json = await withApproval(context, (ids) => api.post('/special-orders/${_order.id}/$action', body: {...body, if (ids.isNotEmpty) 'approvalIds': ids}));
    if (json != null && mounted) setState(() => _order = SpecialOrder.fromJson(Map<String, dynamic>.from(json)));
  }

  Future<void> _setStatus(String status) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await _post('status', {'status': status});
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Money in (a deposit or the balance) or back out (cancelling).
  Future<void> _money(_Kind kind) => showFormSheet(context, (_) => _MoneySheet(order: _order, kind: kind, send: _post));

  String get _message => tr('{0}, your order #{1} is ready to collect. To pay: {2}', [_order.customerName, _order.number, _order.due.toStringAsFixed(2)]);

  @override
  Widget build(BuildContext context) {
    final o = _order;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Order {0}', [o.number])), actions: [
        if (o.status == 'READY')
          IconButton(
            tooltip: tr('Copy ready message'),
            icon: const Icon(LucideIcons.copy, size: 20),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await Clipboard.setData(ClipboardData(text: _message));
              messenger.showSnackBar(SnackBar(content: Text(tr('Message copied. Paste it to your customer.'))));
            },
          ),
      ]),
      bottomNavigationBar: !o.active
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: ElevatedButton(onPressed: () => _money(_Kind.collect), child: Text(o.due > 0 ? tr('Collect and take {0}', [o.due.toStringAsFixed(2)]) : tr('Hand over'))),
              ),
            ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
            Row(children: [Expanded(child: Text(o.customerName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))), _pill(o.status)]),
            Text([o.customerPhone, if (o.expectedAt != null) tr('due {0}', [shortDate(o.expectedAt!)]), o.note].where((v) => v != null && v.isNotEmpty).join(' · '), style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: AppSpace.lg),
            AppCard(
              child: Column(children: [
                for (final l in o.lines) _row('${fmtQty(l.quantity)} x ${l.name}', l.quantity * l.unitPrice),
                const Divider(),
                _row(tr('Total'), o.total),
                _row(tr('Deposit paid'), o.deposit),
                if (o.active) _row(tr('Still to pay'), o.due),
              ]),
            ),
            if (o.active) ...[
              const SizedBox(height: AppSpace.lg),
              FilterChips<String>(options: {for (final s in ['OPEN', 'ORDERED', 'READY']) s: tr(_statusNames[s]!)}, selected: o.status, onSelected: _setStatus),
              const SizedBox(height: AppSpace.lg),
              if (o.due > 0) OutlinedButton(onPressed: () => _money(_Kind.deposit), child: Text(tr('Take a deposit'))),
              TextButton(onPressed: () => _money(_Kind.cancel), child: Text(tr('Cancel order'), style: const TextStyle(color: AppColors.danger))),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _row(String label, double value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(value.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
        ]),
      );
}

enum _Kind { deposit, collect, cancel }

class _MoneySheet extends StatefulWidget {
  final SpecialOrder order;
  final _Kind kind;
  final Future<void> Function(String action, Map<String, dynamic> body) send;
  const _MoneySheet({required this.order, required this.kind, required this.send});

  @override
  State<_MoneySheet> createState() => _MoneySheetState();
}

class _MoneySheetState extends State<_MoneySheet> {
  final _clientRef = const Uuid().v4();
  final _amount = TextEditingController();
  String _method = 'CASH';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final (title, subtitle, action) = switch (widget.kind) {
      _Kind.deposit => (tr('Take a deposit'), tr('{0} to pay', [o.due.toStringAsFixed(2)]), tr('Record payment')),
      _Kind.collect => (tr('Hand over order {0}', [o.number]), o.due > 0 ? tr('Take {0} now. This records the sale and takes the goods out of stock.', [o.due.toStringAsFixed(2)]) : tr('This records the sale and takes the goods out of stock.'), tr('Complete sale')),
      _Kind.cancel => (tr('Cancel order {0}?', [o.number]), o.deposit > 0 ? tr('Give back the deposit of {0}.', [o.deposit.toStringAsFixed(2)]) : tr('No money has been taken.'), tr('Cancel order')),
    };
    final moves = widget.kind == _Kind.deposit || (widget.kind == _Kind.collect ? o.due > 0 : o.deposit > 0);

    return FormSheet(
      title: title,
      subtitle: subtitle,
      action: action,
      onSave: () => switch (widget.kind) {
        _Kind.deposit => widget.send('deposit', {'amount': MoneyField.read(_amount), 'method': _method, 'clientRef': _clientRef}),
        _Kind.collect => widget.send('collect', {'clientRef': _clientRef, if (moves) 'method': _method}),
        _Kind.cancel => widget.send('cancel', {if (moves) 'method': _method}),
      },
      children: [
        if (widget.kind == _Kind.deposit) MoneyField(controller: _amount, label: tr('Amount'), max: o.due),
        if (moves) FilterChips<String>(options: moneyMethods, selected: _method, onSelected: (v) => setState(() => _method = v)),
      ],
    );
  }
}
