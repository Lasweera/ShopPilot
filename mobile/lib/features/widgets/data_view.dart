import 'package:flutter/material.dart';
import 'app_card.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

class TableColumn<T> {
  final String label;
  final Widget Function(T item) cell;
  final int flex;
  final bool numeric;
  const TableColumn(this.label, this.cell, {this.flex = 2, this.numeric = false});
}

/// A table where there's room for one, a list of cards on a phone.
class AppDataView<T> extends StatelessWidget {
  final List<T> items;
  final List<TableColumn<T>> columns;
  final Widget Function(T item) card;
  final void Function(T item)? onTap;
  final String? noMatches;

  AppDataView({super.key, required this.items, required this.columns, required this.card, this.onTap, this.noMatches});

  Widget _cells(List<Widget> children) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: AppSpace.md),
        child: Row(children: [
          for (var i = 0; i < columns.length; i++)
            Expanded(
              flex: columns[i].flex,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                child: Align(alignment: columns[i].numeric ? Alignment.centerRight : Alignment.centerLeft, child: children[i]),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    // Room at the bottom so the last row clears an add button.
    const padding = EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 88);
    if (items.isEmpty) {
      return ListView(padding: padding, children: [Center(child: Text(noMatches ?? tr('Nothing matches'), style: const TextStyle(color: AppColors.muted)))]);
    }
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < AppBreakpoints.table) {
        return ListView.separated(
          padding: padding,
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: AppSpace.sm),
          itemBuilder: (_, i) => card(items[i]),
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 88),
        child: Align(
          alignment: Alignment.topCenter,
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ColoredBox(
                color: AppColors.surfaceAlt,
                child: _cells([for (final c in columns) Text(c.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted))]),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (_, i) => InkWell(
                    onTap: onTap == null ? null : () => onTap!(items[i]),
                    child: DefaultTextStyle.merge(
                      style: const TextStyle(fontSize: 14, fontFeatures: tabularFigures),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      child: _cells([for (final c in columns) c.cell(items[i])]),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
    });
  }
}
