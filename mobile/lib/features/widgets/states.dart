import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'empty_state.dart';
import '../../core/i18n.dart';

class LoadingState extends StatelessWidget {
  const LoadingState({super.key});

  @override
  Widget build(BuildContext context) => Center(child: CircularProgressIndicator(semanticsLabel: tr('Loading')));
}

class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorState({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => EmptyState(
        icon: LucideIcons.cloudOff,
        title: tr('Could not load this'),
        message: message,
        action: OutlinedButton(onPressed: onRetry, child: Text(tr('Try again'))),
      );
}
