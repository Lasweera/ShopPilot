import 'dart:async';
import '../../core/offline/offline_shift.dart';
import '../../core/offline/connectivity_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../auth/auth_provider.dart';
import '../home/destinations.dart';
import '../../core/models/accounts.dart';
import '../../core/offline/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

/// Payments that are checked against a slip or statement, not counted by hand.
const _tenderNames = {'CARD': ('Card', 'countedCard'), 'BANK_TRANSFER': ('Bank transfer', 'countedBank'), 'OTHER': ('Other', 'countedOther')};

/// Why a drawer can be over or short, in words a person would use.
const _reasons = {
  'MISCOUNT': 'I may have counted wrong',
  'CHANGE_ERROR': 'Wrong change given',
  'UNRECORDED_PAYOUT': 'Money taken out but not recorded',
  'UNRECORDED_REFUND': 'A refund not recorded',
  'TIP': 'A tip or a gift',
  'BANK_DELAY': 'Card or bank total not in yet',
  'OTHER': 'Something else',
};

/// Opening float, cash in and out, and counting the drawer at the end.
class ShiftScreen extends StatefulWidget {
  const ShiftScreen({super.key});

  @override
  State<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends State<ShiftScreen> {
  Shift? _shift;
  List<PastShift> _past = [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// With no connection: what this device worked out, and how many closes are waiting to be sent.
  bool _offline = false;
  int _closedHere = 0;

  Future<void> _load() async {
    setState(() => _failed = false);
    if (context.read<ConnectivityProvider>().isOnline) {
      try {
        final api = context.read<ApiClient>();
        final current = (await api.get('/shifts/current'))['shift'];
        final past = await api.get('/shifts') as List;
        // In the background: a slow or missing database must not hold up showing the shift.
        unawaited(OfflineShift.remember(current, past: past).catchError((_) {}));
        if (!mounted) return;
        setState(() {
          _offline = false;
          _closedHere = 0;
          _shift = current == null ? null : Shift.fromJson(Map<String, dynamic>.from(current));
          _past = [for (final p in past) PastShift.fromJson(Map<String, dynamic>.from(p))].where((p) => p.closedAt != null).toList();
          _loading = false;
        });
        return;
      } catch (_) {
        // the server could not be reached after all: use what this device knows
      }
    }
    try {
      final view = await OfflineShift.view();
      if (!mounted) return;
      setState(() {
        _offline = true;
        _closedHere = view.closedHere;
        _shift = view.shift == null ? null : Shift.fromJson(view.shift!);
        _past = [for (final p in view.past) PastShift.fromJson(p)].where((p) => p.closedAt != null).toList();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _sheet(Widget sheet) async {
    if (await showFormSheet(context, (_) => sheet)) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final shift = _shift;
    // Sales still on this device aren't in the server's cash figure yet. With no connection the
    // figure is worked out here, sales included, so that is not a reason to wait.
    final unsynced = context.watch<SyncService>().pendingCount > 0 && !_offline;

    return Scaffold(
      appBar: AppTopBar(title: tr('Cash shift')),
      body: _failed
          ? ErrorState(message: tr('Shifts need a connection. Check it and try again.'), onRetry: _load)
          : _loading
              ? const LoadingState()
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                        if (_offline)
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpace.md),
                            child: Text(tr('Offline: these figures are worked out on this device and checked when they are sent.'), style: const TextStyle(color: AppColors.warning, fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                        AppCard(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: shift == null ? _closed() : _open(shift, unsynced)),
                        ),
                        if (_past.isNotEmpty) ...[
                          const SizedBox(height: AppSpace.xl),
                          Text(tr('Closed shifts'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                          const SizedBox(height: AppSpace.sm),
                          AppCard(
                            padding: EdgeInsets.zero,
                            child: Column(children: [
                              for (final (i, p) in _past.indexed) ...[
                                if (i > 0) const Divider(height: 1),
                                ListTile(
                                  onTap: () => _details(p),
                                  title: Text(p.userName),
                                  subtitle: Text(tr('{0} to {1}\nCounted {2} of {3}', [shortDateTime(p.openedAt), shortDateTime(p.closedAt!), p.countedCash!.toStringAsFixed(2), p.expectedCash!.toStringAsFixed(2)]) + (p.reviewedBy == null ? '' : '\n${tr('Checked by {0}', [p.reviewedBy])}${p.reviewOutcome == 'FOLLOW_UP' ? ' · ${tr('Needs follow-up')}' : ''}')),
                                  isThreeLine: true,
                                  trailing: _Difference(p.countedCash! - p.expectedCash!),
                                ),
                              ],
                            ]),
                          ),
                        ],
                      ]),
                    ),
                  ),
                ),
    );
  }

  /// One closed shift, payment by payment, with the manager's check.
  Future<void> _details(PastShift p) async {
    final api = context.read<ApiClient>();
    final messenger = ScaffoldMessenger.of(context);
    final canCheck = p.reviewedBy == null && isManager(context.read<AuthProvider>().role);
    final note = TextEditingController();
    final check = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(p.userName),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (label, expected, counted) in [
              (tr('Cash'), p.expectedCash!, p.countedCash),
              for (final t in p.tenders.entries)
                if (t.value.expected != 0 || t.value.counted != null) (tr(_tenderNames[t.key]!.$1), t.value.expected, t.value.counted),
            ]) ...[
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(counted == null ? tr('Expected {0}, not counted', [expected.toStringAsFixed(2)]) : tr('Counted {0} of {1}', [counted.toStringAsFixed(2), expected.toStringAsFixed(2)])),
              if (counted != null) _Difference(counted - expected),
              const SizedBox(height: AppSpace.sm),
            ],
            if (p.varianceReason != null) Text(tr('Reason given: {0}', [tr(_reasons[p.varianceReason] ?? p.varianceReason!)]), style: const TextStyle(color: AppColors.warning)),
            if (p.reviewedBy != null) Text(tr('Checked by {0}', [p.reviewedBy]), style: const TextStyle(color: AppColors.muted)),
            if (p.reviewOutcome == 'FOLLOW_UP') Text(tr('Needs follow-up'), style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w600)),
            if ((p.reviewNote ?? '').isNotEmpty) Text(p.reviewNote!),
            if (canCheck) ...[
              const SizedBox(height: AppSpace.md),
              TextField(controller: note, maxLength: 300, decoration: InputDecoration(labelText: tr('Note (optional)'))),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(), child: Text(tr('Close'))),
          if (canCheck) OutlinedButton(onPressed: () => Navigator.of(dialog).pop('FOLLOW_UP'), child: Text(tr('Needs follow-up'))),
          if (canCheck) ElevatedButton(onPressed: () => Navigator.of(dialog).pop('OK'), child: Text(tr('Mark as checked'))),
        ],
      ),
    );
    final text = note.text.trim();
    note.dispose();
    if (check == null) return;
    try {
      await api.post('/shifts/${p.id}/review', body: {'outcome': check, if (text.isNotEmpty) 'note': text});
      if (mounted) await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    }
  }

  List<Widget> _closed() => [
        if (_closedHere > 0) ...[
          Text(tr('Shift closed on this device'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: AppSpace.xs),
          Text(tr('It is sent when you are online, and then shows under Closed shifts.'), style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: AppSpace.lg),
        ] else ...[
        Text(tr('No shift open'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpace.xs),
        Text(tr('Count the cash in the drawer, then open your shift.'), style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: AppSpace.lg),
        ],
        ElevatedButton(onPressed: () => _sheet(const _OpenShift()), child: Text(tr('Open shift'))),
      ];

  List<Widget> _open(Shift s, bool unsynced) => [
        Text(tr('Open since {0}', [shortDateTime(s.openedAt)]), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        Text(tr('Cash that should be in the drawer'), style: const TextStyle(fontSize: 13)),
        Text(s.expectedCash.toStringAsFixed(2), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, fontFeatures: tabularFigures)),
        const Divider(height: AppSpace.xl),
        for (final (label, value) in [
          (tr('Opening cash'), s.openingCash),
          (tr('Cash sales'), s.cashSales),
          (tr('Customer repayments'), s.creditPayments),
          (tr('Order deposits'), s.deposits),
          (tr('Cash put in'), s.cashIn),
          (tr('Cash taken out'), -s.cashOut),
          (tr('Cash refunds'), -s.cashRefunds),
          (tr('Expenses from drawer'), -s.expenses),
        ])
          if (value != 0 || label == tr('Opening cash') || label == tr('Cash sales')) _Row(label, value),
        for (final t in s.tenders.entries)
          if (t.value != 0) _Row(tr(_tenderNames[t.key]!.$1), t.value),
        for (final m in s.movements)
          Padding(
            padding: const EdgeInsets.only(left: AppSpace.md),
            child: Text('${m.type == 'IN' ? 'In' : tr('Out')} ${m.amount.toStringAsFixed(2)} · ${m.reason}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          ),
        const SizedBox(height: AppSpace.lg),
        OutlinedButton(onPressed: () => _sheet(const _CashMove()), child: Text(tr('Cash in or out'))),
        const SizedBox(height: AppSpace.sm),
        ElevatedButton(
          onPressed: unsynced ? null : () => _sheet(_CloseShift(expected: s.expectedCash, tenders: {for (final t in s.tenders.entries) if (t.value != 0) t.key: t.value})),
          child: Text(unsynced ? tr('Sync pending sales first') : tr('Close shift')),
        ),
      ];
}

class _Row extends StatelessWidget {
  final String label;
  final double value;
  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(value.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
        ]),
      );
}

/// Over or short, in words and colour.
class _Difference extends StatelessWidget {
  final double value;
  const _Difference(this.value);

  @override
  Widget build(BuildContext context) {
    final cents = (value * 100).round();
    final text = cents == 0 ? tr('Balanced') : '${cents > 0 ? 'Over' : tr('Short')} ${(cents.abs() / 100).toStringAsFixed(2)}';
    return Text(text, style: TextStyle(fontWeight: FontWeight.w600, color: cents == 0 ? AppColors.success : cents > 0 ? AppColors.warning : AppColors.danger));
  }
}

class _OpenShift extends StatefulWidget {
  const _OpenShift();

  @override
  State<_OpenShift> createState() => _OpenShiftState();
}

class _OpenShiftState extends State<_OpenShift> {
  final _clientRef = const Uuid().v4();
  final _cash = TextEditingController();

  @override
  void dispose() {
    _cash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: tr('Open shift'),
        action: tr('Open shift'),
        onSave: () => context.read<SyncService>().sendOrQueue(tr('Open shift'), '/shifts/open', {'openingCash': MoneyField.read(_cash), 'clientRef': _clientRef}),
        children: [MoneyField(controller: _cash, label: tr('Opening cash'), min: 0)],
      );
}

class _CashMove extends StatefulWidget {
  const _CashMove();

  @override
  State<_CashMove> createState() => _CashMoveState();
}

class _CashMoveState extends State<_CashMove> {
  final _clientRef = const Uuid().v4();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  String _type = 'OUT';

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: tr('Cash in or out'),
        onSave: () => context.read<SyncService>().sendOrQueue(tr('Cash in or out'), '/shifts/cash', {
          'type': _type,
          'amount': MoneyField.read(_amount),
          'reason': _reason.text.trim(),
          'clientRef': _clientRef,
        }),
        children: [
          FilterChips<String>(options: {'OUT': tr('Take out'), 'IN': tr('Put in')}, selected: _type, onSelected: (v) => setState(() => _type = v)),
          MoneyField(controller: _amount, label: tr('Amount')),
          TextFormField(
            controller: _reason,
            maxLength: 200,
            decoration: InputDecoration(labelText: tr('Reason'), counterText: ''),
            validator: (v) => (v ?? '').trim().isEmpty ? tr('Say what it was for') : null,
          ),
        ],
      );
}

