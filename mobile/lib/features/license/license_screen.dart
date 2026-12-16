import 'package:flutter/foundation.dart' show kIsWeb;
import '../auth/account_security.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';
import '../../core/license/license_provider.dart';
import '../../core/session_reset.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/status_pill.dart';

/// Buying, activating and checking the ShopPilot licence. As the [gate] it is all
/// the shop can reach until the licence is live.
class LicenseScreen extends StatefulWidget {
  final bool gate;
  const LicenseScreen({super.key, this.gate = false});

  @override
  State<LicenseScreen> createState() => _LicenseScreenState();
}

class _LicenseScreenState extends State<LicenseScreen> {
  List<Map<String, dynamic>>? _plans;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    final license = context.read<LicenseProvider>();
    setState(() => _busy = true);
    try {
      await license.refresh();
      if (license.state == 'NONE') _plans = await license.plans();
      _error = null;
    } catch (e) {
      _error = e is ApiException ? e.message : tr('This needs a connection. Check it and try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _run(Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'))));
    }
    if (mounted) setState(() => _busy = false);
  }

  void _copy(String text) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(SnackBar(content: Text(tr('Copied'))));
  }

  Future<void> _enterKey() async {
    final key = TextEditingController();
    final license = context.read<LicenseProvider>();
    final done = await showFormSheet(
      context,
      (_) => FormSheet(
        title: tr('Enter licence key'),
        subtitle: tr('Paste the key ShopPilot sent you. It starts with SP1.'),
        action: tr('Activate'),
        onSave: () => license.activate(key.text),
        children: [
          TextFormField(controller: key, minLines: 3, maxLines: 6, decoration: InputDecoration(labelText: tr('Licence key')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
        ],
      ),
    );
    key.dispose();
    if (done && mounted) setState(() {});
  }

  Future<void> _sendPayment(Map<String, dynamic> order) async {
    final license = context.read<LicenseProvider>();
    final date = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final amount = TextEditingController(text: (order['amount'] as num).toStringAsFixed(2));
    final reference = TextEditingController();
    String? photo;
    final done = await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (context, setSheet) => FormSheet(
          title: tr('Send payment details'),
          subtitle: tr('We check the bank account before the licence is issued. A photo alone is not proof.'),
          action: tr('Send'),
          onSave: () => license.submitPayment(order['id'], {
            'transferDate': DateTime.parse(date.text.trim()).toIso8601String(),
            'amount': double.parse(amount.text.trim()),
            'bankReference': reference.text.trim(),
            if (photo != null) 'receiptBase64': photo,
          }),
          children: [
            TextFormField(
              controller: date,
              decoration: InputDecoration(labelText: tr('Transfer date (YYYY-MM-DD)')),
              validator: (v) => DateTime.tryParse((v ?? '').trim()) == null ? tr('Use the form 2026-12-31') : null,
            ),
            TextFormField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Amount sent')),
              validator: (v) => (double.tryParse((v ?? '').trim()) ?? 0) <= 0 ? tr('Enter an amount above 0') : null,
            ),
            TextFormField(controller: reference, maxLength: 80, decoration: InputDecoration(labelText: tr('Bank reference or transaction number'), counterText: ''), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
            OutlinedButton.icon(
              onPressed: () async {
                final source = !kIsWeb && (Platform.isAndroid || Platform.isIOS) ? ImageSource.camera : ImageSource.gallery;
                final file = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 70);
                if (file != null) photo = base64Encode(await file.readAsBytes());
                setSheet(() {});
              },
              icon: Icon(photo == null ? LucideIcons.paperclip : LucideIcons.check, size: 18),
              label: Text(photo == null ? tr('Attach a photo of the slip (optional)') : tr('Photo attached')),
            ),
          ],
        ),
      ),
    );
    date.dispose();
    amount.dispose();
    reference.dispose();
    if (done && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final license = context.watch<LicenseProvider>();
    final isOwner = context.watch<AuthProvider>().role == 'OWNER';
    final state = license.state;

    final body = ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
      if (widget.gate) ...[
        Text(tr('ShopPilot licence'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: AppSpace.xs),
        Text(tr('This shop needs a licence before it can sell. You can still see your order here.'), style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: AppSpace.lg),
      ],
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: AppSpace.md), child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
      if (!isOwner)
        AppCard(child: Text(state == 'ACTIVE' ? tr('This shop is licensed.') : tr('Ask the shop owner to buy or activate the licence.')))
      else
        ..._forState(license, state),
      if (isOwner && state != 'SUSPENDED' && state != 'REVOKED') ...[
        const SizedBox(height: AppSpace.lg),
        OutlinedButton(onPressed: _busy ? null : _enterKey, child: Text(tr('Enter a licence key'))),
      ],
      const SizedBox(height: AppSpace.sm),
      if (isOwner) TextButton(onPressed: () => showContactSupport(context), child: Text(tr('Contact ShopPilot'))),
      TextButton(onPressed: _busy ? null : _refresh, child: Text(_busy ? tr('Checking…') : tr('Check again'))),
      if (widget.gate) TextButton(onPressed: () => attemptLogout(context), child: Text(tr('Log out'))),
    ]);

    return Scaffold(
      appBar: widget.gate ? null : AppBar(title: Text(tr('Licence'))),
      body: SafeArea(child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: body))),
    );
  }

  List<Widget> _forState(LicenseProvider license, String state) {
    final order = license.order;
    switch (state) {
      case 'ACTIVE':
        final l = license.license!;
        final plan = Map<String, dynamic>.from(l['plan']);
        return [
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Expanded(child: Text(plan['name'], style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))), StatusPill(label: tr('Active'), color: AppColors.success, icon: LucideIcons.check)]),
              const SizedBox(height: AppSpace.xs),
              Text(tr('Up to {0} device(s), {1} user(s), {2} branch(es)', [plan['maxDevices'], plan['maxUsers'], plan['maxBranches']]), style: const TextStyle(color: AppColors.muted)),
              if (license.claims == null) Padding(padding: const EdgeInsets.only(top: AppSpace.sm), child: Text(tr('The key on this device could not be checked. Enter your licence key.'), style: const TextStyle(color: AppColors.danger))),
              const SizedBox(height: AppSpace.md),
              OutlinedButton.icon(onPressed: () => _copy(l['key'] ?? ''), icon: const Icon(LucideIcons.copy, size: 18), label: Text(tr('Copy licence key'))),
            ]),
          ),
          const SizedBox(height: AppSpace.lg),
          Text(tr('Devices'), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: AppSpace.sm),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final d in license.devices)
                ListTile(
                  title: Text(d['name'] ?? tr('Device')),
                  subtitle: Text(d['lastUser'] ?? ''),
                  trailing: TextButton(onPressed: _busy ? null : () => _run(() => license.releaseDevice(d['id'])), child: Text(tr('Release'))),
                ),
            ]),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(tr('Release a device you no longer use, so another can take its place.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        ];
      case 'SUSPENDED':
      case 'REVOKED':
        final reason = license.license?['reason'];
        return [
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              StatusPill(label: state == 'SUSPENDED' ? tr('Suspended') : tr('Revoked'), color: AppColors.danger, icon: LucideIcons.triangleAlert),
              const SizedBox(height: AppSpace.sm),
              if (reason != null) Text(tr('Reason: {0}', [reason])),
              const SizedBox(height: AppSpace.xs),
              Text(tr('Contact ShopPilot support to find out more or to appeal.'), style: const TextStyle(color: AppColors.muted)),
            ]),
          ),
        ];
      case 'PAYMENT_SUBMITTED':
        return [
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              StatusPill(label: tr('Payment sent'), color: AppColors.warning, icon: LucideIcons.clock),
              const SizedBox(height: AppSpace.sm),
              Text(tr('We are checking your bank transfer. Your licence is issued as soon as we see the money. Order {0}.', [order?['reference']])),
            ]),
          ),
        ];
      case 'PENDING_PAYMENT':
      case 'REJECTED':
        return [_payCard(order!, state == 'REJECTED')];
      default:
        final plans = _plans;
        if (plans == null) return [Center(child: Padding(padding: const EdgeInsets.all(AppSpace.xl), child: _busy ? const CircularProgressIndicator() : Text(tr('No plans yet. Try again soon.'))))];
        if (plans.isEmpty) return [Text(tr('No licence plans are on offer yet. Contact ShopPilot.'))];
        return [
          Text(tr('Choose a plan'), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: AppSpace.sm),
          for (final p in plans)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p['name'], style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  Text('${p['currency']} ${double.parse('${p['amount']}').toStringAsFixed(2)} · ${tr('one payment, no subscription')}', style: const TextStyle(color: AppColors.muted)),
                  Text(tr('Up to {0} device(s), {1} user(s), {2} branch(es)', [p['maxDevices'], p['maxUsers'], p['maxBranches']]), style: const TextStyle(color: AppColors.muted)),
                  const SizedBox(height: AppSpace.md),
                  ElevatedButton(onPressed: _busy ? null : () => _run(() => context.read<LicenseProvider>().createOrder(p['code'])), child: Text(tr('Buy this licence'))),
                ]),
              ),
            ),
        ];
    }
  }

  Widget _payCard(Map<String, dynamic> order, bool rejected) {
    final bank = context.read<LicenseProvider>().bank;
    final sub = order['lastSubmission'];
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Expanded(child: Text(label, style: const TextStyle(color: AppColors.muted))), Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)))]),
        );
    final bankSet = ['bankName', 'accountName', 'accountNumber'].every((k) => '${bank[k] ?? ''}'.isNotEmpty);
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Pay by bank transfer'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpace.sm),
        if (rejected && sub != null)
          Padding(padding: const EdgeInsets.only(bottom: AppSpace.md), child: Text(tr('Your last payment was not accepted: {0}', [sub['reason'] ?? '']), style: const TextStyle(color: AppColors.danger))),
        row(tr('Plan'), order['plan']['name']),
        row(tr('Amount'), '${order['currency']} ${(order['amount'] as num).toStringAsFixed(2)}'),
        const Divider(),
        if (bankSet) ...[row(tr('Bank'), bank['bankName']), row(tr('Account name'), bank['accountName']), row(tr('Account number'), bank['accountNumber']), if ('${bank['branch'] ?? ''}'.isNotEmpty) row(tr('Branch'), bank['branch'])] else Text(tr('The bank details are not set up yet. Contact ShopPilot.'), style: const TextStyle(color: AppColors.warning)),
        const SizedBox(height: AppSpace.md),
        Text(tr('Write this reference on the transfer'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        Row(children: [
          Expanded(child: Text(order['reference'], style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 1))),
          IconButton(tooltip: tr('Copy reference'), icon: const Icon(LucideIcons.copy, size: 18), onPressed: () => _copy(order['reference'])),
        ]),
        const SizedBox(height: AppSpace.md),
        ElevatedButton(onPressed: _busy ? null : () => _sendPayment(order), child: Text(tr('I have paid: send details'))),
      ]),
    );
  }
}
