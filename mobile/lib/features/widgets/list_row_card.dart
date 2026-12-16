import 'package:flutter/material.dart';
import 'app_card.dart';
import 'icon_tile.dart';
import '../../core/theme/app_theme.dart';

class ListRowCard extends StatelessWidget {
  /// Shows the first letter of [title] when there's no icon.
  final IconData? icon;
  final Color? color;
  final String? mark;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const ListRowCard({super.key, required this.title, this.icon, this.color, this.mark, this.subtitle, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          IconTile(color: color ?? AppColors.muted, icon: icon, text: mark ?? title),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: const TextStyle(color: AppColors.muted, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// The amount or count at the end of a row.
class RowValue extends StatelessWidget {
  final String text;
  final Color color;
  const RowValue(this.text, {super.key, this.color = AppColors.ink});

  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color, fontFeatures: tabularFigures));
}
