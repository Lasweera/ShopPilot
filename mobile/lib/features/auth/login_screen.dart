import '../pos/pos_dialogs.dart' show askText;
import '../../core/api/api_exception.dart';
import 'account_security.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'auth_provider.dart';
import '../../core/api/api_client.dart';
import 'register_screen.dart';
import '../home/home_shell.dart';
import '../../core/theme/app_theme.dart';
import '../../core/offline/device_branding_store.dart';
import '../../core/i18n.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _obscurePassword = true;
  bool _remember = true;
  String? _formError;
  DeviceBranding? _branding;

  @override
  void initState() {
    super.initState();
    _loadDeviceBranding();
  }

  Future<void> _loadDeviceBranding() async {
    final branding = await DeviceBrandingStore.read();
    if (!mounted) return;
    final remember = await context.read<ApiClient>().readRemember();
    if (!mounted) return;
    setState(() {
      _branding = branding;
      _remember = remember;
      if (branding != null && remember) _emailController.text = branding.lastEmail;
    });
  }

  Future<void> _submit() async {
    setState(() => _formError = null);
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    try {
      try {
        await auth.login(_emailController.text.trim(), _passwordController.text, remember: _remember);
      } on ApiException catch (e) {
        if (e.code != 'MFA_REQUIRED') rethrow;
        // Two-step sign-in: ask for the code from the authenticator app, and try again with it.
        final code = await askText(context, title: tr('Two-step sign-in'), label: tr('Six-digit code from your authenticator app'), keyboard: TextInputType.number, check: (v) => RegExp(r'^\d{6}$').hasMatch(v.trim()) ? null : tr('Enter the six digits'));
        if (code == null || !mounted) return;
        await auth.login(_emailController.text.trim(), _passwordController.text, remember: _remember, code: code.trim());
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HomeShell()));
    } catch (_) {
      if (!mounted) return;
      setState(() => _formError = auth.errorMessage ?? tr('Login failed. Please try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final logoBytes = _branding?.businessLogoBase64 != null ? base64Decode(_branding!.businessLogoBase64!) : null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: logoBytes != null
                          ? ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(logoBytes, fit: BoxFit.cover, width: 56, height: 56))
                          : Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(16)),
                              child: const Icon(LucideIcons.store, color: Colors.white, size: 30),
                            ),
                    ),
                    const SizedBox(height: 16),
                    Text(_branding?.businessName ?? 'ShopPilot', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(_branding != null && _remember ? tr('Welcome back, {0}', [_branding!.lastUserName]) : tr('Log in to your business'), style: const TextStyle(color: AppColors.muted, fontSize: 15)),
                    const SizedBox(height: 24),
                    if (_formError != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
                        child: Row(
                          children: [
                            const Icon(LucideIcons.circleAlert, color: AppColors.danger, size: 18),
                            const SizedBox(width: 8),
                            Expanded(child: Text(_formError!, style: const TextStyle(color: AppColors.danger, fontSize: 13))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: _emailController,
                      decoration: InputDecoration(labelText: tr('Email'), prefixIcon: const Icon(LucideIcons.mail, size: 20)),
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      validator: (v) => (v == null || v.isEmpty) ? tr('Enter your email') : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passwordController,
                      decoration: InputDecoration(
                        labelText: tr('Password'),
                        prefixIcon: const Icon(LucideIcons.lock, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff, size: 20),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _submit(),
                      validator: (v) => (v == null || v.isEmpty) ? tr('Enter your password') : null,
                    ),
                    const SizedBox(height: 4),
                    CheckboxListTile(
                      value: _remember,
                      onChanged: (v) => setState(() => _remember = v ?? true),
                      title: Text(tr('Remember me'), style: const TextStyle(fontSize: 14)),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: auth.isLoading ? null : _submit,
                      child: auth.isLoading
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : Text(tr('Log in')),
                    ),
                    TextButton(onPressed: () => showForgotPassword(context, email: _emailController.text.trim()), child: Text(tr('Forgot password?'))),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(tr('New here?'), style: const TextStyle(color: AppColors.muted)),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RegisterScreen())),
                          child: Text(tr('Register your business')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
