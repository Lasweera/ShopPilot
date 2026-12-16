import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../home/destinations.dart';
import '../widgets/app_card.dart';
import '../../core/i18n.dart';

/// A new shop's first steps. Gone once everything required is done, and simply
/// absent when the server can't be asked.
class SetupCard extends StatefulWidget {
  final void Function(Destination) open;
  const SetupCard({super.key, required this.open});

  @override
  State<SetupCard> createState() => _SetupCardState();
}

class _SetupCardState extends State<SetupCard> {
  List<Map> _steps = [];

  static const _where = {
    'details': Destination.settings,
    'money': Destination.settings,
    'products': Destination.products,
    'stock': Destination.inventory,
    'sale': Destination.pos,
    'staff': Destination.employees,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final steps = await context.read<ApiClient>().get('/insights/setup') as List;
      if (mounted) setState(() => _steps = steps.cast<Map>());
    } catch (_) {
      // nothing to show
    }
  }

  @override
  Widget build(BuildContext context) {
    final required = _steps.where((s) => s['key'] != 'staff');
    if (required.every((s) => s['done'] == true)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Finish setting up ({0} of {1})', [required.where((s) => s['done'] == true).length, required.length]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          for (final s in _steps)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(s['done'] == true ? LucideIcons.circleCheck : LucideIcons.circle, color: s['done'] == true ? AppColors.success : AppColors.muted),
              title: Text('${s['label']}'),
              onTap: s['done'] == true ? null : () => widget.open(_where[s['key']]!),
            ),
        ]),
      ),
    );
  }
}
