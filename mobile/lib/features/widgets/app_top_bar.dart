import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../auth/auth_provider.dart';
import '../settings/settings_screen.dart';
import '../sync/sync_status_screen.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/sync_service.dart';
import '../../core/session_reset.dart';
import '../../core/theme/app_theme.dart';
import '../../core/voice.dart';
import '../voice/voice_button.dart';
import '../../core/i18n.dart';

/// Page title and actions. On a desktop it also shows the connection and who
/// is signed in.
class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final List<Widget> actions;
  const AppTopBar({super.key, required this.title, this.actions = const []});

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= AppBreakpoints.desktop;
    return AppBar(
      title: Text(title),
      actions: [
        ...actions,
        if (canListen) const VoiceButton(),
        if (desktop) const _SyncStatus(),
        if (desktop) const _AccountMenu(),
        const SizedBox(width: AppSpace.sm),
      ],
    );
  }
}

class _SyncStatus extends StatelessWidget {
  const _SyncStatus();

  @override
  Widget build(BuildContext context) {
    final online = context.watch<ConnectivityProvider>().isOnline;
    final sync = context.watch<SyncService>();
    final waiting = sync.pendingCount + sync.failedCount;
    final color = !online || waiting > 0 ? AppColors.warning : AppColors.success;
    return TextButton.icon(
      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SyncStatusScreen())),
      icon: Icon(online ? LucideIcons.cloud : LucideIcons.cloudOff, size: 16, color: color),
      label: Text(!online ? tr('Offline') : waiting > 0 ? '$waiting waiting' : tr('Online'), style: TextStyle(color: color)),
    );
  }
}

class _AccountMenu extends StatelessWidget {
  const _AccountMenu();

  @override
  Widget build(BuildContext context) {
    final name = (context.watch<AuthProvider>().currentUser?['name'] as String?) ?? '';
    return PopupMenuButton<String>(
      tooltip: tr('Account'),
      offset: const Offset(0, 48),
      onSelected: (v) => v == 'logout' ? attemptLogout(context) : Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
      itemBuilder: (_) => [
        if (name.isNotEmpty) PopupMenuItem(enabled: false, child: Text(name)),
        PopupMenuItem(value: 'settings', child: Text(tr('Settings'))),
        PopupMenuItem(value: 'logout', child: Text(tr('Log out'))),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
        child: CircleAvatar(
          radius: 16,
          backgroundColor: AppColors.navy,
          child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }
}
