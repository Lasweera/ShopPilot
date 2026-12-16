import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// Asks before something that can't be undone. True when the user agrees.
Future<bool> confirmDestructive(BuildContext context, {required String title, required String message, required String action}) async {
  final agreed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(tr('Cancel'))),
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(action, style: const TextStyle(color: AppColors.danger))),
      ],
    ),
  );
  return agreed == true;
}
