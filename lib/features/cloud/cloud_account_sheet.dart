import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../app/widgets.dart';
import '../../core/formatting.dart';
import '../../services/supabase_sync_service.dart';

Future<void> showCloudAccountSheet(
  BuildContext context, {
  required SupabaseSyncService syncService,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => CloudAccountSheet(syncService: syncService),
);

class CloudAccountSheet extends StatefulWidget {
  const CloudAccountSheet({
    super.key,
    required this.syncService,
    this.requireSignIn = false,
  });

  final SupabaseSyncService syncService;
  final bool requireSignIn;

  @override
  State<CloudAccountSheet> createState() => _CloudAccountSheetState();
}

class _CloudAccountSheetState extends State<CloudAccountSheet> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _codeController = TextEditingController();
  final _newPasswordController = TextEditingController();

  bool _createMode = false;
  bool _submittingAuth = false;
  _ResetStep _resetStep = _ResetStep.none;
  String? _statusMessage;
  bool _statusIsError = false;

  SupabaseSyncService get _sync => widget.syncService;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _codeController.dispose();
    _newPasswordController.dispose();
    super.dispose();
  }

  Future<void> _sendResetCode() async {
    setState(() {
      _submittingAuth = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      await _sync.requestPasswordReset(email: _emailController.text);
      if (!mounted) return;
      setState(() {
        _resetStep = _ResetStep.enterCode;
        _statusMessage =
            'If an account exists for that email, a reset code is on its way.';
        _statusIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = errorMessage(error);
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _submittingAuth = false);
    }
  }

  Future<void> _submitNewPassword() async {
    setState(() {
      _submittingAuth = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      await _sync.resetPasswordWithCode(
        email: _emailController.text,
        code: _codeController.text,
        newPassword: _newPasswordController.text,
      );
      if (!mounted) return;
      _codeController.clear();
      _newPasswordController.clear();
      _passwordController.clear();
      setState(() {
        _resetStep = _ResetStep.none;
        _statusMessage = 'Password updated. You are signed in and synced.';
        _statusIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = errorMessage(error);
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _submittingAuth = false);
    }
  }

  Future<void> _submitAuth() async {
    setState(() {
      _submittingAuth = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      if (_createMode) {
        final result = await _sync.signUp(
          email: _emailController.text,
          password: _passwordController.text,
        );
        if (!mounted) return;
        setState(() {
          _statusMessage = result.message;
          _statusIsError = false;
          if (!result.signedIn) {
            _createMode = false;
          }
        });
      } else {
        await _sync.signIn(
          email: _emailController.text,
          password: _passwordController.text,
        );
        if (!mounted) return;
        _passwordController.clear();
        setState(() {
          _statusMessage = 'Signed in and synced.';
          _statusIsError = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = errorMessage(error);
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _submittingAuth = false);
      }
    }
  }

  Future<void> _runManualSync() async {
    setState(() {
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      await _sync.syncNow();
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Library and practice history are up to date.';
        _statusIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = errorMessage(error);
        _statusIsError = true;
      });
    }
  }

  Future<void> _signOut() async {
    await _sync.signOut();
    if (!mounted) return;
    setState(() {
      _statusMessage = 'Signed out. Local data remains on this device.';
      _statusIsError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);

    final panel = AnimatedBuilder(
      animation: _sync,
      builder: (context, _) {
        final message = _statusMessage ?? _sync.lastError;
        final isError = _statusMessage != null
            ? _statusIsError
            : _sync.lastError != null;

        return Padding(
          padding: EdgeInsets.only(bottom: viewInsets.bottom),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.borderStrong,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.requireSignIn
                                  ? 'Welcome to Mistake Log'
                                  : 'Cloud & AI',
                              style: theme.textTheme.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.requireSignIn
                                  ? 'Sign in to sync your study data across devices.'
                                  : 'Sync your mistake log across devices and run AI tutor workflows.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (!widget.requireSignIn)
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, size: 19),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SurfaceCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Column(
                      children: [
                        _StatusLine(
                          label: 'Supabase Cloud',
                          value: _sync.isReadyForApp
                              ? 'Synced'
                              : _sync.isAuthenticated
                              ? 'Initial sync required'
                              : _sync.isSupabaseConfigured
                              ? 'Ready to sign in'
                              : 'Not configured',
                          dotColor: _sync.isReadyForApp
                              ? colors.success
                              : _sync.isAuthenticated
                              ? colors.warning
                              : _sync.isSupabaseConfigured
                              ? colors.warning
                              : colors.textMuted,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Divider(height: 1, color: colors.border),
                        ),
                        _StatusLine(
                          label: 'AI Tutor & Generation',
                          value: _sync.isAiConfigured
                              ? 'Connected'
                              : 'Not configured',
                          dotColor: _sync.isAiConfigured
                              ? colors.success
                              : colors.textMuted,
                        ),
                      ],
                    ),
                  ),
                  if (message != null && message.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    MessageBanner(
                      message: message,
                      isError: isError,
                      isSuccess: !isError,
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (!_sync.isSupabaseConfigured)
                    const MessageBanner(
                      message: 'Cloud sign-in is unavailable in this build. Install the configured Mistake Log app.',
                      isError: true,
                    )
                  else if (_sync.isAuthenticated)
                    _buildSignedInSection(context, colors, theme)
                  else
                    _buildAuthSection(context, colors, theme),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!widget.requireSignIn) return panel;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: panel,
          ),
        ),
      ),
    );
  }

  Widget _buildSignedInSection(
    BuildContext context,
    AppColors colors,
    ThemeData theme,
  ) {
    final lastSyncText = !_sync.isReadyForApp
        ? 'Sign in and complete the first sync to continue.'
        : _sync.lastSyncedAt != null
        ? 'Last synced ${formatRelativeDate(_sync.lastSyncedAt!)}'
        : 'Pending initial sync';

    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Account', style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          Text(
            _sync.userEmail ?? 'Signed in',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 3),
          Text(lastSyncText, style: theme.textTheme.bodySmall),
          const SizedBox(height: 14),
          Row(
            children: [
              FilledButton(
                key: const ValueKey('cloud-sync-now-button'),
                onPressed: _sync.isSyncing ? null : _runManualSync,
                child: Text(_sync.isSyncing ? 'Syncing…' : 'Sync now'),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                key: const ValueKey('cloud-sign-out-button'),
                onPressed: _sync.isSyncing ? null : _signOut,
                child: const Text('Sign out'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAuthSection(
    BuildContext context,
    AppColors colors,
    ThemeData theme,
  ) {
    if (_resetStep != _ResetStep.none) {
      return _buildResetSection(context, colors, theme);
    }
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ChoiceChip(
                key: const ValueKey('cloud-mode-signin'),
                label: const Text('Sign in'),
                selected: !_createMode,
                onSelected: (_) => setState(() => _createMode = false),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                key: const ValueKey('cloud-mode-signup'),
                label: const Text('Create account'),
                selected: _createMode,
                onSelected: (_) => setState(() => _createMode = true),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('cloud-email-field'),
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Email',
              hintText: 'you@example.com',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('cloud-password-field'),
            controller: _passwordController,
            obscureText: true,
            onSubmitted: (_) {
              if (!_submittingAuth) _submitAuth();
            },
            decoration: const InputDecoration(
              labelText: 'Password',
              hintText: 'At least 6 characters',
            ),
          ),
          if (!_createMode)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const ValueKey('cloud-forgot-password-button'),
                onPressed: _submittingAuth
                    ? null
                    : () => setState(() {
                        _resetStep = _ResetStep.enterEmail;
                        _statusMessage = null;
                      }),
                child: const Text('Forgot password?'),
              ),
            )
          else
            const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('cloud-submit-auth-button'),
              onPressed: _submittingAuth ? null : _submitAuth,
              child: Text(
                _submittingAuth
                    ? 'Working…'
                    : (_createMode
                          ? 'Create account & sync'
                          : 'Sign in & sync'),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Your log works offline first. Signing in merges local mistakes, generated questions, practice sessions, and AI analyses with Supabase.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildResetSection(
    BuildContext context,
    AppColors colors,
    ThemeData theme,
  ) {
    final enteringCode = _resetStep == _ResetStep.enterCode;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Reset password', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            enteringCode
                ? 'Enter the code from the email and choose a new password.'
                : 'We will email you a code to reset your password.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('cloud-email-field'),
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            enabled: !enteringCode,
            decoration: const InputDecoration(
              labelText: 'Email',
              hintText: 'you@example.com',
            ),
          ),
          if (enteringCode) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('cloud-reset-code-field'),
              controller: _codeController,
              keyboardType: TextInputType.number,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Reset code',
                hintText: 'Code from email',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('cloud-new-password-field'),
              controller: _newPasswordController,
              obscureText: true,
              onSubmitted: (_) {
                if (!_submittingAuth) _submitNewPassword();
              },
              decoration: const InputDecoration(
                labelText: 'New password',
                hintText: 'At least 6 characters',
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('cloud-reset-submit-button'),
              onPressed: _submittingAuth
                  ? null
                  : (enteringCode ? _submitNewPassword : _sendResetCode),
              child: Text(
                _submittingAuth
                    ? 'Working…'
                    : (enteringCode ? 'Update password' : 'Send reset code'),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              TextButton(
                onPressed: _submittingAuth
                    ? null
                    : () => setState(() {
                        _resetStep = _ResetStep.none;
                        _statusMessage = null;
                      }),
                child: const Text('Back to sign in'),
              ),
              const Spacer(),
              if (enteringCode)
                TextButton(
                  onPressed: _submittingAuth ? null : _sendResetCode,
                  child: const Text('Resend code'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _ResetStep { none, enterEmail, enterCode }

class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.label,
    required this.value,
    required this.dotColor,
  });

  final String label;
  final String value;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
          ),
        ),
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(
          value,
          style: theme.textTheme.labelMedium?.copyWith(color: colors.text),
        ),
      ],
    );
  }
}
