import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';
import '../../core/session_reset.dart';
import '../../core/theme/app_theme.dart';
import '../pos/pos_dialogs.dart' show askText;
import '../widgets/app_card.dart';
import '../widgets/form_sheet.dart';
import '../widgets/search_field.dart' show FilterChips;
import '../widgets/states.dart';
import 'auth_provider.dart';

/// Asks for the six-digit code sent to the signed-in person's email. True when the address is now checked.
Future<bool> showVerifyEmail(BuildContext context) async {
  final api = context.read<ApiClient>();
  final auth = context.read<AuthProvider>();
  final code = TextEditingController();
  final messenger = ScaffoldMessenger.of(context);
  // Sends the first code on opening, so the person is not left with nothing to type.
  try {
    final sent = await api.post('/auth/resend-verification');
    if (sent is Map && sent['sent'] == false) messenger.showSnackBar(SnackBar(content: Text(tr('This server cannot send email yet. Ask whoever set it up.'))));
  } catch (_) {
    // a code was probably just sent; the sheet still works
  }
  if (!context.mounted) return false;
  final done = await showFormSheet(
    context,
    (_) => FormSheet(
      title: tr('Check your email'),
      subtitle: tr('We sent a six-digit code to {0}.', [auth.currentUser?['email'] ?? '']),
      action: tr('Check'),
      onSave: () async {
        await api.post('/auth/verify-email', body: {'code': code.text.trim()});
        await auth.refreshProfile();
      },
      children: [
        TextFormField(
          controller: code,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: InputDecoration(labelText: tr('Six-digit code'), counterText: ''),
          validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : tr('Enter the six digits'),
        ),
      ],
    ),
  );
  code.dispose();
  return done;
}

/// Reset a forgotten password with a code sent by email: ask for the address, then the code and a new password.
Future<void> showForgotPassword(BuildContext context, {String email = ''}) async {
  final api = context.read<ApiClient>();
  final messenger = ScaffoldMessenger.of(context);
  final address = await askText(context, title: tr('Forgot your password?'), label: tr('Your email'), initial: email, keyboard: TextInputType.emailAddress, check: (v) => v.contains('@') ? null : tr('Enter your email'));
  if (address == null || !context.mounted) return;
  final normalized = address.trim().toLowerCase();
  try {
    await api.post('/auth/forgot-password', body: {'email': normalized}, auth: false);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'))));
    return;
  }
  if (!context.mounted) return;
  final code = TextEditingController();
  final password = TextEditingController();
  final done = await showFormSheet(
    context,
    (_) => FormSheet(
      title: tr('Enter the code'),
      subtitle: tr('If that email has an account, a code is on its way. Enter it with a new password.'),
      action: tr('Set new password'),
      onSave: () => api.post('/auth/reset-password', body: {'email': normalized, 'code': code.text.trim(), 'newPassword': password.text}, auth: false),
      children: [
        TextFormField(controller: code, keyboardType: TextInputType.number, maxLength: 6, decoration: InputDecoration(labelText: tr('Six-digit code'), counterText: ''), validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : tr('Enter the six digits')),
        TextFormField(controller: password, obscureText: true, decoration: InputDecoration(labelText: tr('New password (8 or more characters)')), validator: (v) => (v ?? '').length >= 8 ? null : tr('Use at least 8 characters')),
      ],
    ),
  );
  code.dispose();
  password.dispose();
  if (done) messenger.showSnackBar(SnackBar(content: Text(tr('Password changed. Log in with the new one.'))));
}

/// Everywhere this account is signed in, with a way to end each.
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<Map<String, dynamic>>? _sessions;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final rows = await context.read<ApiClient>().get('/auth/sessions') as List;
      if (mounted) setState(() => _sessions = [for (final r in rows) Map<String, dynamic>.from(r)]);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'));
    }
  }

  Future<void> _end(Map<String, dynamic> s) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<ApiClient>().delete('/auth/sessions/${s['id']}');
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    }
  }

  Future<void> _endAll() async {
    final api = context.read<ApiClient>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await api.post('/auth/logout-all');
      await resetSessionAndData(context);
      navigator.popUntil((r) => r.isFirst);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('Could not reach the server.'))));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Where you are signed in'))),
        body: _error != null
            ? ErrorState(message: _error!, onRetry: _load)
            : _sessions == null
                ? const LoadingState()
                : ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(children: [
                        for (final s in _sessions!)
                          ListTile(
                            leading: const Icon(LucideIcons.monitorSmartphone),
                            title: Text('${s['deviceName']}${s['current'] == true ? ' · ${tr('this device')}' : ''}'),
                            subtitle: Text(tr('Last used {0}', [shortDateTime(DateTime.parse(s['lastUsedAt']))])),
                            trailing: s['current'] == true ? null : TextButton(onPressed: () => _end(s), child: Text(tr('Sign out'))),
                          ),
                      ]),
                    ),
                    const SizedBox(height: AppSpace.lg),
                    OutlinedButton(onPressed: _endAll, child: Text(tr('Sign out everywhere'))),
                    const SizedBox(height: AppSpace.xs),
                    Text(tr('This signs you out here too.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                  ]),
      );
}

