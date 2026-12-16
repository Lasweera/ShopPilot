import 'dart:async';
import 'dart:convert';
import '../../core/offline/local_database.dart';
import '../../core/models/numbers.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/csv.dart';
import '../../core/pdf.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/centered_content.dart';
import '../widgets/search_field.dart';
import '../widgets/stat_card.dart';
import '../widgets/states.dart';
import 'report_data.dart';
import '../../core/i18n.dart';

/// Every report: pick one, pick the dates, read it or export it.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  static Map<String, String> get _ranges => {'today': tr('Today'), '7': tr('7 days'), '30': tr('30 days'), 'all': tr('All time'), 'custom': tr('Custom')};
  String _range = '30';
  DateTime? _from;
  DateTime? _to;
  String _report = 'overview';
  Map<String, dynamic>? _data;
  final Map<String, dynamic> _extra = {};
  String? _error;
  bool _loading = true;
  int _request = 0;
  // Set when the server can't be reached: when the figures shown were last fetched, or '' if never.
  String? _savedAt;
  // Sales made on this device that the server doesn't have yet, within the dates chosen.
  int _unsentCount = 0;
  double _unsentTotal = 0;

  String get _cacheKey => 'report:$_report:$_range';

  Future<void> _readUnsent(int request) async {
    try {
      var count = 0, total = 0.0;
      for (final s in await LocalDatabase.readLocalSales()) {
        final at = DateTime.tryParse('${s['createdAt']}')?.toLocal();
        if (at != null && _from != null && at.isBefore(_from!)) continue;
        if (at != null && _to != null && !at.isBefore(DateTime(_to!.year, _to!.month, _to!.day + 1))) continue;
        count++;
        total += toNum(s['total']);
      }
      if (!mounted || request != _request) return;
      setState(() {
        _unsentCount = count;
        _unsentTotal = total;
      });
    } catch (_) {
      // no local store to read
    }
  }

  @override
  void initState() {
    super.initState();
    _from = _daysAgo(29);
    _to = _daysAgo(0);
    _load();
  }

  static DateTime _daysAgo(int n) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day - n);
  }

  Future<void> _load() async {
    final api = context.read<ApiClient>();
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _savedAt = null;
    });
    unawaited(_readUnsent(request));
    try {
      final query = {
        'tzOffset': '${DateTime.now().timeZoneOffset.inMinutes}',
        if (_from != null) 'from': _from!.toUtc().toIso8601String(),
        if (_to != null) 'to': DateTime(_to!.year, _to!.month, _to!.day + 1).subtract(const Duration(milliseconds: 1)).toUtc().toIso8601String(),
      };
      final data = Map<String, dynamic>.from(await api.get('/reports/analysis', query: query));
      final extra = <String, dynamic>{};
      if (_report == 'balances') extra.addAll(Map<String, dynamic>.from(await api.get('/reports/balances')));
      if (_report == 'inventory') {
        extra['value'] = await api.get('/reports/valuation');
        extra['low'] = await api.get('/reports/low-stock');
      }
      if (_range != 'custom') {
        unawaited(LocalDatabase.setCache(_cacheKey, jsonEncode({'at': DateTime.now().toIso8601String(), 'data': data, 'extra': extra})).catchError((_) {}));
      }
      if (!mounted || request != _request) return;
      setState(() {
        _data = data;
        _extra
          ..clear()
          ..addAll(extra);
        _loading = false;
      });
    } catch (e) {
      if (e is! ApiException || (e.isRetryable && e.statusCode != 401)) {
        Map<String, dynamic>? saved;
        try {
          final raw = _range == 'custom' ? null : await LocalDatabase.getCache(_cacheKey);
          if (raw != null) saved = Map<String, dynamic>.from(jsonDecode(raw));
        } catch (_) {
          // nothing kept
        }
        if (!mounted || request != _request) return;
        setState(() {
          _loading = false;
          _savedAt = saved == null ? '' : '${saved['at']}';
          _data = saved == null ? null : Map<String, dynamic>.from(saved['data']);
          _extra.clear();
          if (saved != null) _extra.addAll(Map<String, dynamic>.from(saved['extra']));
        });
        return;
      }
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  Future<void> _pickRange(String key) async {
    DateTime? from, to = _daysAgo(0);
    if (key == 'custom') {
      final picked = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: to);
      if (picked == null || !mounted) return;
      from = picked.start;
      to = picked.end;
    } else if (key == 'all') {
      to = null;
    } else {
      from = _daysAgo(key == 'today' ? 0 : int.parse(key) - 1);
    }
    setState(() {
      _range = key;
      _from = from;
      _to = to;
    });
    await _load();
  }

  String get _period {
    String d(DateTime x) => x.toIso8601String().substring(0, 10);
    return _from == null ? tr('All time') : '${d(_from!)} to ${d(_to!)}';
  }

  Future<void> _export(String format, Report report) async {
    final title = '${reportNames[_report]} report';
    final name = 'report-$_report';
    if (format == 'xlsx') {
      await exportXlsx(context, name, [
        [title, _period],
        [],
        ...report.sheet,
      ], sheetName: reportNames[_report]!);
    } else if (format == 'csv') {
      await exportCsv(context, name, [
        [title, _period],
        [],
        ...report.sheet,
      ]);
    } else {
      // A PDF can only hold English letters.
      final bytes = inEnglish(() {
        final r = buildReport(_report, _data!, _extra);
        return tablePdf(title, [_period, for (final (l, v) in r.figures) '$l: $v'], r.header, r.rows);
      });
      await savePdf(context, name, bytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _data == null || _loading ? null : buildReport(_report, _data!, _extra);
    return Scaffold(
      appBar: AppTopBar(title: tr('Reports'), actions: [
        if (report != null)
          PopupMenuButton<String>(
            tooltip: tr('Export'),
            icon: const Icon(LucideIcons.download),
            onSelected: (v) => _export(v, report),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'xlsx', child: Text(tr('Excel (XLSX)'))),
              PopupMenuItem(value: 'csv', child: Text(tr('Spreadsheet (CSV)'))),
              const PopupMenuItem(value: 'pdf', child: Text('PDF')),
            ],
          ),
      ]),
      body: CenteredContent(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
            FilterChips<String>(options: _ranges, selected: _range, onSelected: _pickRange),
            const SizedBox(height: AppSpace.sm),
            DropdownButtonFormField<String>(
              initialValue: _report,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Report')),
              items: [for (final e in reportNames.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))],
              onChanged: (v) {
                setState(() => _report = v!);
                if (v == 'balances' || v == 'inventory') _load();
              },
            ),
            const SizedBox(height: AppSpace.lg),
            if (_savedAt != null || _unsentCount > 0) ...[_offlineNote(), const SizedBox(height: AppSpace.lg)],
            if (_savedAt == '')
              const SizedBox.shrink()
            else if (_error != null)
              SizedBox(height: 320, child: ErrorState(message: _error!, onRetry: _load))
            else if (report == null)
              const SizedBox(height: 320, child: LoadingState())
            else
              ..._body(report),
          ]),
        ),
      ),
    );
  }

  Widget _offlineNote() {
    final at = DateTime.tryParse(_savedAt ?? '');
    String two(int n) => n.toString().padLeft(2, '0');
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(LucideIcons.cloudOff, size: 20, color: AppColors.warning),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (at != null) Text(tr('No connection. These figures are from {0}.', ['${two(at.day)}/${two(at.month)} ${two(at.hour)}:${two(at.minute)}'])),
            if (_savedAt == '') Text(tr('No connection, and this report has not been opened on this device before.')),
            Text(_unsentCount == 0 ? tr('No sales on this device are waiting to sync for these dates.') : tr('Not included yet: {0} sales on this device waiting to sync, {1} in total.', [_unsentCount, _unsentTotal.toStringAsFixed(2)]), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          ]),
        ),
      ]),
    );
  }

  List<Widget> _body(Report report) {
    const muted = TextStyle(color: AppColors.muted, fontSize: 12);
    return [
      if (report.figures.isNotEmpty) ...[
        CardRow(children: [for (final (label, value) in report.figures) StatCard(label: label, value: value)]),
        const SizedBox(height: AppSpace.lg),
      ],
      if (report.header.isNotEmpty)
        if (report.rows.isEmpty)
          Padding(padding: const EdgeInsets.all(AppSpace.xl), child: Center(child: Text(tr('Nothing to show for these dates'), style: const TextStyle(color: AppColors.muted))))
        else
          AppCard(padding: EdgeInsets.zero, child: _Table(header: report.header, rows: report.rows)),
      if (report.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: AppSpace.sm), child: Text(report.note, style: muted)),
    ];
  }
}

