import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../services/auth_service.dart';

/// Port of src/pages/Auth.tsx — Sign In / Sign Up tabs, forgot password and
/// password-reset forms in a centered card.
class AuthPage extends StatefulWidget {
  const AuthPage({super.key, this.signup = false});
  final bool signup;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs =
      TabController(length: 2, vsync: this, initialIndex: widget.signup ? 1 : 0);
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _displayName = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _loading = false;
  bool _showForgotPassword = false;

  @override
  void dispose() {
    _tabs.dispose();
    _email.dispose();
    _password.dispose();
    _displayName.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _loading = true);
    try {
      await action();
    } catch (e) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signIn() => _run(() async {
        final auth = context.read<AuthService>();
        await auth.signIn(_email.text.trim(), _password.text);
        if (mounted && context.mounted) context.go('/');
      });

  Future<void> _signUp() => _run(() async {
        final auth = context.read<AuthService>();
        await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          displayName: _displayName.text.trim(),
        );
      });

  Future<void> _forgotPassword() => _run(() async {
        final auth = context.read<AuthService>();
        await auth.sendPasswordReset(_email.text.trim());
      });

  Future<void> _updatePassword() async {
    if (_newPassword.text != _confirmPassword.text) {
      return;
    }
    if (_newPassword.text.length < 6) {
      return;
    }
    await _run(() async {
      final auth = context.read<AuthService>();
      await auth.updatePassword(_newPassword.text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The web page reads ?type=recovery from the URL.
    final isPasswordReset =
        GoRouterState.of(context).uri.queryParameters['type'] == 'recovery';

    return Scaffold(
      body: Center(
        child: Padding(
          // No scrolling: the card is sized to fit the small auth window.
          padding: const EdgeInsets.all(12),
          child: Card(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 448),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: isPasswordReset
                    ? _buildResetForm(theme)
                    : _showForgotPassword
                        ? _buildForgotForm(theme)
                        : _buildTabs(theme),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(String title, String subtitle) {
    final theme = Theme.of(context);
    return Column(children: [
      Text(title,
          style: theme.textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(subtitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      const SizedBox(height: 24),
    ]);
  }

  Widget _buildResetForm(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header('Reset Your Password', 'Enter your new password below'),
        TextField(
          controller: _newPassword,
          obscureText: true,
          decoration: const InputDecoration(
              labelText: 'New Password',
              helperText: 'Enter your new password'),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _confirmPassword,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Confirm Password'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _loading ? null : _updatePassword,
          child: Text(_loading ? 'Updating...' : 'Update Password'),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => context.go('/auth'),
          icon: const Icon(Icons.arrow_back, size: 16),
          label: const Text('Back to Sign In'),
        ),
      ],
    );
  }

  Widget _buildForgotForm(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header('Forgot Password',
            "Enter your email address and we'll send you a link to reset your password"),
        TextField(
          controller: _email,
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _loading ? null : _forgotPassword,
          child: Text(_loading ? 'Sending...' : 'Send Reset Link'),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => setState(() => _showForgotPassword = false),
          icon: const Icon(Icons.arrow_back, size: 16),
          label: const Text('Back to Sign In'),
        ),
      ],
    );
  }

  Widget _buildTabs(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header('Welcome to WorshipLyrics.me',
            'Sign in to create and manage worship lyrics, chords, hymns '
            'and slide decks'),
        TabBar(
          controller: _tabs,
          tabs: const [Tab(text: 'Sign In'), Tab(text: 'Sign Up')],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 330,
          child: TabBarView(
            controller: _tabs,
            children: [
              // Sign in
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                      controller: _email,
                      decoration: const InputDecoration(labelText: 'Email')),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                    onSubmitted: (_) => _signIn(),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _loading ? null : _signIn,
                    child: Text(_loading ? 'Signing in...' : 'Sign In'),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => _showForgotPassword = true),
                    child: Text(
                      'Forgot your password?',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              // Sign up
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                      controller: _displayName,
                      decoration:
                          const InputDecoration(labelText: 'Display Name')),
                  const SizedBox(height: 16),
                  TextField(
                      controller: _email,
                      decoration: const InputDecoration(labelText: 'Email')),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'Password', helperText: 'At least 6 characters'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _loading ? null : _signUp,
                    child: Text(_loading ? 'Creating account...' : 'Sign Up'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