class _CloseShift extends StatefulWidget {
  final double expected;
  final Map<String, double> tenders;
  const _CloseShift({required this.expected, this.tenders = const {}});

  @override
  State<_CloseShift> createState() => _CloseShiftState();
}

class _CloseShiftState extends State<_CloseShift> {
  final _clientRef = const Uuid().v4();
  final _cash = TextEditingController();
  final _note = TextEditingController();
  late final _others = {for (final k in widget.tenders.keys) k: TextEditingController()};
  String? _reason;

  /// True when anything counted differs from what was expected.
  bool get _off {
    final cash = double.tryParse(_cash.text);
    if (cash != null && (MoneyField.read(_cash) - widget.expected).abs() > 0.005) return true;
    return _others.entries.any((e) => double.tryParse(e.value.text) != null && (MoneyField.read(e.value) - widget.tenders[e.key]!).abs() > 0.005);
  }

  @override
  void dispose() {
    for (final c in _others.values) {
      c.dispose();
    }
    _cash.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: tr('Close shift'),
        subtitle: tr('Expected {0}. A closed shift can\'t be reopened.', [widget.expected.toStringAsFixed(2)]),
        action: tr('Close shift'),
        onSave: () async {
          if (_off && _reason == null) throw ApiException(400, tr('Say why the drawer is over or short'));
          if (_off && _reason == 'OTHER' && _note.text.trim().isEmpty) throw ApiException(400, tr('Write a short note for "something else"'));
          await context.read<SyncService>().sendOrQueue(tr('Close shift'), '/shifts/close', {
          'clientRef': _clientRef,
          'countedCash': MoneyField.read(_cash),
          'note': _note.text.trim(),
          if (_off) 'varianceReason': _reason,
          for (final e in _others.entries)
            if (double.tryParse(e.value.text) != null) _tenderNames[e.key]!.$2: MoneyField.read(e.value),
          });
        },
        children: [
          MoneyField(controller: _cash, label: tr('Cash counted'), min: 0, onChanged: (_) => setState(() {})),
          if (double.tryParse(_cash.text) != null) _Difference(MoneyField.read(_cash) - widget.expected),
          for (final e in _others.entries) ...[
            TextFormField(
              controller: e.value,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('{0} total, expected {1}', [tr(_tenderNames[e.key]!.$1), widget.tenders[e.key]!.toStringAsFixed(2)])),
              validator: (v) => (v ?? '').trim().isEmpty || double.tryParse(v!.trim()) != null ? null : tr('Enter a number'),
              onChanged: (_) => setState(() {}),
            ),
            if (double.tryParse(e.value.text) != null) _Difference(MoneyField.read(e.value) - widget.tenders[e.key]!),
          ],
          if (_off) ...[
            Text(tr('Why is it over or short?'), style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(tr('A manager will see your answer.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            FilterChips<String?>(options: {for (final e in _reasons.entries) e.key: tr(e.value)}, selected: _reason, onSelected: (v) => setState(() => _reason = v)),
          ],
          TextFormField(controller: _note, maxLength: 200, decoration: InputDecoration(labelText: _reason == 'OTHER' ? tr('Note (needed)') : tr('Note (optional)'), counterText: '')),
        ],
      );
}
