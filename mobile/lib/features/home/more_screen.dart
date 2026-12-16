import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'destinations.dart';
import '../auth/auth_provider.dart';
import '../widgets/app_card.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/icon_tile.dart';
import '../widgets/offline_banner.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/sync_service.dart';
import '../../core/session_reset.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

/// The places that don't fit the bottom bar.
class MoreScreen extends StatelessWidget {
  final List<Destination> destinations;
  final void Function(Destination) open;
  const MoreScreen({super.key, required this.destinations, required this.open});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final online = context.watch<ConnectivityProvider>().isOnline;
    final sync = context.watch<SyncService>();
    final role = auth.role;
    final waiting = sync.pendingCount + sync.failedCount;
    final name = (auth.currentUser?['name'] as String?) ?? '';
    final avatar = auth.currentUser?['avatarBase64'] as String?;

    Widget row(IconData icon, String label, VoidCallback onTap, {int badge = 0, Color color = AppColors.muted}) => ListTile(
          leading: Badge(isLabelVisible: badge > 0, label: Text('$badge'), child: IconTile(icon: icon, color: color)),
          title: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
          trailing: const Icon(LucideIcons.chevronRight, size: 18, color: AppColors.faint),
          onTap: onTap,
        );

    return Scaffold(
      appBar: AppTopBar(title: tr('More')),
      body: Column(children: [
        const OfflineBanner(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.lg),
            children: [
              AppCard(
                onTap: () => open(Destination.settings),
                child: Row(children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.navy,
                    backgroundImage: avatar != null ? MemoryImage(base64Decode(avatar)) : null,
                    child: avatar == null ? Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)) : null,
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name.isEmpty ? tr('Account') : name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                      Text('${roleLabel(role)} · ${online ? tr('Online') : tr('Offline')}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  const Icon(LucideIcons.chevronRight, size: 18, color: AppColors.faint),
                ]),
              ),
              const SizedBox(height: AppSpace.md),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                child: Column(children: [
                  for (final d in destinations) row(d.icon, tr(d.label), () => open(d), badge: d == Destination.sync ? waiting : 0),
                  const Divider(),
                  row(LucideIcons.logOut, tr('Log out'), () => attemptLogout(context), color: AppColors.danger),
                ]),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}
