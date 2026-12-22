import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, AuthRetryableFetchException;

import '../../services/app_log.dart';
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
  /// Inline feedback under the form (no toasts/snackbars by design).
  String? _error;
  bool _info = false;

  /// Hard cap for an auth request so a stalled network can never leave the
  /// button on "Signing in..." forever.
  static const Duration _authTimeout = Duration(seconds: 20);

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

  void _clearFeedback() {
    if (_error != null) {
      setState(() {
        _error = null;
        _info = false;
      });
    }
  }

  /// Short, human-readable reason for an auth failure.
  static String _describeError(Object e) {
    if (e is TimeoutException) {
      return 'Request timed out. Check your internet connection and try again.';
    }
    if (e is AuthException) {
      final msg = e.message.trim();
      final lower = msg.toLowerCase();
      final tls = lower.contains('handshake') ||
          lower.contains('certificate_verify') ||
          lower.contains('tls');
      if (tls) {
        return 'Could not establish a secure connection to the server. '
            'Check that the Windows date and time are correct and try again.';
      }
      final network = e is AuthRetryableFetchException ||
          lower.contains('socketexception') ||
          lower.contains('clientexception') ||
          lower.contains('failed host lookup') ||
          lower.contains('connection') ||
          lower.contains('timed out');
      if (network) {
        return 'Could not reach the server. Check your internet connection and try again.';
      }
      if (msg.isNotEmpty) {
        return msg[0].toUpperCase() + msg.substring(1);
      }
    }
    final line = e.toString().split('\n').first.trim();
    return line.isEmpty ? 'Something went wrong. Please try again.' : line;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _loading = true;
      _error = null;
      _info = false;
    });
    try {
      await action().timeout(_authTimeout);
    } catch (e) {
      // Flatten multiline TLS errors so the OS detail is kept in the log.
      final detail = e.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      appLog('auth: ${e.runtimeType}: $detail');
      if (mounted) {
        setState(() {
          _error = _describeError(e);
          _info = false;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signIn() => _run(() async {
        final auth = context.read<AuthService>();
        await auth.signIn(_email.text.trim(), _password.text);
        if (!mounted || !context.mounted) return;
        if (auth.isAuthenticated) {
          context.go('/');
        } else if (mounted) {
          setState(() {
            _error = 'Sign-in did not complete. Please try again.';
            _info = false;
          });
        }
      });

  Future<void> _signUp() => _run(() async {
        final auth = context.read<AuthService>();
        await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          displayName: _displayName.text.trim(),
        );
        if (!mounted) return;
        if (!auth.isAuthenticated) {
          // Email confirmation is on: the account exists but has no session
          // yet, so tell the user instead of looking stuck.
          setState(() {
            _error =
                'Account created. Check your email for a confirmation link, then sign in.';
            _info = true;
          });
        }
      });

  Future<void> _forgotPassword() => _run(() async {
        final auth = context.read<AuthService>();
        await auth.sendPasswordReset(_email.text.trim());
        if (!mounted) return;
        setState(() {
          _error = 'Password reset link sent. Check your email.';
          _info = true;
        });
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
      if (!mounted) return;
      setState(() {
        _error = 'Password updated.';
        _info = true;
      });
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

  /// Inline error/info banner shown inside the card (no toasts by design).
  Widget _feedbackBox(ThemeData theme) {
    final message = _error!;
    final bg = _info
        ? theme.colorScheme.secondaryContainer
        : theme.colorScheme.errorContainer;
    final fg = _info
        ? theme.colorScheme.onSecondaryContainer
        : theme.colorScheme.onErrorContainer;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_info ? Icons.info_outline : Icons.error_outline,
              size: 16, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message,
                style: theme.textTheme.bodySmall?.copyWith(color: fg)),
          ),
        ],
      ),
    );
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
        if (_error != null) _feedbackBox(theme),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () {
            _clearFeedback();
            context.go('/auth');
          },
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
        if (_error != null) _feedbackBox(theme),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () {
            _clearFeedback();
            setState(() => _showForgotPassword = false);
          },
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
          onTap: (_) => _clearFeedback(),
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
                    onPressed: () {
                      _clearFeedback();
                      setState(() => _showForgotPassword = true);
                    },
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
        if (_error != null) _feedbackBox(theme),
      ],
    );
  }
}
