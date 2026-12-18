import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/auth_service.dart';
import '../../widgets/app_page.dart';

/// Port of src/pages/UserAccountSettings.tsx — account settings with
/// username / email / password sections (anchor-scrollable on web).
class AccountSettingsPage extends StatefulWidget {
  const AccountSettingsPage({super.key});

  @override
  State<AccountSettingsPage> createState() => _AccountSettingsPageState();
}

class _AccountSettingsPageState extends State<AccountSettingsPage> {
  final _client = Supabase.instance.client;
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _usernameLoading = false;
  bool _emailLoading = false;
  bool _passwordLoading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    if (user == null) return;
    _email.text = user.email ?? '';
    _username.text =
        user.userMetadata?['display_name'] as String? ?? '';
    if (_username.text.isEmpty) {
      try {
        final row = await _client
            .from('profiles')
            .select('display_name')
            .eq('user_id', user.id)
            .maybeSingle();
        _username.text = row?['display_name'] as String? ?? '';
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  Future<void> _saveUsername() async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    if (user == null) return;
    setState(() => _usernameLoading = true);
    try {
      await auth.updateUser(
          UserAttributes(data: {'display_name': _username.text.trim()}));
      await _client
          .from('profiles')
          .update({'display_name': _username.text.trim()})
          .eq('user_id', user.id);
    } catch (e) {
    } finally {
      if (mounted) setState(() => _usernameLoading = false);
    }
  }

  Future<void> _saveEmail() async {
    final auth = context.read<AuthService>();
    setState(() => _emailLoading = true);
    try {
      await auth.updateUser(UserAttributes(email: _email.text.trim()));
    } catch (e) {
    } finally {
      if (mounted) setState(() => _emailLoading = false);
    }
  }

  Future<void> _savePassword() async {
    if (_newPassword.text != _confirmPassword.text) {
      return;
    }
    if (_newPassword.text.length < 6) {
      return;
    }
    final auth = context.read<AuthService>();
    setState(() => _passwordLoading = true);
    try {
      await auth.updatePassword(_newPassword.text);
      _newPassword.clear();
      _confirmPassword.clear();
    } catch (e) {
    } finally {
      if (mounted) setState(() => _passwordLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();

    if (!auth.isAuthenticated) {
      return AppPage(
        showFooter: false,
        child: Center(
          child: FilledButton(
            onPressed: () => context.go('/auth'),
            child: const Text('Sign in to manage your account'),
          ),
        ),
      );
    }

    Widget section(String id, String title, List<Widget> children) {
      return Card(
        key: ValueKey(id),
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              ...children,
            ],
          ),
        ),
      );
    }

    return AppPage(
      maxContentWidth: 672,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Account Settings',
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 24),
          section('username', 'Change Username', [
            TextField(
                controller: _username,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Username')),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _usernameLoading ? null : _saveUsername,
                child: Text(_usernameLoading ? 'Saving...' : 'Save'),
              ),
            ),
          ]),
          section('email', 'Change Email', [
            TextField(
                controller: _email,
                maxLength: 255,
                decoration: const InputDecoration(labelText: 'Email')),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _emailLoading ? null : _saveEmail,
                child: Text(_emailLoading ? 'Saving...' : 'Save'),
              ),
            ),
          ]),
          section('password', 'Change Password', [
            TextField(
              controller: _newPassword,
              obscureText: true,
              decoration:
                  const InputDecoration(labelText: 'New Password'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmPassword,
              obscureText: true,
              decoration:
                  const InputDecoration(labelText: 'Confirm Password'),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _passwordLoading ? null : _savePassword,
                child: Text(
                    _passwordLoading ? 'Updating...' : 'Change password'),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}
