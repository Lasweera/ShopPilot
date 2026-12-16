import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// Runs [action], and each time the server says a manager has to allow something
/// first, asks for it and tries again. Returns null if the cashier gives up.
Future<T?> withApproval<T>(BuildContext context, Future<T> Function(List<String> approvalIds) action) async {
  final ids = <String>[];
  while (true) {
    try {
      return await action(ids);
    } on ApiException catch (e) {
      if (e.approvalType == null || ids.length >= 6 || !context.mounted) rethrow;
      final id = await showDialog<String>(context: context, barrierDismissible: false, builder: (_) => _AskManager(reason: e.message, type: e.approvalType!, amount: e.approvalAmount));
      if (id == null) return null;
      ids.add(id);
    }
  }
}

class _AskManager extends StatefulWidget {
  final String reason;
  final String type;
  final double amount;
  const _AskManager({required this.reason, required this.type, required this.amount});

  @override
  State<_AskManager> createState() => _AskManagerState();
}

class _AskManagerState extends State<_AskManager> {
  final _note = TextEditingController();
  Timer? _poll;
  String? _requestId;
  String? _message;
  bool _sending = false;

  @override
  void dispose() {
    _poll?.cancel();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _message = null;
    });
    final api = context.read<ApiClient>();
    try {
      final note = _note.text.trim();
      final request = await api.post('/approvals', body: {'type': widget.type, 'amount': widget.amount, 'summary': '${widget.reason} (${widget.amount.toStringAsFixed(2)})${note.isEmpty ? '' : ': $note'}'});
      if (!mounted) return;
      setState(() => _requestId = request['id'] as String);
      _poll = Timer.periodic(const Duration(seconds: 3), (_) => _check(api));
    } catch (e) {
      if (mounted) setState(() => _message = e is ApiException ? e.message : tr('Could not reach the server.'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _check(ApiClient api) async {
    try {
      final request = await api.get('/approvals/$_requestId');
      if (!mounted || _poll == null) return;
      if (request['status'] == 'APPROVED') {
        _poll!.cancel();
        _poll = null;
        Navigator.of(context).pop(_requestId);
      } else if (request['status'] == 'REJECTED') {
        _poll!.cancel();
        _poll = null;
        setState(() {
          _requestId = null;
          _message = tr('{0} said no.', [request['decidedBy'] ?? 'A manager']);
        });
      }
    } catch (_) {
      // try again on the next tick
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('A manager has to allow this')),
      content: SizedBox(
        width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${widget.reason}.'),
          const SizedBox(height: AppSpace.md),
          if (_requestId == null)
            TextField(controller: _note, maxLength: 150, decoration: InputDecoration(labelText: tr('Why? (optional)'), counterText: ''))
          else
            Row(children: [
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: AppSpace.md),
              Expanded(child: Text(tr('Waiting for a manager to answer on their phone or computer…'))),
            ]),
          if (_message != null) Padding(padding: const EdgeInsets.only(top: AppSpace.sm), child: Text(_message!, style: const TextStyle(color: AppColors.danger))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        if (_requestId == null) ElevatedButton(onPressed: _sending ? null : _send, child: Text(tr('Ask a manager'))),
      ],
    );
  }
}
