import 'roles_screen.dart';
import '../home/destinations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../widgets/centered_content.dart';
import '../widgets/app_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'staff_provider.dart';
import '../auth/auth_provider.dart';
import '../widgets/empty_state.dart';
import '../widgets/status_pill.dart';
import '../widgets/app_card.dart';
import '../widgets/icon_tile.dart';
import '../../core/api/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/i18n.dart';

const _roles = ['ADMIN', 'MANAGER', 'CASHIER', stockRole, 'ACCOUNTANT'];

class StaffScreen extends StatefulWidget {
  const StaffScreen({super.key});

  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<StaffProvider>().loadAll();
      context.read<StaffProvider>().loadRoles();
    });
  }

  void _showInviteSheet() {
    final nameController = TextEditingController();
    final emailController = TextEditingController();
    String role = 'CASHIER';
    final formKey = GlobalKey<FormState>();
    bool submitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('Invite Staff'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(tr('We\'ll email them a temporary password to log in with.'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                const SizedBox(height: 16),
                TextFormField(controller: nameController, decoration: InputDecoration(labelText: tr('Full name'), prefixIcon: const Icon(LucideIcons.user, size: 20)), validator: (v) => (v == null || v.isEmpty) ? tr('Required') : null),
                const SizedBox(height: 12),
                TextFormField(controller: emailController, decoration: InputDecoration(labelText: tr('Email'), prefixIcon: const Icon(LucideIcons.mail, size: 20)), keyboardType: TextInputType.emailAddress, validator: (v) => (v == null || v.isEmpty) ? tr('Required') : null),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(initialValue: role, decoration: InputDecoration(labelText: tr('Role'), prefixIcon: const Icon(LucideIcons.idCard, size: 20)), items: [..._roles.map((r) => DropdownMenuItem(value: r, child: Text(roleLabel(r)))), for (final r in context.read<StaffProvider>().roles) DropdownMenuItem(value: 'R:${r['id']}', child: Text('${r['name']}'))], onChanged: (v) => setSheetState(() => role = v ?? role)),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setSheetState(() => submitting = true);
                          try {
                            final result = await context.read<StaffProvider>().invite(name: nameController.text.trim(), email: emailController.text.trim(), role: role);
                            if (mounted) Navigator.of(sheetContext).pop();
                            if (mounted) _showInviteResult(result);
                          } catch (e) {
                            final message = e is ApiException ? e.message : tr('Could not invite staff');
                            if (mounted) ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text(message)));
                          } finally {
                            setSheetState(() => submitting = false);
                          }
                        },
                  child: submitting ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(tr('Send Invite')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showInviteResult(Map<String, dynamic> result) {
    final emailSent = result['emailSent'] == true;
    final tempPassword = result['temporaryPassword'] as String?;

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        icon: Icon(emailSent ? LucideIcons.mailCheck : LucideIcons.info, color: emailSent ? AppColors.success : AppColors.warning, size: 32),
        title: Text(emailSent ? tr('Invite sent') : tr('Account created')),
        content: emailSent
            ? Text(tr('We emailed {0} their login details.', [result['email']]))
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('We couldn\'t send an invite email (email isn\'t set up yet). Share these details with them directly:')),
                  const SizedBox(height: 12),
                  SelectableText(tr('Email: {0}', [result['email']]), style: const TextStyle(fontWeight: FontWeight.w600)),
                  SelectableText(tr('Temporary password: {0}', [tempPassword ?? '—']), style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Got it')))],
      ),
    );
  }

  Future<void> _confirmDelete(String userId, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        icon: const Icon(LucideIcons.triangleAlert, color: AppColors.danger, size: 32),
        title: Text(tr('Delete this staff member?')),
        content: Text(tr('This permanently removes {0}\'s account and login access. This can\'t be undone. Their past sales stay in your records, just without their name attached.', [name])),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Delete'), style: const TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await context.read<StaffProvider>().remove(userId);
    } catch (e) {
      final message = e is ApiException ? e.message : tr('Could not delete staff member');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: AppColors.danger));
    }
  }

  @override
  Widget build(BuildContext context) {
    final staffProvider = context.watch<StaffProvider>();
    final myUserId = context.watch<AuthProvider>().currentUser?['id'];

    return Scaffold(
      appBar: AppTopBar(title: tr('Employees'), actions: [IconButton(tooltip: tr('Roles'), icon: const Icon(LucideIcons.idCard), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RolesScreen())))]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _showInviteSheet, icon: const Icon(LucideIcons.userPlus), label: Text(tr('Invite'))),
      body: CenteredContent(child: RefreshIndicator(
        onRefresh: staffProvider.loadAll,
        child: staffProvider.isLoading && staffProvider.staff.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : staffProvider.staff.isEmpty
                ? EmptyState(icon: LucideIcons.idCard, title: tr('No staff yet'), message: tr('Invite your team to give them their own logins.'), action: ElevatedButton(onPressed: _showInviteSheet, child: Text(tr('Invite Staff'))))
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: staffProvider.staff.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final member = staffProvider.staff[i];
                      final isMe = member.id == myUserId;
                      final isOwner = member.role == 'OWNER';

                      return AppCard(
                        child: Row(
                          children: [
                            IconTile(text: member.name),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [Flexible(child: Text(member.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))), if (isMe) const Padding(padding: EdgeInsets.only(left: 6), child: Text('(you)', style: TextStyle(color: AppColors.muted, fontSize: 12)))]),
                                  const SizedBox(height: 2),
                                  Text(member.email, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                                ],
                              ),
                            ),
                            if (!member.isActive) Padding(padding: const EdgeInsets.only(right: 8), child: StatusPill(label: tr('Inactive'), color: AppColors.danger)),
                            if (isOwner)
                              const StatusPill(label: 'OWNER', color: AppColors.ink)
                            else
                              PopupMenuButton<String>(
                                initialValue: member.role,
                                onSelected: (value) {
                                  if (value == 'deactivate') {
                                    context.read<StaffProvider>().setActive(member.id, false);
                                  } else if (value == 'activate') {
                                    context.read<StaffProvider>().setActive(member.id, true);
                                  } else if (value == 'delete') {
                                    _confirmDelete(member.id, member.name);
                                  } else {
                                    context.read<StaffProvider>().updateRole(member.id, value);
                                  }
                                },
                                itemBuilder: (_) => [
                                  ..._roles.map((r) => PopupMenuItem(value: r, child: Text(tr('Set role: {0}', [roleLabel(r)])))),
                                  for (final r in staffProvider.roles) PopupMenuItem(value: 'R:${r['id']}', child: Text(tr('Set role: {0}', ['${r['name']}']))),
                                  const PopupMenuDivider(),
                                  if (!isMe) PopupMenuItem(value: member.isActive ? 'deactivate' : 'activate', child: Text(member.isActive ? tr('Deactivate') : tr('Activate'))),
                                  if (!isMe) PopupMenuItem(value: 'delete', child: Text(tr('Delete'), style: const TextStyle(color: AppColors.danger))),
                                ],
                                child: StatusPill(label: (member.staffRoleName ?? roleLabel(member.role)).toUpperCase(), color: AppColors.accent),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
      )),
    );
  }
}