/// A table where there is room for one, a list where there isn't.
class _Table extends StatelessWidget {
  final List<String> header;
  final List<List<String>> rows;
  const _Table({required this.header, required this.rows});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      const figures = TextStyle(fontFeatures: tabularFigures);
      if (constraints.maxWidth < 600) {
        return Column(children: [
          for (final r in rows)
            ListTile(
              dense: true,
              title: Text(r[0], style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: r.length > 2 ? Text([for (var i = 1; i < r.length; i++) if (i != 2) '${header[i]} ${r[i]}'].join(' · ')) : null,
              // The third column is usually the money, so it gets the right edge.
              trailing: Text(r.length > 2 ? r[2] : r[1], style: figures.copyWith(fontWeight: FontWeight.w600)),
            ),
        ]);
      }
      Widget line(List<String> cells, {bool head = false}) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.sm),
            child: Row(children: [
              for (var i = 0; i < cells.length; i++)
                Expanded(
                  flex: i == 0 ? 3 : 2,
                  child: Text(cells[i], textAlign: i == 0 ? TextAlign.left : TextAlign.right, style: head ? const TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w600) : figures.copyWith(fontSize: 13)),
                ),
            ]),
          );
      return Column(children: [
        line(header, head: true),
        const Divider(height: 1),
        for (final r in rows) line(r),
      ]);
    });
  }
}
