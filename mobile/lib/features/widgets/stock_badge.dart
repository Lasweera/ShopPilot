import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'status_pill.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// The server's low-stock report uses the same limit.
const lowStockLimit = 10;

class StockBadge extends StatelessWidget {
  final double quantity;
  final double? limit;
  const StockBadge(this.quantity, {this.limit, super.key});

  @override
  Widget build(BuildContext context) {
    if (quantity <= 0) return StatusPill(label: tr('Out of stock'), color: AppColors.danger, icon: LucideIcons.circleAlert);
    if (quantity <= (limit ?? lowStockLimit)) return StatusPill(label: tr('Low stock'), color: AppColors.warning, icon: LucideIcons.triangleAlert);
    return StatusPill(label: tr('In stock'), color: AppColors.success, icon: LucideIcons.check);
  }
}
