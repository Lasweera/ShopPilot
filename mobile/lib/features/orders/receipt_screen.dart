import '../../core/api/api_config.dart';
import '../../core/api/api_exception.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../business/business_provider.dart';
import '../returns/return_screen.dart';
import '../pos/checkout_dialog.dart' show paymentMethodLabels;
import '../../core/api/api_client.dart';
import '../widgets/form_sheet.dart';
import '../../core/models/business.dart';
import '../../core/models/sale.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/printer.dart';
import '../widgets/status_pill.dart';
import '../widgets/app_card.dart';
import '../widgets/icon_tile.dart';
import '../../core/i18n.dart';

class ReceiptScreen extends StatelessWidget {
  final Sale sale;
  /// True straight after checkout, when the next thing is another sale.
  final bool justSold;

  /// A gift receipt shows what was bought and when, but no prices or payments.
  final bool gift;
  const ReceiptScreen({super.key, required this.sale, this.justSold = false, this.gift = false});

  /// Offline sales get their number from the server when they sync.
  String? get _number => sale.isPending ? null : sale.invoiceNumber ?? sale.id.split('-').first.toUpperCase();

  String _taxLabel(Business? b) => sale.taxInclusive ? tr('Includes {0}', [b?.taxName ?? tr('Tax')]) : b?.taxName ?? tr('Tax');

  /// The receipt as plain text, for pasting into a message.
  String _asText(Business? business) {
    final out = <String>[
      business?.name ?? 'ShopPilot',
      if (business?.address?.isNotEmpty ?? false) business!.address!,
      if (business?.phone?.isNotEmpty ?? false) business!.phone!,
      if (_number != null) 'Receipt $_number',
      _formatDateTime(sale.createdAt),
      if (sale.cashierName != null && (business?.receiptShowCashier ?? true)) 'Served by ${sale.cashierName}',
      if (sale.customerName != null && !gift) 'Customer ${sale.customerName}',
      if (business?.receiptHeader?.isNotEmpty ?? false) business!.receiptHeader!,
      '',
      if (gift) 'GIFT RECEIPT',
      for (final l in sale.items) ...[
        gift ? '${fmtQty(l.quantity)} x ${l.name}' : '${fmtQty(l.quantity)} x ${l.name}  ${l.total.toStringAsFixed(2)}',
        if (l.serials.isNotEmpty) '    S/N ${l.serials.join(', ')}',
        if (l.discount > 0 && !gift) '    includes ${l.discount.toStringAsFixed(2)} off',
      ],
      if (!gift) ...[
      '',
      'Subtotal  ${sale.subtotal.toStringAsFixed(2)}',
      if (sale.discount > 0) 'Discount  -${sale.discount.toStringAsFixed(2)}',
      if (sale.tax > 0) '${_taxLabel(business)}  ${sale.tax.toStringAsFixed(2)}',
      if (sale.rounding != 0) 'Rounding  ${sale.rounding.toStringAsFixed(2)}',
      'Total  ${business?.currencySymbol ?? ''} ${sale.total.toStringAsFixed(2)}',
      for (final p in sale.payments) '${paymentMethodLabels[p.method] ?? p.method}  ${p.amount.toStringAsFixed(2)}',
      'Change  ${sale.balance.toStringAsFixed(2)}',
      ],
      if (business?.receiptFooter?.isNotEmpty ?? false) ...['', business!.receiptFooter!],
    ];
    return out.join('\n');
  }

