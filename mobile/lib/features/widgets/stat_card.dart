import 'package:flutter/material.dart';
import 'app_card.dart';
import '../../core/theme/app_theme.dart';

/// One headline number, optionally with a comparison underneath.
class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final String? note;
  final Color noteColor;
  final VoidCallback? onTap;

  const StatCard({super.key, required this.label, required this.value, this.note, this.noteColor = AppColors.muted, this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted), maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: AppSpace.xs),
          FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, fontFeatures: tabularFigures))),
          if (note != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(note!, style: TextStyle(fontSize: 12, color: noteColor), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ],
      ),
    );
  }
}

/// Cards side by side, as many across as fit, each sized to its content.
class CardRow extends StatelessWidget {
  final List<Widget> children;
  final double minWidth;
  const CardRow({super.key, required this.children, this.minWidth = 160});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = (constraints.maxWidth / minWidth).floor().clamp(1, children.length);
      final width = (constraints.maxWidth - AppSpace.md * (columns - 1)) / columns;
      return Wrap(spacing: AppSpace.md, runSpacing: AppSpace.md, children: [for (final c in children) SizedBox(width: width, child: c)]);
    });
  }
}
