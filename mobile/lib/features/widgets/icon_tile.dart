import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// A small square holding an icon or a first letter. Neutral unless it's
/// reporting a status.
class IconTile extends StatelessWidget {
  final Color color;
  final IconData? icon;
  final String text;
  final double size;

  const IconTile({super.key, this.color = AppColors.muted, this.icon, this.text = '', this.size = 40});

  @override
  Widget build(BuildContext context) {
    final label = text.trim();
    final neutral = color == AppColors.muted;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: neutral ? AppColors.surfaceAlt : color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(AppRadius.control)),
      child: icon != null
          ? Icon(icon, color: color, size: size * 0.5)
          : Text(label.isEmpty ? '?' : label.characters.first.toUpperCase(), style: TextStyle(color: color, fontSize: size * 0.4, fontWeight: FontWeight.w600)),
    );
  }
}
