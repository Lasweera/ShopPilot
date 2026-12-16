import 'package:flutter/material.dart';
import '../../core/i18n.dart';
import '../../core/offline/local_database.dart';
import '../../core/theme/app_theme.dart';

/// "Last done: date" for a time kept on this device.
class LastTime extends StatelessWidget {
  final String cacheKey;
  final String label;
  final String never;
  const LastTime({super.key, required this.cacheKey, required this.label, required this.never});

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: LocalDatabase.getCache(cacheKey),
        builder: (_, snapshot) {
          if (snapshot.connectionState != ConnectionState.done || snapshot.hasError) return const SizedBox.shrink();
          final t = DateTime.tryParse(snapshot.data ?? '');
          String two(int n) => n.toString().padLeft(2, '0');
          return Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Text(t == null ? tr(never) : tr(label, ['${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}']), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          );
        },
      );
}