/// Turn two-step sign-in on: shows the key to put in an authenticator app, then checks a code from it.
Future<bool> showMfaSetup(BuildContext context) async {
  final api = context.read<ApiClient>();
  final auth = context.read<AuthProvider>();
  final messenger = ScaffoldMessenger.of(context);
  Map setup;
  try {
    setup = await api.post('/auth/mfa/setup') as Map;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : tr('This needs a connection. Check it and try again.'))));
    return false;
  }
  if (!context.mounted) return false;
  final code = TextEditingController();
  final done = await showFormSheet(
    context,
    (_) => FormSheet(
      title: tr('Two-step sign-in'),
      subtitle: tr('Add this key to an authenticator app (Google Authenticator, Microsoft Authenticator or similar), then enter the six-digit code it shows.'),
      action: tr('Turn on'),
      onSave: () async {
        await api.post('/auth/mfa/enable', body: {'code': code.text.trim()});
        await auth.refreshProfile();
      },
      children: [
        SelectableText('${setup['secret']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
        OutlinedButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: '${setup['secret']}')), icon: const Icon(LucideIcons.copy, size: 18), label: Text(tr('Copy key'))),
        TextFormField(controller: code, keyboardType: TextInputType.number, maxLength: 6, decoration: InputDecoration(labelText: tr('Six-digit code'), counterText: ''), validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : tr('Enter the six digits')),
        Text(tr('Keep the key somewhere safe. After this, signing in needs your password and a code, and works only with a connection.'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
      ],
    ),
  );
  code.dispose();
  return done;
}

Future<bool> showMfaOff(BuildContext context) async {
  final api = context.read<ApiClient>();
  final auth = context.read<AuthProvider>();
  final password = TextEditingController();
  final code = TextEditingController();
  final done = await showFormSheet(
    context,
    (_) => FormSheet(
      title: tr('Turn off two-step sign-in'),
      action: tr('Turn off'),
      onSave: () async {
        await api.post('/auth/mfa/disable', body: {'password': password.text, 'code': code.text.trim()});
        await auth.refreshProfile();
      },
      children: [
        TextFormField(controller: password, obscureText: true, decoration: InputDecoration(labelText: tr('Password')), validator: (v) => (v ?? '').isEmpty ? tr('Required') : null),
        TextFormField(controller: code, keyboardType: TextInputType.number, maxLength: 6, decoration: InputDecoration(labelText: tr('Six-digit code'), counterText: ''), validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : tr('Enter the six digits')),
      ],
    ),
  );
  password.dispose();
  code.dispose();
  return done;
}

/// Ask ShopPilot for help. Works even when the licence is not live.
Future<void> showContactSupport(BuildContext context) async {
  final api = context.read<ApiClient>();
  final messenger = ScaffoldMessenger.of(context);
  final message = TextEditingController();
  var category = 'OTHER';
  const names = {'PAYMENT': 'Payment', 'ACTIVATION': 'Activation', 'ACCOUNT': 'My account', 'PRODUCT': 'The app', 'OTHER': 'Something else'};
  final done = await showFormSheet(
    context,
    (_) => StatefulBuilder(
      builder: (context, setSheet) => FormSheet(
        title: tr('Contact ShopPilot'),
        subtitle: tr('We will reply to your account email.'),
        action: tr('Send'),
        onSave: () => api.post('/support', body: {'category': category, 'message': message.text.trim()}),
        children: [
          FilterChips<String>(options: {for (final e in names.entries) e.key: tr(e.value)}, selected: category, onSelected: (v) => setSheet(() => category = v)),
          TextFormField(controller: message, minLines: 3, maxLines: 6, maxLength: 2000, decoration: InputDecoration(labelText: tr('What do you need help with?')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
        ],
      ),
    ),
  );
  message.dispose();
  if (done) messenger.showSnackBar(SnackBar(content: Text(tr('Sent. We will be in touch.'))));
}
