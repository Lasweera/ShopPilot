import '../business/business_provider.dart';
import '../auth/auth_provider.dart';
import '../../core/offline/sync_service.dart';
import '../../core/offline/local_database.dart';
import '../../core/offline/returns_cache.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../approvals/ask_manager.dart';
import '../home/destinations.dart';
import '../pos/pos_provider.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/returns.dart';
import '../../core/models/numbers.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/theme/app_theme.dart';
import '../dashboard/dashboard_provider.dart';
import '../inventory/inventory_provider.dart';
import '../orders/order_history_provider.dart';
import '../pos/checkout_dialog.dart' show moneyMethods, paymentMethodLabels;
import '../widgets/app_card.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

const _reasons = ['Changed mind', 'Wrong item', 'Damaged', 'Other'];

/// Takes goods back against one sale. With a connection the server says what has already been
/// refunded. Without one, what this device saved is used, and the return is sent later; the server
/// checks it again then.
class ReturnScreen extends StatefulWidget {
  final String orderId;
  const ReturnScreen({super.key, required this.orderId});

  @override
  State<ReturnScreen> createState() => _ReturnScreenState();
}

class _ReturnScreenState extends State<ReturnScreen> {
  // Sent with the refund, so tapping again after a lost reply can't pay twice.
  final _clientRef = const Uuid().v4();
  final _other = TextEditingController();
  ReturnableSale? _sale;
  String? _loadError;
  final Map<String, double> _chosen = {};
  final Map<String, bool> _restock = {};
  // Where goods that do not go back on the shelf went: damaged, or back to the supplier. Null: just written off.
  final Map<String, String> _disposition = {};
  String _reason = _reasons.first;
  String _method = 'CASH';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final online = context.read<ConnectivityProvider>().isOnline;
      final json = online ? await context.read<ApiClient>().get('/returns/order/${widget.orderId}') : await ReturnsCache.find(widget.orderId);
      if (json == null) throw ApiException(0, tr('This sale was not saved on this device. Connect to the internet to return it.'));
      if (!mounted) return;
      setState(() {
        _sale = ReturnableSale.fromJson(Map<String, dynamic>.from(json));
        if (_sale!.onAccount > 0) _method = 'CREDIT';
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e is ApiException ? e.message : tr('Returns need a connection. Check it and try again.'));
    }
  }

  /// With no connection: kept on this device and sent when there is one.
  Future<void> _saveOffline(String reason, double amount) async {
    final messenger = ScaffoldMessenger.of(context);
    final sync = context.read<SyncService>();
    final sale = _sale!;
    final chosen = {for (final l in sale.lines) if ((_chosen[l.orderItemId] ?? 0) > 0) l.orderItemId: _chosen[l.orderItemId]!};
    try {
      await sync.sendOrQueue(tr('Return'), '/returns', {
        'orderId': widget.orderId,
        'clientRef': _clientRef,
        'reason': reason,
        'refundMethod': _method,
        'lines': [
          for (final l in sale.lines)
            if (chosen.containsKey(l.orderItemId)) {'orderItemId': l.orderItemId, 'quantity': jsonQty(chosen[l.orderItemId]!), 'restock': l.stocked && _restockOf(l), if (_dispositionOf(l) != null) 'disposition': _dispositionOf(l)},
        ],
      }, meta: {'refund': amount, 'method': _method});
      // Shown at once: what came back is on the shelf again and can't be returned twice.
      await ReturnsCache.applyReturn(widget.orderId, quantities: chosen, amount: amount, method: _method, reason: reason);
      final pos = context.read<PosProvider>();
      for (final l in sale.lines) {
        if (chosen.containsKey(l.orderItemId) && l.stocked && _restockOf(l)) {
          final item = pos.items.where((i) => i.name == l.name).firstOrNull;
          if (item != null) await LocalDatabase.addCachedStockForItem(item.id, chosen[l.orderItemId]!);
        }
      }
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(tr('Saved on this device. It will be sent when you are online. Refund {0}.', [amount.toStringAsFixed(2)]))));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not save this return.'))));
    }
  }

  // Damaged goods aren't usually sellable, so they stay off the shelf unless ticked.
  String? _dispositionOf(ReturnableLine l) => !l.stocked || _restockOf(l) ? null : (_disposition[l.orderItemId] ?? (_reason == 'Damaged' ? 'DAMAGED' : null));

  bool _restockOf(ReturnableLine l) => _restock[l.orderItemId] ?? _reason != 'Damaged';

  Future<void> _submit(double amount) async {
    final reason = _reason == 'Other' ? _other.text.trim() : _reason;
    final messenger = ScaffoldMessenger.of(context);
    if (reason.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Say why the goods came back'))));
      return;
    }
    final ok = await confirmDestructive(
      context,
      title: tr('Refund {0}?', [amount.toStringAsFixed(2)]),
      message: tr('By {0}. A refund can\'t be undone.', [tr(_method == 'CREDIT' && _sale!.onAccount <= 0 ? 'Store credit' : paymentMethodLabels[_method] ?? _method).toLowerCase()]),
      action: tr('Refund'),
    );
    if (!ok || !mounted) return;
    final connectivity = context.read<ConnectivityProvider>();
    final business = context.read<BusinessProvider>().business;
    final role = context.read<AuthProvider>().role;
    if (!connectivity.isOnline && role == 'CASHIER' && !(business?.cashierCanRefund ?? false)) {
      messenger.showSnackBar(SnackBar(content: Text(tr('A refund needs a manager\'s approval. Connect to the internet to ask for it.'))));
      return;
    }
    setState(() => _saving = true);
    if (!connectivity.isOnline) return _saveOffline(reason, amount);
    try {
      final api = context.read<ApiClient>();
      final done = await withApproval(context, (ids) => api.post('/returns', body: {
        if (ids.isNotEmpty) 'approvalIds': ids,
        'orderId': widget.orderId,
        'clientRef': _clientRef,
        'reason': reason,
        'refundMethod': _method,
        'lines': [
          for (final l in _sale!.lines)
            if ((_chosen[l.orderItemId] ?? 0) > 0) {'orderItemId': l.orderItemId, 'quantity': jsonQty(_chosen[l.orderItemId]!), 'restock': l.stocked && _restockOf(l), if (_dispositionOf(l) != null) 'disposition': _dispositionOf(l)},
        ],
      }));
      if (!mounted) return;
      if (done == null) {
        setState(() => _saving = false);
        return;
      }
      context.read<InventoryProvider>().loadAll();
      ReturnsCache.refresh(api);
      context.read<OrderHistoryProvider>().loadCompleted();
      context.read<DashboardProvider>().reset();
      final replace = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => AlertDialog(
          title: Text(tr('Refunded {0}', [amount.toStringAsFixed(2)])),
          content: Text(tr('Is the customer taking something else instead?')),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('No'))),
            ElevatedButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(tr('Sell replacement'))),
          ],
        ),
      );
      if (!mounted) return;
      if (replace == true) {
        context.read<PosProvider>().startExchange(widget.orderId);
        messenger.showSnackBar(SnackBar(content: Text(tr('Add the replacement items on the sales screen'))));
        openSalesScreen.value++;
        Navigator.of(context).popUntil((route) => route.isFirst);
        return;
      }
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server. Try again.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final sale = _sale;
    final online = context.watch<ConnectivityProvider>().isOnline;
    final count = _chosen.values.fold(0.0, (a, b) => a + b);
    final amount = sale == null || count == 0 ? 0.0 : sale.refundFor(_chosen);
    final nothingLeft = sale != null && sale.lines.every((l) => l.left == 0);

    return Scaffold(
      appBar: AppBar(title: Text(tr('Return items'))),
      bottomNavigationBar: sale == null || nothingLeft
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: ElevatedButton(
                  onPressed: count > 0 && !_saving ? () => _submit(amount) : null,
                  child: Text(count == 0 ? tr('Choose what came back') : online ? tr('Refund {0}', [amount.toStringAsFixed(2)]) : tr('Refund {0} (sent when online)', [amount.toStringAsFixed(2)])),
                ),
              ),
            ),
      body: _loadError != null
          ? ErrorState(message: _loadError!, onRetry: _load)
          : sale == null
              ? const LoadingState()
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                      AppCard(
                        child: Column(children: [
                          for (final (i, line) in sale.lines.indexed) ...[if (i > 0) const Divider(height: AppSpace.lg), _line(line)],
                        ]),
                      ),
                      if (!nothingLeft) ...[
                        _Label(tr('Why did it come back?')),
                        FilterChips<String>(options: {for (final r in _reasons) r: r}, selected: _reason, onSelected: (v) => setState(() => _reason = v)),
                        if (_reason == 'Other')
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.md),
                            child: TextField(controller: _other, maxLength: 200, decoration: InputDecoration(labelText: tr('Reason'), counterText: '')),
                          ),
                        _Label(tr('Refund by')),
                        FilterChips<String>(options: {...moneyMethods, if (sale.onAccount > 0) 'CREDIT': 'On account' else if (sale.hasCustomer) 'CREDIT': 'Store credit'}, selected: _method, onSelected: (v) => setState(() => _method = v)),
                      ],
                      if (sale.returns.isNotEmpty) ...[
                        _Label(tr('Already refunded {0}', [sale.refunded.toStringAsFixed(2)])),
                        AppCard(
                          child: Column(children: [
                            for (final r in sale.returns)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                                child: Row(children: [
                                  Expanded(
                                    child: Text('${r.reason} · ${r.createdAt.toLocal().day}/${r.createdAt.toLocal().month}${r.userName == null ? '' : ' · ${r.userName}'}'),
                                  ),
                                  Text(r.total.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
                                ]),
                              ),
                          ]),
                        ),
                      ],
                    ]),
                  ),
                ),
    );
  }

  Widget _line(ReturnableLine line) {
    final qty = _chosen[line.orderItemId] ?? 0.0;
    void set(double v) => setState(() => _chosen[line.orderItemId] = roundQty(v));
    // A part unit (from a weighed item) is taken or given back in the last step.
    final more = qty + 1 < line.left ? qty + 1 : line.left;
    final fewer = qty - 1 > 0 ? qty - 1 : 0.0;
    return Column(children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(line.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              line.left == 0 ? tr('All {0} returned', [fmtQty(line.quantity)]) : tr('Sold {0}{1}', [fmtQty(line.quantity), line.returned > 0 ? tr(' · {0} already returned', [fmtQty(line.returned)]) : '']),
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ]),
        ),
        if (line.left > 0) ...[
          IconButton(tooltip: tr('Return one fewer {0}', [line.name]), onPressed: qty > 0 ? () => set(fewer) : null, icon: const Icon(LucideIcons.minus, size: 18)),
          SizedBox(width: 44, child: Text(fmtQty(qty), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          IconButton(tooltip: tr('Return one more {0}', [line.name]), onPressed: qty < line.left ? () => set(more) : null, icon: const Icon(LucideIcons.plus, size: 18)),
        ],
      ]),
      if (qty > 0 && line.stocked)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(tr('Put back in stock')),
          value: _restockOf(line),
          onChanged: (v) => setState(() => _restock[line.orderItemId] = v!),
        ),
      if (qty > 0 && line.stocked && !_restockOf(line))
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.xs),
          child: FilterChips<String?>(
            options: {null: tr('Written off'), 'DAMAGED': tr('Damaged'), 'SUPPLIER_RETURN': tr('Back to supplier')},
            selected: _dispositionOf(line),
            onSelected: (v) => setState(() => v == null ? _disposition.remove(line.orderItemId) : _disposition[line.orderItemId] = v),
          ),
        ),
    ]);
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpace.xl, bottom: AppSpace.sm),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted)),
      );
}
