import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import '../../core/models/cart.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// The ways money actually changes hands.
const moneyMethods = {'CASH': 'Cash', 'CARD': 'Card', 'BANK_TRANSFER': 'Bank transfer', 'OTHER': 'Other'};

/// The same, plus putting it on the customer's account.
const paymentMethodLabels = {...moneyMethods, 'CREDIT': 'On account', 'POINTS': 'Points', 'DEPOSIT': 'Deposit'};

/// Takes one or more payments. Pops with a list of {method, amount}. Only
/// cash may be more than what is still due; the rest is change.
class CheckoutDialog extends StatefulWidget {
  final double total;
  /// Who may owe it; null when selling on account isn't possible.
  final String? creditCustomer;
  /// How much more they may owe; null when there is no limit.
  final double? creditLeft;
  final double storeCredit;
  /// What the customer's points are worth; zero hides paying with points.
  final double pointsValue;
  /// The shop's own ways of being paid, recorded as Other with this name.
  final List<String> ownTypes;
  const CheckoutDialog({super.key, this.ownTypes = const [], required this.total, this.creditCustomer, this.creditLeft, this.storeCredit = 0, this.pointsValue = 0});

  @override
  State<CheckoutDialog> createState() => _CheckoutDialogState();
}

class _CheckoutDialogState extends State<CheckoutDialog> {
  String _method = 'CASH';

  // One of the shop's own types travels as "OTHER" with its name.
  Map<String, dynamic> _payment() => _method.startsWith('own:') ? {'method': 'OTHER', 'label': _method.substring(4), 'amount': _amount} : {'method': _method, 'amount': _amount};
  final _amountController = TextEditingController();
  final List<Map<String, dynamic>> _added = [];

  @override
  void initState() {
    super.initState();
    _fillRemaining();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  double get _addedTotal => roundMoney(_added.fold(0, (s, p) => s + (p['amount'] as double)));
  double get _remaining => roundMoney(widget.total - _addedTotal);
  double get _amount => roundMoney(double.tryParse(_amountController.text) ?? 0);

  void _fillRemaining() => _amountController.text = _remaining > 0 ? _remaining.toStringAsFixed(2) : '0';

  // Cash may be over, as change - but not once part of the bill is on account.
  String? get _error {
    final pointsLeft = roundMoney(widget.pointsValue - _added.where((p) => p['method'] == 'POINTS').fold(0.0, (s, p) => s + (p['amount'] as double)));
    if (_method == 'POINTS' && _amount > pointsLeft) return tr('Their points are worth {0}', [pointsLeft.toStringAsFixed(2)]);
    final overpays = _method != 'CASH' || _added.any((p) => p['method'] == 'CREDIT');
    return overpays && _amount > _remaining ? tr('Cannot be more than {0}', [_remaining.toStringAsFixed(2)]) : null;
  }

  bool get _overLimit {
    final onAccount = _added.where((p) => p['method'] == 'CREDIT').fold(_method == 'CREDIT' ? _amount : 0.0, (s, p) => s + (p['amount'] as double));
    return widget.creditLeft != null && onAccount > 0 && roundMoney(onAccount) > widget.creditLeft!;
  }

  List<double> _quickAmounts(double due) {
    double roundUpTo(double nearest) => (due / nearest).ceil() * nearest;
    return <double>{due, roundUpTo(50), roundUpTo(100), roundUpTo(500)}.toList()..sort();
  }

  void _addPayment() {
    setState(() {
      _added.add(_payment());
      _fillRemaining();
    });
  }

  @override
  Widget build(BuildContext context) {
    final balance = roundMoney(_addedTotal + _amount - widget.total);
    final canAddMore = _error == null && _amount > 0 && _amount < _remaining;
    final canComplete = _error == null && widget.total > 0 && balance >= 0;

    final complete = !canComplete
        ? null
        : () => Navigator.of(context).pop(<Map<String, dynamic>>[
              ..._added,
              if (_amount > 0) _payment(),
            ]);

    final form = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Amount due'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        FittedBox(fit: BoxFit.scaleDown, child: Text(_remaining.toStringAsFixed(2), style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w700))),
        for (var i = 0; i < _added.length; i++)
          Row(children: [
            Expanded(child: Text(_added[i]['label'] as String? ?? tr(paymentMethodLabels[_added[i]['method']]!))),
            Text((_added[i]['amount'] as double).toStringAsFixed(2)),
            IconButton(
              tooltip: tr('Remove payment'),
              icon: const Icon(LucideIcons.x, size: 16),
              onPressed: () => setState(() {
                _added.removeAt(i);
                _fillRemaining();
              }),
            ),
          ]),
        if (_added.isNotEmpty) _row(tr('Total'), widget.total.toStringAsFixed(2)),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: {
            ...moneyMethods,
            for (final t in widget.ownTypes) 'own:$t': t,
            if (widget.creditCustomer != null) 'CREDIT': tr('On account'),
            if (widget.pointsValue > 0) 'POINTS': tr('Points'),
          }
              .entries
              .map((m) => ChoiceChip(label: Text(m.value), selected: _method == m.key, onSelected: (_) => setState(() => _method = m.key)))
              .toList(),
        ),
        if (_method == 'CREDIT')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              widget.storeCredit > 0
                  ? tr('{0} has {1} store credit.', [widget.creditCustomer, widget.storeCredit.toStringAsFixed(2)])
                  : tr('{0} will owe this.', [widget.creditCustomer]),
              style: const TextStyle(color: AppColors.warning, fontSize: 13),
            ),
          ),
        if (_overLimit)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(tr('This goes over their credit limit.'), style: const TextStyle(color: AppColors.danger, fontSize: 13, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _amountController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Amount'), errorText: _error),
          onChanged: (_) => setState(() {}),
        ),
        if (_method == 'CASH' && _remaining > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickAmounts(_remaining)
                .map((a) => OutlinedButton(onPressed: () => setState(() => _amountController.text = a.toStringAsFixed(2)), child: Text(a.toStringAsFixed(a == a.roundToDouble() ? 0 : 2))))
                .toList(),
          ),
        ],
        if (canAddMore)
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _addPayment, icon: const Icon(LucideIcons.plus, size: 18), label: Text(tr('Split: add another payment')))),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: (balance < 0 ? AppColors.danger : AppColors.success).withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14)),
          child: _row(balance < 0 ? tr('Short') : tr('Change due'), balance.abs().toStringAsFixed(2), size: 24, color: balance < 0 ? AppColors.danger : AppColors.success),
        ),
      ],
    );
    final button = ElevatedButton(onPressed: complete, child: Text(tr('Complete sale')));

    // The whole screen on a phone, a box in the middle on anything wider.
    if (MediaQuery.sizeOf(context).width < 600) {
      return Dialog.fullscreen(
        backgroundColor: AppColors.bg,
        child: Scaffold(
          appBar: AppBar(leading: const CloseButton(), title: Text(tr('Payment'))),
          body: SafeArea(
            child: Column(children: [
              Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: form)),
              Padding(padding: const EdgeInsets.all(16), child: SizedBox(width: double.infinity, child: button)),
            ]),
          ),
        ),
      );
    }

    return AlertDialog(
      title: Text(tr('Payment')),
      content: SizedBox(width: 340, child: SingleChildScrollView(child: form)),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))), button],
    );
  }

  Widget _row(String label, String value, {double size = 14, Color? color}) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)), Text(value, style: TextStyle(fontWeight: FontWeight.w700, fontSize: size, color: color))],
      );
}
