import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/form_sheet.dart';
import '../widgets/states.dart';
import '../../core/i18n.dart';

/// What cashiers are waiting on a manager for. Refreshes itself while open.
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  List<Map<String, dynamic>>? _requests;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await context.read<ApiClient>().get('/approvals/pending') as List;
      if (mounted) {
        setState(() {
          _requests = [for (final r in rows) Map<String, dynamic>.from(r)];
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('Approvals need a connection.'));
    }
  }

  Future<void> _decide(String id, bool approve) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<ApiClient>().post('/approvals/$id/decide', body: {'approve': approve});
      messenger.showSnackBar(SnackBar(content: Text(approve ? tr('Approved') : tr('Refused'))));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final requests = _requests;
    return Scaffold(
      appBar: AppTopBar(title: tr('Approvals')),
      body: requests == null
          ? (_error != null ? ErrorState(message: _error!, onRetry: _load) : const LoadingState())
          : requests.isEmpty
              ? Center(child: Text(tr('Nothing is waiting for you'), style: const TextStyle(color: AppColors.muted)))
              : ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                  for (final r in requests)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.md),
                      child: AppCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text(r['summary'], style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${r['requestedBy']} · ${shortDateTime(DateTime.parse(r['createdAt']))}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                          const SizedBox(height: AppSpace.md),
                          Row(children: [
                            Expanded(child: OutlinedButton(onPressed: () => _decide(r['id'], false), child: Text(tr('Refuse')))),
                            const SizedBox(width: AppSpace.sm),
                            Expanded(child: ElevatedButton(onPressed: () => _decide(r['id'], true), child: Text(tr('Approve')))),
                          ]),
                        ]),
                      ),
                    ),
                ]),
    );
  }
}