  Future<void> _copyLink(BuildContext context) async {
    final api = context.read<ApiClient>();
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      final link = await api.post('/orders/${sale.orderId}/share-link') as Map;
      await Clipboard.setData(ClipboardData(text: '${ApiConfig.baseUrl}${link['path']}'));
      message = tr('Link copied. Send it to the customer.');
    } catch (e) {
      message = e is ApiException ? e.message : tr('Making a link needs a connection.');
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _print(BuildContext context, Business? business) async {
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      final printer = await PrinterSettings.load();
      if (printer.address.isEmpty) {
        message = tr('Add your printer under Settings, Printer and data.');
      } else {
        final cash = sale.payments.any((p) => p.method == 'CASH');
        final logo = business?.logoBase64 != null && business!.receiptShowLogo
            ? await logoRaster(base64Decode(business.logoBase64!), columns: printer.columns)
            : const <int>[];
        await sendToPrinter(printer, escpos(_asText(business), columns: printer.columns, drawer: printer.openDrawer && cash && justSold, logo: logo));
        message = tr('Sent to the printer');
      }
    } catch (e) {
      message = printerError(e);
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _emailReceipt(BuildContext context) async {
    final api = context.read<ApiClient>();
    final email = TextEditingController();
    var consent = false;
    await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (_, setState) => FormSheet(
          title: tr('Email receipt'),
          action: tr('Send'),
          onSave: () => api.post('/orders/${sale.orderId}/send-receipt', body: {'email': email.text.trim(), 'consent': consent}),
          children: [
            TextFormField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: tr('Customer email')), validator: (v) => (v ?? '').contains('@') ? null : tr('Enter an email address')),
            FormField<bool>(
              validator: (_) => consent ? null : tr('Ask the customer first'),
              builder: (field) => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(tr('The customer asked for this')),
                subtitle: field.hasError ? Text(field.errorText!, style: const TextStyle(color: AppColors.danger)) : null,
                value: consent,
                onChanged: (v) => setState(() => consent = v ?? false),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final business = context.watch<BusinessProvider>().business;
    const small = TextStyle(color: AppColors.muted, fontSize: 12);

    // A sale that hasn't synced can't be returned: the server doesn't have it.
    final canReturn = !justSold && !gift && sale.orderId != null;

    Future<void> copy() async {
      await Clipboard.setData(ClipboardData(text: _asText(business)));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Receipt copied'))));
    }

    final statusColor = sale.isPending ? AppColors.warning : AppColors.success;

    return Scaffold(
      appBar: AppBar(title: Text(gift ? tr('Gift receipt') : tr('Receipt')), actions: [
        if (!gift)
          IconButton(tooltip: tr('Gift receipt'), icon: const Icon(LucideIcons.gift, size: 20), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(sale: sale, gift: true)))),
        IconButton(tooltip: tr('Print'), icon: const Icon(LucideIcons.printer, size: 20), onPressed: () => _print(context, business)),
        if (!gift && !sale.isPending && sale.orderId != null && (business?.publicReceipts ?? false))
          IconButton(tooltip: tr('Copy receipt link'), icon: const Icon(LucideIcons.link, size: 20), onPressed: () => _copyLink(context)),
        if (!gift && !sale.isPending && sale.orderId != null)
          IconButton(tooltip: tr('Email receipt'), icon: const Icon(LucideIcons.mail, size: 20), onPressed: () => _emailReceipt(context)),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: copy, child: Text(tr('Copy')))),
            const SizedBox(width: 8),
            if (canReturn) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReturnScreen(orderId: sale.orderId!))),
                  child: Text(tr('Return')),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(child: ElevatedButton(onPressed: () => Navigator.of(context).pop(), child: Text(justSold ? tr('New sale') : tr('Done')))),
          ]),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(children: [
              if (justSold || sale.isPending) ...[
                IconTile(color: statusColor, icon: sale.isPending ? LucideIcons.cloudOff : LucideIcons.check, size: 56),
                const SizedBox(height: 8),
                Text(sale.isPending ? tr('Saved on this device') : tr('Sale complete'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: statusColor)),
                const SizedBox(height: 16),
              ],
              AppCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (business?.logoBase64 != null && business!.receiptShowLogo)
                    Center(child: Image.memory(base64Decode(business.logoBase64!), height: 48)),
                  const SizedBox(height: 8),
                  Text(business?.name ?? 'ShopPilot', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  if (business?.address?.isNotEmpty ?? false) Text(business!.address!, textAlign: TextAlign.center, style: small),
                  if (business?.phone?.isNotEmpty ?? false) Text(business!.phone!, textAlign: TextAlign.center, style: small),
                  if (_number != null) Text(tr('Receipt {0}', [_number]), textAlign: TextAlign.center, style: small),
                  if (sale.cashierName != null && (business?.receiptShowCashier ?? true)) Text(tr('Served by {0}', [sale.cashierName]), textAlign: TextAlign.center, style: small),
                  if (sale.customerName != null && !gift) Text(tr('Customer {0}', [sale.customerName]), textAlign: TextAlign.center, style: small),
                  Center(child: Text('${sale.orderType.replaceAll('_', ' ')}${sale.tableLabel != null ? ' · Table ${sale.tableLabel}' : ''}', style: const TextStyle(color: AppColors.muted, fontSize: 12))),
                  Center(child: Text(_formatDateTime(sale.createdAt), style: const TextStyle(color: AppColors.muted, fontSize: 12))),
                  if (business?.receiptHeader?.isNotEmpty ?? false) Text(business!.receiptHeader!, textAlign: TextAlign.center, style: small),
                  if (sale.isPending) ...[
                    const SizedBox(height: 8),
                    Center(child: StatusPill(label: tr('Pending sync'), color: AppColors.warning)),
                  ],
                  const SizedBox(height: 16),
                  const _DashedDivider(),
                  const SizedBox(height: 12),
                  ...sale.items.map((line) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          Expanded(
                            flex: 3,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(line.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                              if (line.discount > 0 && !gift) Text(tr('includes {0} off', [line.discount.toStringAsFixed(2)]), style: small),
                              if (line.serials.isNotEmpty) Text('S/N ${line.serials.join(', ')}', style: small),
                            ]),
                          ),
                          Expanded(child: Text('x${fmtQty(line.quantity)}', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted))),
                          if (!gift) Expanded(flex: 2, child: Text(line.total.toStringAsFixed(2), textAlign: TextAlign.right)),
                        ]),
                      )),
                  if (!gift) ...[
                  const SizedBox(height: 12),
                  const _DashedDivider(),
                  const SizedBox(height: 12),
                  _SummaryRow(tr('Subtotal'), sale.subtotal),
                  if (sale.discount > 0) _SummaryRow(tr('Discount'), -sale.discount),
                  if (sale.tax > 0) _SummaryRow(_taxLabel(business), sale.tax),
                  if (sale.rounding != 0) _SummaryRow(tr('Rounding'), sale.rounding),
                  _SummaryRow(tr('Total'), sale.total, bold: true),
                  const SizedBox(height: 8),
                  ...sale.payments.map((p) => _SummaryRow(tr(paymentMethodLabels[p.method] ?? p.method), p.amount)),
                  _SummaryRow(tr('Change'), sale.balance),
                  ],
                  if (business?.receiptFooter?.isNotEmpty ?? false) ...[
                    const SizedBox(height: 12),
                    Text(business!.receiptFooter!, textAlign: TextAlign.center, style: small),
                  ],
                ],
              ),
            ),
            ]),
          ),
        ),
      ),
    );
  }

  String _formatDateTime(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}  ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final double amount;
  final bool bold;
  const _SummaryRow(this.label, this.amount, {this.bold = false});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal, fontSize: bold ? 16 : 14);
    return Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label, style: style), Text(amount.toStringAsFixed(2), style: style)]));
  }
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = (constraints.maxWidth / 8).floor();
          return Row(children: List.generate(count, (_) => const Expanded(child: DecoratedBox(decoration: BoxDecoration(color: AppColors.muted)))).expand((w) => [w, const SizedBox(width: 4)]).toList());
        },
      ),
    );
  }
}
