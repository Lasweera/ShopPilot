import 'package:flutter/material.dart';
import '../../core/api/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// Opens [builder] as a bottom sheet. True when it saved something.
Future<bool> showFormSheet(BuildContext context, WidgetBuilder builder) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card))),
    builder: builder,
  );
  return saved == true;
}

/// A title, fields and a Save button. Keeps the sheet open and shows why when
/// saving fails.
class FormSheet extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String? action;
  final List<Widget> children;
  final Future<void> Function() onSave;

  FormSheet({super.key, required this.title, this.subtitle, this.action, required this.children, required this.onSave});

  @override
  State<FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<FormSheet> {
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : tr('Could not reach the server. Try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            if (widget.subtitle != null) Text(widget.subtitle!, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            const SizedBox(height: AppSpace.lg),
            for (final child in widget.children) Padding(padding: const EdgeInsets.only(bottom: AppSpace.md), child: child),
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: AppSpace.sm), child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
            ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? tr('Saving…') : widget.action ?? tr('Save'))),
          ]),
        ),
      ),
    );
  }
}

/// A money amount; [min] is the smallest allowed.
class MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final double min;
  final double? max;
  final ValueChanged<String>? onChanged;

  const MoneyField({super.key, required this.controller, required this.label, this.min = 0.01, this.max, this.onChanged});

  static double read(TextEditingController c) => ((double.tryParse(c.text.trim()) ?? 0) * 100).round() / 100;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        onChanged: onChanged,
        validator: (v) {
          final n = double.tryParse((v ?? '').trim());
          if (n == null || n < min) return min > 0 ? tr('Enter an amount above 0') : tr('Enter an amount');
          if (max != null && n > max!) return tr('No more than {0}', [max!.toStringAsFixed(2)]);
          return null;
        },
      );
}

String shortDate(DateTime d) {
  final t = d.toLocal();
  return '${t.day}/${t.month}/${t.year}';
}

String shortDateTime(DateTime d) {
  final t = d.toLocal();
  return '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
