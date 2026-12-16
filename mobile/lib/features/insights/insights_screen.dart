import '../helpers/shelf_gap_page.dart';
import '../helpers/start_of_day_page.dart';
import '../helpers/product_card.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/centered_content.dart';
import 'insight_pages.dart';
import '../../core/i18n.dart';

/// Ask a question, see today's briefing, and open the things worth checking.
class InsightsScreen extends StatefulWidget {
  /// Asked as soon as the page opens, such as one that was spoken.
  final String? question;
  const InsightsScreen({super.key, this.question});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  final _question = TextEditingController();
  Map? _briefing;
  List<Map> _health = [];
  Map? _answer;
  bool _asking = false;
  String? _error;

  static List<String> get _examples => [tr('Which products made the most gross profit last month?'), tr('Sales this week'), tr('What should I reorder?'), tr('How much do customers owe?')];

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.question != null) WidgetsBinding.instance.addPostFrameCallback((_) => _ask(widget.question));
  }

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final api = context.read<ApiClient>();
      final briefing = await api.get('/insights/briefing', query: {'tzOffset': tzOffset}) as Map;
      final health = await api.get('/insights/health') as List;
      if (!mounted) return;
      setState(() {
        _briefing = briefing;
        _health = health.cast<Map>();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Connect to the internet to see the briefing.'));
    }
  }

  Future<void> _ask([String? example]) async {
    if (example != null) _question.text = example;
    final question = _question.text.trim();
    if (question.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _asking = true);
    Map answer;
    try {
      answer = await context.read<ApiClient>().post('/insights/ask', body: {'question': question, 'tzOffset': DateTime.now().timeZoneOffset.inMinutes}) as Map;
    } catch (e) {
      answer = {'answer': e is ApiException ? e.message : tr('Asking needs a connection.')};
    }
    if (mounted) {
      setState(() {
        _answer = answer;
        _asking = false;
      });
    }
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  Widget _title(String text) => Padding(padding: const EdgeInsets.only(bottom: AppSpace.sm), child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)));

  Widget _askCard() {
    final a = _answer;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title(tr('Ask about your business')),
        TextField(
          controller: _question,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _ask(),
          decoration: InputDecoration(
            hintText: tr('What did we sell yesterday?'),
            suffixIcon: _asking
                ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                : IconButton(tooltip: tr('Ask'), icon: const Icon(LucideIcons.send, size: 18), onPressed: _ask),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        if (a == null)
          Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
            for (final e in _examples) ActionChip(label: Text(e, overflow: TextOverflow.ellipsis), onPressed: () => _ask(e)),
          ])
        else ...[
          SelectableText('${a['answer']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          for (final f in ((a['figures'] as List?) ?? []).cast<Map>())
            Row(children: [Expanded(child: Text('${f['label']}')), const SizedBox(width: AppSpace.md), Text('${f['value']}')]),
          if ((a['period'] as String?)?.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.sm),
              child: Text(
                tr('Period: {0}. {1}{2}', [a['period'], a['definition'] ?? '', a['source'] == 'ai' ? tr(' Written by AI from your figures: check before acting.') : '']),
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => setState(() => _answer = null), child: Text(tr('Ask something else')))),
        ],
      ]),
    );
  }

  Widget _briefingCard(Map b) {
    final today = b['today'] as Map, yesterday = b['yesterday'] as Map;
    // Columns share the width; a long number shrinks and never breaks.
    Widget fit(String text, TextStyle? style, {Alignment at = Alignment.centerRight}) =>
        FittedBox(fit: BoxFit.scaleDown, alignment: at, child: Text(text, style: style));
    Widget cells(Widget a, Widget b, Widget c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Expanded(flex: 4, child: a), Expanded(flex: 3, child: b), const SizedBox(width: AppSpace.sm), Expanded(flex: 3, child: c)]),
        );
    Widget row(String label, String key) => cells(
          fit(label, null, at: Alignment.centerLeft),
          fit(toNum(today[key]).toStringAsFixed(2), const TextStyle(fontWeight: FontWeight.w600)),
          fit(toNum(yesterday[key]).toStringAsFixed(2), const TextStyle(color: AppColors.muted)),
        );
    final lines = [
      if (toNum(b['reorderCount']) > 0) tr('{0} to reorder: {1}', [b['reorderCount'], (b['reorder'] as List).join(', ')]),
      if (toNum(b['expiring']) > 0) tr('{0} batch(es) at risk of expiring', [b['expiring']]),
      for (final u in b['unusual'] as List) '$u',
    ];
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title(tr('Daily briefing')),
        cells(
          const SizedBox.shrink(),
          fit(tr('Today'), const TextStyle(fontSize: 12, color: AppColors.muted)),
          fit(tr('Yesterday'), const TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
        row(tr('Sales'), 'total'),
        row(tr('Gross profit'), 'grossProfit'),
        row(tr('Expenses'), 'expenses'),
        row(tr('Refunds'), 'refunds'),
        if (today['best'] != null) Text(tr('Best seller today: {0}', [today['best']])),
        if (lines.isNotEmpty) const Divider(),
        for (final l in lines) Text('• $l'),
      ]),
    );
  }

  Widget _healthCard() => AppCard(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _title(tr('Business health')),
          for (final h in _health)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                switch (h['status']) { 'good' => LucideIcons.circleCheck, 'watch' => LucideIcons.circleAlert, 'act' => LucideIcons.triangleAlert, _ => LucideIcons.circleHelp },
                color: switch (h['status']) { 'good' => AppColors.success, 'watch' => AppColors.warning, 'act' => AppColors.danger, _ => AppColors.muted },
              ),
              title: Text('${h['name']}: ${switch (h['status']) { 'good' => 'good', 'watch' => 'keep an eye on it', 'act' => 'needs action', _ => 'not enough data' }}'),
              subtitle: Text('${h['reason']} ${h['check']}'),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpace.md);
    Widget link(IconData icon, String title, String sub, Widget page) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(sub),
          trailing: const Icon(LucideIcons.chevronRight),
          onTap: () => _open(page),
        );
    return Scaffold(
      appBar: AppTopBar(title: tr('Shop helpers')),
      body: CenteredContent(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
            _askCard(),
            gap,
            if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.muted)),
            if (_briefing != null) _briefingCard(_briefing!),
            gap,
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                link(LucideIcons.sunrise, tr('Start of day'), tr('Checks before you open'), const StartOfDayPage()),
                link(LucideIcons.rows3, tr('Shelf gap finder'), tr('Count the shelf, see what to bring out'), const ShelfGapPage()),
                link(LucideIcons.scanSearch, tr('Look up a product'), tr('Price, stock, cost and history'), const LookupScreen()),
                link(LucideIcons.shoppingCart, tr('What to reorder'), tr('Suggested quantities and why'), const ReorderPage()),
                link(LucideIcons.snail, tr('Slow and dead stock'), tr('Money sitting on the shelf'), const SlowStockPage()),
                link(LucideIcons.calendarClock, tr('Expiry warnings'), tr('What may go to waste'), const ExpiryPage()),
                link(LucideIcons.flag, tr('Unusual activity'), tr('Discounts, refunds, stock and cash'), const AlertsPage()),
                link(LucideIcons.moon, tr('Close the day'), tr('Checklist and totals'), const DayClosePage()),
              ]),
            ),
            gap,
            if (_health.isNotEmpty) _healthCard(),
          ]),
        ),
      ),
    );
  }
}
