import '../widgets/form_sheet.dart';
import '../../core/api/api_client.dart';
import '../pos/pos_provider.dart';
import '../auth/account_security.dart';
import '../license/license_screen.dart';
import '../home/destinations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../widgets/centered_content.dart';
import '../widgets/app_top_bar.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../auth/auth_provider.dart';
import '../auth/login_screen.dart';
import '../business/business_provider.dart';
import 'receipt_settings_sheet.dart';
import 'money_settings_sheet.dart';
import 'branches_screen.dart';
import 'connections_screen.dart';
import '../staff/activity_screen.dart';
import '../../core/api/api_exception.dart';
import '../../core/session_reset.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/icon_tile.dart';
import '../widgets/status_pill.dart';
import '../../core/i18n.dart';
import '../widgets/search_field.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AuthProvider>().refreshProfile();
      context.read<BusinessProvider>().load();
    });
  }

  Future<void> _pickAndSaveAvatar() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 300, maxHeight: 300, imageQuality: 70);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final base64Image = base64Encode(bytes);
    try {
      await context.read<AuthProvider>().updateProfile(avatarBase64: base64Image);
    } catch (e) {
      if (!mounted) return;
      final message = e is ApiException ? e.message : tr('Could not update photo');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: AppColors.danger));
    }
  }

  Future<void> _pickAndSaveBusinessLogo() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 400, maxHeight: 400, imageQuality: 75);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final base64Image = base64Encode(bytes);
    try {
      await context.read<BusinessProvider>().update(logoBase64: base64Image);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Business logo updated')), backgroundColor: AppColors.success));
    } catch (e) {
      if (!mounted) return;
      final message = e is ApiException ? e.message : tr('Could not update logo');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: AppColors.danger));
    }
  }

  void _showEditNameSheet(String currentName) {
    final controller = TextEditingController(text: currentName);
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
                Text(tr('Edit name'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 16),
                TextFormField(controller: controller, decoration: InputDecoration(labelText: tr('Full name')), validator: (v) => (v == null || v.trim().isEmpty) ? tr('Required') : null, autofocus: true),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setSheetState(() => submitting = true);
                          try {
                            await context.read<AuthProvider>().updateProfile(name: controller.text.trim());
                            if (mounted) Navigator.of(sheetContext).pop();
                          } catch (e) {
                            final message = e is ApiException ? e.message : tr('Could not update name');
                            if (mounted) ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text(message)));
                          } finally {
                            setSheetState(() => submitting = false);
                          }
                        },
                  child: submitting ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(tr('Save')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showEditBusinessNameSheet(String currentName) {
    final controller = TextEditingController(text: currentName);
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
                Text(tr('Edit business name'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 16),
                TextFormField(controller: controller, decoration: InputDecoration(labelText: tr('Business name')), validator: (v) => (v == null || v.trim().isEmpty) ? tr('Required') : null, autofocus: true),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setSheetState(() => submitting = true);
                          try {
                            await context.read<BusinessProvider>().update(name: controller.text.trim());
                            if (mounted) Navigator.of(sheetContext).pop();
                          } catch (e) {
                            final message = e is ApiException ? e.message : tr('Could not update business name');
                            if (mounted) ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text(message)));
                          } finally {
                            setSheetState(() => submitting = false);
                          }
                        },
                  child: submitting ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(tr('Save')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showChangePasswordSheet() {
    final currentController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool submitting = false;
    bool obscureCurrent = true, obscureNew = true, obscureConfirm = true;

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
                Text(tr('Change password'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 16),
                TextFormField(
                  controller: currentController,
                  obscureText: obscureCurrent,
                  decoration: InputDecoration(labelText: tr('Current password'), suffixIcon: IconButton(icon: Icon(obscureCurrent ? LucideIcons.eye : LucideIcons.eyeOff, size: 20), onPressed: () => setSheetState(() => obscureCurrent = !obscureCurrent))),
                  validator: (v) => (v == null || v.isEmpty) ? tr('Required') : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: newController,
                  obscureText: obscureNew,
                  decoration: InputDecoration(labelText: tr('New password'), helperText: tr('At least 8 characters'), suffixIcon: IconButton(icon: Icon(obscureNew ? LucideIcons.eye : LucideIcons.eyeOff, size: 20), onPressed: () => setSheetState(() => obscureNew = !obscureNew))),
                  validator: (v) => (v == null || v.length < 8) ? tr('At least 8 characters') : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: confirmController,
                  obscureText: obscureConfirm,
                  decoration: InputDecoration(labelText: tr('Confirm new password'), suffixIcon: IconButton(icon: Icon(obscureConfirm ? LucideIcons.eye : LucideIcons.eyeOff, size: 20), onPressed: () => setSheetState(() => obscureConfirm = !obscureConfirm))),
                  validator: (v) => (v != newController.text) ? tr('Passwords don\'t match') : null,
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setSheetState(() => submitting = true);
                          try {
                            await context.read<AuthProvider>().changePassword(currentPassword: currentController.text, newPassword: newController.text);
                            if (mounted) Navigator.of(sheetContext).pop();
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Password updated')), backgroundColor: AppColors.success));
                          } catch (e) {
                            final message = e is ApiException ? e.message : tr('Could not change password');
                            if (mounted) ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text(message)));
                          } finally {
                            setSheetState(() => submitting = false);
                          }
                        },
                  child: submitting ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(tr('Update password')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteAccount(String role) async {
    if (role == 'OWNER') {
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          icon: const Icon(LucideIcons.info, color: AppColors.accent, size: 32),
          title: Text(tr('Can\'t delete owner account')),
          content: Text(tr('You\'re the business owner, so this account can\'t be self-deleted - doing so would leave the business without an owner. Promote another admin to owner first, or contact support to close the business account entirely.')),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Got it')))],
        ),
      );
      return;
    }

    final passwordController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(LucideIcons.triangleAlert, color: AppColors.danger, size: 32),
        title: Text(tr('Delete your account?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('This permanently removes your login. This can\'t be undone. Enter your password to confirm.')),
            const SizedBox(height: 12),
            TextField(controller: passwordController, obscureText: true, decoration: InputDecoration(labelText: tr('Password'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(tr('Delete'), style: const TextStyle(color: AppColors.danger))),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!mounted) return;

    try {
      await context.read<AuthProvider>().deleteAccount(password: passwordController.text);
      if (!mounted) return;
      await resetSessionAndData(context);
      if (mounted) Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (r) => false);
    } catch (e) {
      final message = e is ApiException ? e.message : tr('Could not delete account');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: AppColors.danger));
    }
  }

  static const _extras = {
    'specialOrders': 'Special orders',
    'transfers': 'Places and stock transfers',
    'stockValue': 'Stock value',
    'wholesaleTax': 'Wholesale prices and tax per product',
    'variantsBundles': 'Bundles',
    'units': 'Selling in other units, such as a box',
    'customerCredit': 'Customer groups and credit terms',
  };

  // What each kind of shop usually uses. Switched on with one tap, and each can be turned off again.
  static const _kindExtras = {
    'GROCERY': ['units'],
    'CLOTHING': ['variantsBundles'],
    'ELECTRONICS': ['specialOrders', 'stockValue'],
    'HARDWARE': ['units', 'wholesaleTax', 'customerCredit'],
    'COSMETICS': ['variantsBundles'],
    'STATIONERY': ['variantsBundles', 'wholesaleTax'],
  };

  Future<void> _chooseExtras() async {
    final provider = context.read<BusinessProvider>();
    final chosen = {...?provider.business?.features};
    await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (_, setSheet) => FormSheet(
          title: tr('Extras to show'),
          onSave: () => provider.update(money: {'features': chosen.toList()}),
          children: [
            Text(tr('Simple mode hides these. Switch on only the ones this shop uses; nothing is lost when one is off.'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            for (final e in _extras.entries)
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr(e.value)), value: chosen.contains(e.key), onChanged: (v) => setSheet(() => v ? chosen.add(e.key) : chosen.remove(e.key))),
          ],
        ),
      ),
    );
  }

  Future<void> _paymentTypes() async {
    final provider = context.read<BusinessProvider>();
    final types = [...?provider.business?.paymentTypes];
    final name = TextEditingController();
    void add(StateSetter setSheet) {
      final t = name.text.trim();
      if (t.isEmpty || types.length >= 12 || types.any((x) => x.toLowerCase() == t.toLowerCase())) return;
      setSheet(() => types.add(t));
      name.clear();
    }

    await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (_, setSheet) => FormSheet(
          title: tr('Your payment types'),
          onSave: () {
            add(setSheet);
            return provider.update(money: {'paymentTypes': types});
          },
          children: [
            Text(tr('Cash, card and bank transfer are always there. Add any other way customers pay you, such as a cheque or a QR code. They count as Other in the till count.'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            for (final t in types) ListTile(contentPadding: EdgeInsets.zero, title: Text(t), trailing: IconButton(tooltip: tr('Remove'), icon: const Icon(LucideIcons.x, size: 18), onPressed: () => setSheet(() => types.remove(t)))),
            TextFormField(controller: name, maxLength: 30, decoration: InputDecoration(labelText: tr('New payment type'), counterText: '', suffixIcon: IconButton(tooltip: tr('Add'), icon: const Icon(LucideIcons.plus), onPressed: () => add(setSheet))), onFieldSubmitted: (_) => add(setSheet)),
          ],
        ),
      ),
    );
  }

  Future<void> _formats() async {
    final provider = context.read<BusinessProvider>();
    var date = provider.business?.dateFormat ?? 'YMD';
    var number = provider.business?.numberFormat ?? 'PLAIN';
    await showFormSheet(
      context,
      (_) => StatefulBuilder(
        builder: (_, setSheet) => FormSheet(
          title: tr('Dates and numbers'),
          onSave: () => provider.update(money: {'dateFormat': date, 'numberFormat': number}),
          children: [
            Text(tr('Dates'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            FilterChips<String>(options: const {'YMD': '2026-12-31', 'DMY': '31/12/2026', 'MDY': '12/31/2026'}, selected: date, onSelected: (v) => setSheet(() => date = v)),
            Text(tr('Amounts'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            FilterChips<String>(options: const {'PLAIN': '12500.00', 'COMMA': '12,500.00'}, selected: number, onSelected: (v) => setSheet(() => number = v)),
          ],
        ),
      ),
    );
  }

  static const _shopKinds = {
    'GROCERY': 'Grocery or convenience',
    'CLOTHING': 'Clothing or footwear',
    'ELECTRONICS': 'Electronics or accessories',
    'HARDWARE': 'Hardware or building supplies',
    'COSMETICS': 'Cosmetics or personal care',
    'STATIONERY': 'Stationery or gifts',
    'GENERAL': 'General retail',
  };

  Future<void> _chooseKind() async {
    final provider = context.read<BusinessProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(child: ListView(shrinkWrap: true, children: [for (final e in _shopKinds.entries) ListTile(title: Text(tr(e.value)), onTap: () => Navigator.pop(c, e.key))])),
    );
    if (picked == null) return;
    try {
      await provider.setProfile(category: picked);
      // Some kinds of shop use extras that Simple mode hides: offer to show just those.
      final have = provider.business?.features ?? const <String>[];
      final missing = [for (final f in _kindExtras[picked] ?? const <String>[]) if (!have.contains(f)) f];
      if (missing.isNotEmpty && !(provider.business?.advancedMode ?? false) && mounted) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(tr('Show what this kind of shop uses?')),
            content: Text(tr('These are usually useful here: {0}. You can switch each one off again under Extras to show.', [missing.map((f) => tr(_extras[f]!)).join(', ')])),
            actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Not now'))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Turn on')))],
          ),
        );
        if (yes == true) await provider.update(money: {'features': [...have, ...missing]});
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Changing this needs a connection.'))));
    }
  }

  Future<void> _sampleMenu() async {
    final api = context.read<ApiClient>();
    final messenger = ScaffoldMessenger.of(context);
    final add = await showModalBottomSheet<bool>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(LucideIcons.plus), title: Text(tr('Add sample products')), onTap: () => Navigator.pop(c, true)),
          ListTile(leading: const Icon(LucideIcons.trash2), title: Text(tr('Remove sample products')), subtitle: Text(tr('Yours are not touched. Sample ones that were sold are archived.')), onTap: () => Navigator.pop(c, false)),
        ]),
      ),
    );
    if (add == null) return;
    try {
      final r = (add ? await api.post('/business/sample-data') : await api.delete('/business/sample-data')) as Map;
      await context.read<PosProvider>().loadItems();
      messenger.showSnackBar(SnackBar(content: Text(add ? tr('{0} sample products added', [r['added']]) : tr('{0} removed, {1} archived', [r['removed'], r['archived']]))));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'))));
    }
  }

  Future<void> _setMode({bool? advanced, bool? ai, String? oversell, bool? negativeStock}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<BusinessProvider>().setMode(advanced: advanced, ai: ai, oversell: oversell, negativeStock: negativeStock);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Changing this needs a connection.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final businessProvider = context.watch<BusinessProvider>();
    final user = auth.currentUser ?? {};
    final name = (user['name'] as String?) ?? '';
    final email = (user['email'] as String?) ?? '';
    final role = (user['role'] as String?) ?? 'CASHIER';
    final avatarBase64 = user['avatarBase64'] as String?;
    final canManageBusiness = role == 'OWNER' || role == 'ADMIN';
    final business = businessProvider.business;

    return Scaffold(
      appBar: AppTopBar(title: tr('Settings')),
      body: CenteredContent(child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 40,
                      backgroundColor: AppColors.navy,
                      backgroundImage: avatarBase64 != null ? MemoryImage(base64Decode(avatarBase64)) : null,
                      child: avatarBase64 == null ? Text(name.isNotEmpty ? name[0].toUpperCase() : '?', style: const TextStyle(color: Colors.white, fontSize: 28)) : null,
                    ),
                    Positioned(bottom: 0, right: 0, child: InkWell(onTap: _pickAndSaveAvatar, borderRadius: BorderRadius.circular(20), child: Container(padding: const EdgeInsets.all(6), decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle), child: const Icon(LucideIcons.camera, size: 16, color: Colors.white)))),
                  ],
                ),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)), IconButton(icon: const Icon(LucideIcons.pencil, size: 18), onPressed: () => _showEditNameSheet(name))]),
                Text(email, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                const SizedBox(height: 8),
                StatusPill(label: roleLabel(role).toUpperCase(), color: AppColors.accent),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Padding(padding: EdgeInsets.only(left: 4, bottom: 8), child: Text('Language · භාෂාව · மொழி', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted))),
          FilterChips<String>(options: appLanguages, selected: appLanguage.value, onSelected: setLanguage),
          if (canManageBusiness) ...[
            const SizedBox(height: 20),
            Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(tr('Business'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted))),
            AppCard(
              child: Row(
                children: [
                  Stack(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(14)),
                        child: business?.logoBase64 != null
                            ? ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(base64Decode(business!.logoBase64!), fit: BoxFit.cover))
                            : const Icon(LucideIcons.store, color: AppColors.accent),
                      ),
                      Positioned(bottom: -2, right: -2, child: InkWell(onTap: _pickAndSaveBusinessLogo, borderRadius: BorderRadius.circular(16), child: Container(padding: const EdgeInsets.all(5), decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle), child: const Icon(LucideIcons.camera, size: 12, color: Colors.white)))),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: Text(business?.name ?? '—', style: const TextStyle(fontWeight: FontWeight.w600))),
                  IconButton(icon: const Icon(LucideIcons.pencil, size: 18), onPressed: business != null ? () => _showEditBusinessNameSheet(business.name) : null),
                ],
              ),
            ),
            const SizedBox(height: 8),
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const IconTile(icon: LucideIcons.receipt, size: 40),
                title: Text(tr('Receipt and checkout')),
                subtitle: Text(tr('Address, footer, cashier limits')),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: business == null ? null : () => showReceiptSettingsSheet(context, business),
              ),
            ),
            const SizedBox(height: 8),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                ListTile(
                  leading: const IconTile(icon: LucideIcons.store, size: 40),
                  title: Text(tr('Kind of shop')),
                  subtitle: Text(business?.shopCategory == null ? tr('Not chosen. It only suggests sample products.') : tr(_shopKinds[business!.shopCategory] ?? business.shopCategory!)),
                  trailing: const Icon(LucideIcons.chevronRight),
                  onTap: business == null ? null : _chooseKind,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconTile(icon: LucideIcons.packagePlus, size: 40),
                  title: Text(tr('Sample products')),
                  subtitle: Text(tr('Add a few made-up products to practise selling, then remove them in one step.')),
                  onTap: business == null ? null : _sampleMenu,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(tr('Advanced mode')),
                  subtitle: Text(tr('Shows transfers, special orders, wholesale prices and other extra controls. Nothing is lost when you switch back.')),
                  value: business?.advancedMode ?? false,
                  onChanged: business == null ? null : (v) => _setMode(advanced: v, ai: v ? null : false),
                ),
                if (business != null && !business.advancedMode) ...[
                  const Divider(height: 1),
                  ListTile(title: Text(tr('Extras to show')), subtitle: Text(tr('Switch on single Advanced features without the rest')), trailing: const Icon(LucideIcons.chevronRight), onTap: _chooseExtras),
                ],
                if (business != null) ...[
                  const Divider(height: 1),
                  ListTile(title: Text(tr('Your payment types')), subtitle: Text(business.paymentTypes.isEmpty ? tr('Such as a cheque or a QR code') : business.paymentTypes.join(', ')), trailing: const Icon(LucideIcons.chevronRight), onTap: _paymentTypes),
                  const Divider(height: 1),
                  ListTile(title: Text(tr('Dates and numbers')), trailing: const Icon(LucideIcons.chevronRight), onTap: _formats),
                ],
                if (business?.advancedMode ?? false) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(AppSpace.lg),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('When tills sell offline and stock runs short'), style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        switch (business?.oversellPolicy ?? 'ALLOW_OFFLINE') {
                          'RESERVE_DEVICE' => tr('Each till may only sell its own share of the stock while it is offline, so two tills never sell the same last item.'),
                          'BLOCK' => tr('The sale is refused when it is sent, and you sort it out by hand.'),
                          _ => tr('A sale made offline has already happened, so it is kept and the stock is marked for a count.'),
                        },
                        style: const TextStyle(color: AppColors.muted, fontSize: 13),
                      ),
                      const SizedBox(height: AppSpace.sm),
                      FilterChips<String>(
                        options: {'ALLOW_OFFLINE': tr('Keep the sale'), 'RESERVE_DEVICE': tr('Reserve per till'), 'BLOCK': tr('Refuse it')},
                        selected: business?.oversellPolicy ?? 'ALLOW_OFFLINE',
                        onSelected: (v) => _setMode(oversell: v),
                      ),
                    ]),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: Text(tr('Allow selling more than is in stock')),
                    subtitle: Text(tr('The sale goes through and the shortfall is marked for a count. Off: a sale with not enough stock is refused.')),
                    value: business?.allowNegativeStock ?? false,
                    onChanged: (v) => _setMode(negativeStock: v),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: Text(tr('AI helpers')),
                    subtitle: Text(tr('Reading photos of invoices and receipts, and the assistant. Needs an AI key on the server. Off by default.')),
                    value: business?.aiFeatures ?? false,
                    onChanged: (v) => _setMode(ai: v),
                  ),
                ],
              ]),
            ),
          ],
          const SizedBox(height: 20),
          if (canManageBusiness) ...[
            AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(icon: LucideIcons.percent, size: 40), title: Text(tr('Currency and tax')), subtitle: Text(tr('Tax rate, rounding, invoice numbers')), trailing: const Icon(LucideIcons.chevronRight), onTap: business == null ? null : () => showMoneySettings(context, business))),
            const SizedBox(height: AppSpace.sm),
            AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(icon: LucideIcons.history, size: 40), title: Text(tr('Activity log')), subtitle: Text(tr('Refunds, discounts, price and stock changes')), trailing: const Icon(LucideIcons.chevronRight), onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ActivityScreen())))),
            const SizedBox(height: AppSpace.sm),
          ],
          if (role == 'OWNER') ...[
            AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(icon: LucideIcons.badgeCheck, size: 40), title: Text(tr('Licence')), subtitle: Text(tr('Buy, activate and see your ShopPilot licence')), trailing: const Icon(LucideIcons.chevronRight), onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LicenseScreen())))),
            const SizedBox(height: AppSpace.sm),
          ],
          AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(icon: LucideIcons.printer, size: 40), title: Text(tr('Printer and data')), subtitle: Text(role == 'OWNER' ? tr('Receipt printer, backup, other programs') : tr('Receipt printer')), trailing: const Icon(LucideIcons.chevronRight), onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectionsScreen())))),
          const SizedBox(height: AppSpace.sm),
          if (canManageBusiness) ...[
            AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(icon: LucideIcons.store, size: 40), title: Text(tr('Branches and devices')), subtitle: Text(tr('Other shops, and who is signed in')), trailing: const Icon(LucideIcons.chevronRight), onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BranchesScreen())))),
            const SizedBox(height: AppSpace.sm),
          ],
          const SizedBox(height: 16),
          Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(tr('Security'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted))),
          if (user['emailVerified'] == false) ...[
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const IconTile(icon: LucideIcons.mailCheck, size: 40),
                title: Text(tr('Check your email address')),
                subtitle: Text(tr('Needed before buying a licence, adding staff or making a backup.')),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: () async {
                  if (await showVerifyEmail(context) && mounted) setState(() {});
                },
              ),
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          AppCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const IconTile(icon: LucideIcons.shieldCheck, size: 40),
              title: Text(tr('Two-step sign-in')),
              subtitle: Text(user['mfaEnabled'] == true ? tr('On: a code is needed to sign in') : tr('Off. Recommended for owners.')),
              trailing: const Icon(LucideIcons.chevronRight),
              onTap: () async {
                final changed = user['mfaEnabled'] == true ? await showMfaOff(context) : await showMfaSetup(context);
                if (changed && mounted) setState(() {});
              },
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(icon: LucideIcons.lifeBuoy, size: 40), title: Text(tr('Contact ShopPilot')), subtitle: Text(tr('Payment, activation or account help')), trailing: const Icon(LucideIcons.chevronRight), onTap: () => showContactSupport(context))),
          const SizedBox(height: AppSpace.sm),
          AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(icon: LucideIcons.monitorSmartphone, size: 40), title: Text(tr('Where you are signed in')), trailing: const Icon(LucideIcons.chevronRight), onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SessionsScreen())))),
          const SizedBox(height: AppSpace.sm),
          AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(icon: LucideIcons.lock, size: 40), title: Text(tr('Change password')), trailing: const Icon(LucideIcons.chevronRight), onTap: _showChangePasswordSheet)),
          const SizedBox(height: 20),
          Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(tr('Danger zone'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.danger))),
          AppCard(padding: EdgeInsets.zero, child: ListTile(leading: const IconTile(color: AppColors.danger, icon: LucideIcons.trash2, size: 40), title: Text(tr('Delete account'), style: const TextStyle(color: AppColors.danger)), trailing: const Icon(LucideIcons.chevronRight, color: AppColors.danger), onTap: () => _confirmDeleteAccount(role))),
          const SizedBox(height: 24),
        ],
      )),
    );
  }
}
