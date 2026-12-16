import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

class SearchField extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  const SearchField({super.key, required this.hint, required this.onChanged, this.controller, this.autofocus = false, this.onSubmitted});

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(LucideIcons.search, size: 18, color: AppColors.muted)),
      );
}

/// A row of single-choice filters.
class FilterChips<T> extends StatelessWidget {
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;
  const FilterChips({super.key, required this.options, required this.selected, required this.onSelected});

  /// Wraps onto a second line on a narrow screen, so no choice is hidden.
  @override
  Widget build(BuildContext context) => Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
        for (final e in options.entries) ChoiceChip(label: Text(tr(e.value)), selected: selected == e.key, onSelected: (_) => onSelected(e.key)),
      ]);
}
