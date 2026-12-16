import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/csv.dart';

/// An empty file with the right headings and one example row, to fill in and paste back.
class TemplateButtons extends StatelessWidget {
  final String label;
  final String file;
  final List<List<Object?>> rows;
  const TemplateButtons({super.key, required this.label, required this.file, required this.rows});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
          Text(label),
          TextButton.icon(onPressed: () => exportXlsx(context, file, rows), icon: const Icon(LucideIcons.fileSpreadsheet, size: 16), label: const Text('XLSX')),
          TextButton.icon(onPressed: () => exportCsv(context, file, rows), icon: const Icon(LucideIcons.fileText, size: 16), label: const Text('CSV')),
        ]),
      );
}
