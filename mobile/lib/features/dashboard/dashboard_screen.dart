import '../../core/format.dart';
import 'setup_card.dart';
import '../../core/models/numbers.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'dashboard_provider.dart';
import '../home/destinations.dart';
import '../orders/order_history_provider.dart';
import '../pos/checkout_dialog.dart' show paymentMethodLabels;
import '../widgets/app_card.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/offline_banner.dart';
import '../widgets/stat_card.dart';
import '../widgets/states.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class DashboardScreen extends StatefulWidget {
  final void Function(Destination) open;
  const DashboardScreen({super.key, required this.open});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final history = context.read<OrderHistoryProvider>().loadCompleted();
    await context.read<DashboardProvider>().load();
    await history;
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<DashboardProvider>();
    final today = data.today;

    return Scaffold(
      appBar: AppTopBar(title: tr('Dashboard'), actions: [
        TextButton.icon(onPressed: () => widget.open(Destination.pos), icon: const Icon(LucideIcons.plus, size: 16), label: Text(tr('New sale'))),
      ]),
      body: Column(children: [
        const OfflineBanner(),
        Expanded(
          child: today == null
              ? data.error != null
                  ? ErrorState(message: data.error!, onRetry: _load)
                  : const LoadingState()
              : RefreshIndicator(onRefresh: _load, child: _content(data, today)),
        ),
      ]),
    );
  }

  Widget _content(DashboardProvider data, DaySales today) {
    final yesterday = data.yesterday;
    String money(double v) => AppFormat.money(v);
    String plural(int n) => tr(n == 1 ? '{0} item' : '{0} items', [n]);

    StatCard card(String label, String value, num now, num? before) {
      var note = tr('No sales yesterday');
      var color = AppColors.muted;
      if (before != null && before != 0) {
        final change = ((now - before) / before * 100).round();
        note = change == 0 ? tr('Same as yesterday') : tr('{0}{1}% vs yesterday', [change > 0 ? '+' : '', change]);
        if (change != 0) color = change > 0 ? AppColors.success : AppColors.danger;
      }
      return StatCard(label: label, value: value, note: note, noteColor: color, onTap: () => widget.open(Destination.reports));
    }

    final sales = context.watch<OrderHistoryProvider>();
    final recent = [
      for (final s in sales.localPendingSales) (title: tr('{0} · waiting to sync', [plural(s.items.length)]), time: s.createdAt, total: s.total),
      for (final o in sales.orders) (title: plural(o.itemCount), time: o.createdAt, total: o.total),
    ].take(5).toList();
    String when(DateTime d) {
      final t = d.toLocal();
      return '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }

    final sections = <Widget>[
      _Section(title: tr('Last 7 days'), onViewAll: () => widget.open(Destination.reports), child: _WeekChart(week: data.week)),
      _Section(
        title: tr('Recent transactions'),
        onViewAll: () => widget.open(Destination.history),
        empty: tr('No sales yet'),
        rows: [for (final r in recent) (r.title, when(r.time), money(r.total))],
      ),
      _Section(
        title: tr('Low stock'),
        onViewAll: () => widget.open(Destination.inventory),
        empty: tr('Nothing is running low'),
        rows: [for (final b in data.lowStock.take(5)) (b.itemName, '', b.stock == 0 ? tr('Out of stock') : tr('{0} left', [fmtQty(b.stock)]))],
      ),
      _Section(
        title: tr('Expiring in 7 days'),
        onViewAll: () => widget.open(Destination.inventory),
        empty: tr('Nothing is about to expire'),
        rows: [for (final b in data.expiringSoon.take(5)) (b.itemName, tr('Batch {0}', [b.batchNumber]), b.expireDate == null ? '' : '${b.expireDate!.day}/${b.expireDate!.month}')],
      ),
      _Section(
        title: tr('Payments today'),
        empty: tr('No payments today'),
        rows: [for (final e in today.byMethod.entries) (tr(paymentMethodLabels[e.key] ?? e.key), '', money(e.value))],
      ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final two = constraints.maxWidth >= 860;
      final padding = two ? AppSpace.xl : AppSpace.lg;
      final inner = constraints.maxWidth - padding * 2;
      final width = two ? (inner - AppSpace.md) / 2 : inner;
      return ListView(
        padding: EdgeInsets.all(padding),
        children: [
          if (data.error != null) ...[
            Text(tr('Showing the last figures loaded. {0}', [data.error]), style: const TextStyle(color: AppColors.warning, fontSize: 13)),
            const SizedBox(height: AppSpace.md),
          ],
          SetupCard(open: widget.open),
          CardRow(children: [
            today.refunds > 0
                ? StatCard(label: tr('Sales today'), value: money(today.net), note: tr('After {0} refunded', [money(today.refunds)]), onTap: () => widget.open(Destination.reports))
                : card(tr('Sales today'), money(today.revenue), today.revenue, yesterday?.net),
            if (data.grossProfit != null) StatCard(label: tr('Gross profit today'), value: money(data.grossProfit!), onTap: () => widget.open(Destination.reports)),
            card(tr('Transactions'), '${today.count}', today.count, yesterday?.count),
            card(tr('Average sale'), money(today.average), today.average, yesterday?.average),
            StatCard(label: tr('Discounts today'), value: money(today.discount), note: tr('Line and bill'), onTap: () => widget.open(Destination.reports)),
          ]),
          const SizedBox(height: AppSpace.md),
          Wrap(spacing: AppSpace.md, runSpacing: AppSpace.md, children: [for (final s in sections) SizedBox(width: width, child: s)]),
        ],
      );
    });
  }
}

class _Section extends StatelessWidget {
  final String title;
  final VoidCallback? onViewAll;
  final Widget? child;
  final List<(String, String, String)> rows;
  final String empty;
  const _Section({required this.title, this.onViewAll, this.child, this.rows = const [], this.empty = ''});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          if (onViewAll != null) TextButton(onPressed: onViewAll, child: Text(tr('View all'))),
        ]),
        const SizedBox(height: AppSpace.sm),
        if (child != null)
          child!
        else if (rows.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: AppSpace.md), child: Text(empty, style: const TextStyle(color: AppColors.muted)))
        else
          for (final (name, detail, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    if (detail.isNotEmpty) Text(detail, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
                const SizedBox(width: AppSpace.sm),
                Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFeatures: tabularFigures)),
              ]),
            ),
      ]),
    );
  }
}

/// Seven bars of daily sales. Today is the solid one.
class _WeekChart extends StatelessWidget {
  final List<DaySales> week;
  const _WeekChart({required this.week});

  @override
  Widget build(BuildContext context) {
    final top = week.fold<double>(0, (m, d) => d.net > m ? d.net : m);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final d in week)
          Expanded(
            child: Tooltip(
              message: '${d.day.day}/${d.day.month}: ${d.net.toStringAsFixed(2)}',
              child: Column(children: [
                Container(
                  height: top == 0 ? 2 : (d.net / top * 120).clamp(2, 120).toDouble(),
                  margin: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                  decoration: BoxDecoration(
                    color: d == week.last ? AppColors.accent : AppColors.accent.withValues(alpha: 0.35),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                FittedBox(child: Text(tr(_weekdays[d.day.weekday - 1]), style: const TextStyle(fontSize: 12, color: AppColors.muted))),
              ]),
            ),
          ),
      ],
    );
  }
}
