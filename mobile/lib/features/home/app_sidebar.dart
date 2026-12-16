import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'destinations.dart';
import '../../core/models/business.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// Desktop navigation. Collapses to icons, each with a tooltip.
class AppSidebar extends StatelessWidget {
  final Business? business;
  final List<Destination> destinations;
  final Destination selected;
  final ValueChanged<Destination> onSelected;
  final bool collapsed;
  final VoidCallback onToggle;
  final int waiting;

  const AppSidebar({super.key, required this.business, required this.destinations, required this.selected, required this.onSelected, required this.collapsed, required this.onToggle, this.waiting = 0});

  @override
  Widget build(BuildContext context) {
    final logo = business?.logoBase64;

    Widget item(IconData icon, String label, {bool active = false, int badge = 0, required VoidCallback onTap}) {
      final color = active ? AppColors.accent : AppColors.muted;
      final iconWidget = Badge(isLabelVisible: badge > 0, label: Text('$badge'), child: Icon(icon, size: 20, color: color));
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: 2),
        child: Tooltip(
          message: collapsed ? label : '',
          child: Material(
            color: active ? AppColors.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.control),
            child: Semantics(
              selected: active,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(AppRadius.control),
                child: SizedBox(
                  height: 40,
                  child: collapsed
                      ? Center(child: iconWidget)
                      : Row(children: [
                          const SizedBox(width: AppSpace.md),
                          iconWidget,
                          const SizedBox(width: AppSpace.md),
                          Expanded(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: active ? FontWeight.w600 : FontWeight.w500, color: active ? AppColors.accent : AppColors.ink))),
                        ]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: collapsed ? 72 : 248,
      color: AppColors.surface,
      child: Material(
        color: Colors.transparent,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.control),
                child: logo != null
                    ? Image.memory(base64Decode(logo), width: 36, height: 36, fit: BoxFit.cover)
                    : Container(width: 36, height: 36, color: AppColors.navy, child: const Icon(LucideIcons.store, color: Colors.white, size: 20)),
              ),
              if (!collapsed) ...[
                const SizedBox(width: AppSpace.md),
                Expanded(child: Text(business?.name ?? 'ShopPilot', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink))),
              ],
            ]),
          ),
          Expanded(
            child: ListView(children: [
              for (final d in destinations) item(d.icon, tr(d.label), active: d == selected, badge: d == Destination.sync ? waiting : 0, onTap: () => onSelected(d)),
            ]),
          ),
          item(collapsed ? LucideIcons.panelLeftOpen : LucideIcons.panelLeftClose, collapsed ? tr('Expand menu') : tr('Collapse menu'), onTap: onToggle),
          const SizedBox(height: AppSpace.md),
        ]),
      ),
    );
  }
}
