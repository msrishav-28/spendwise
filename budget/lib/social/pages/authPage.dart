import 'package:budget/colors.dart';
import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/sync/supabase_personal_sync.dart';
import 'package:provider/provider.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

Future<void> _defaultWipeLocalAccountData() async {
  await sharedPreferences.remove('lastSignedInUserId');
  await updateSettings('lastSynced', null, updateGlobalState: false);
  await updateSettings('currentUserEmail', '', updateGlobalState: false);
  await database.deleteEverything();
  await initializeDefaultDatabase();
}

/// Email/password sign-in, sign-up, confirmation-pending, signed-in profile,
/// password reset, sync status, and in-app `delete_my_account` flow.
///
/// Built with Cashew's native Material 3 design tokens and widgets (`TextInput`,
/// `Button`, `SettingsContainer`, `TextFont`, `getColor(context, ...)`).
class AuthPage extends StatefulWidget {
  const AuthPage({
    this.authGateway,
    this.syncNow,
    this.wipeLocalAccountData,
    super.key,
  });

  final AuthGateway? authGateway;
  final Future<bool> Function()? syncNow;
  final Future<void> Function()? wipeLocalAccountData;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  bool _isSignUp = false;
  bool _loading = false;
  bool _syncing = false;
  bool _showDeleteConfirm = false;
  String? _error;
  String? _infoMessage;
  String? _pendingConfirmationEmail;
  Profile? _profile;
  bool _loadingProfile = false;

  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _deleteConfirmController =
      TextEditingController();

  AuthGateway get _auth => widget.authGateway ?? authService;
  Future<bool> _runSync() async {
    if (widget.syncNow != null) return widget.syncNow!();
    if (!mounted || appStateSettings['previewDemo'] == true) return false;
    final coordinator = context.read<RuntimePersonalSyncCoordinator?>();
    if (coordinator == null) return false;
    return coordinator.syncPersonalLedgerNow(
      confirmAccountSwitch: ({required previousUserId, required nextUserId}) async {
        if (!mounted) return false;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('Switch accounts on this device?'),
            content: const Text('Syncing this account will erase the previous account’s local ledger, scanner templates and any unsynced edits from this device. Cloud records will be kept.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Erase local data and switch')),
            ],
          ),
        );
        return mounted && confirmed == true;
      },
    );
  }

  Future<void> Function() get _wipeLocal =>
      widget.wipeLocalAccountData ?? _defaultWipeLocalAccountData;

  @override
  void initState() {
    super.initState();
    if (_auth.isSignedIn) {
      _loadProfile();
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _deleteConfirmController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (_loadingProfile) return;
    setState(() => _loadingProfile = true);
    try {
      final Profile? loaded = await _auth.fetchMyProfile();
      if (!mounted) return;
      setState(() => _profile = loaded);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  Future<void> _submit() async {
    if (_loading) return;
    final String email = _email.text.trim();
    final String password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _error = 'Enter your email and password.';
        _infoMessage = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
    });
    try {
      if (_isSignUp) {
        final AuthSignUpOutcome outcome = await _auth.signUp(
          email: email,
          password: password,
          displayName: _name.text.trim().isEmpty ? null : _name.text.trim(),
        );
        if (outcome.needsEmailConfirmation) {
          if (!mounted) return;
          setState(() {
            _pendingConfirmationEmail = email;
          });
          return;
        }
      } else {
        await _auth.signIn(email: email, password: password);
      }
      if (!mounted) return;
      final synced = await _runSync();
      if (!mounted) return;
      if (synced) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _infoMessage = 'Signed in. Sync did not finish.');
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendPasswordReset(String rawEmail) async {
    if (_loading) return;
    final String email = rawEmail.trim();
    if (email.isEmpty) {
      setState(() {
        _error = 'Enter your email first to reset your password.';
        _infoMessage = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
    });
    try {
      await _auth.sendPasswordReset(email);
      if (!mounted) return;
      setState(() {
        _infoMessage = 'Password reset link sent to $email.';
      });
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _triggerManualSync() async {
    if (_syncing || _loading) return;
    setState(() {
      _syncing = true;
      _error = null;
      _infoMessage = null;
    });
    try {
      final bool synced = await _runSync();
      if (!mounted) return;
      setState(() {
        _infoMessage = synced
            ? 'Synced just now.'
            : 'Sync did not finish. Try again when connected.';
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _signOut() async {
    if (_loading || _syncing) return;
    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
    });
    try {
      await _auth.signOut();
      if (!mounted) return;
      setState(() {
        _profile = null;
        _showDeleteConfirm = false;
        _deleteConfirmController.clear();
        _infoMessage = 'Signed out cleanly.';
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmAndDeleteAccount() async {
    if (_loading) return;
    if (_deleteConfirmController.text.trim() != 'DELETE') {
      setState(() {
        _error = 'Type DELETE exactly to confirm permanent account deletion.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
    });
    try {
      await _auth.deleteMyAccount();
      await _wipeLocal();
      if (!mounted) return;
      setState(() {
        _profile = null;
        _showDeleteConfirm = false;
        _deleteConfirmController.clear();
        _infoMessage = 'Account deleted and local data cleared.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_auth.isBackendConfigured) {
      return Scaffold(
        appBar: AppBar(title: const Text('Account')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: TextFont(
              text: 'Cloud accounts are not configured in this build.',
              fontSize: 16,
              textAlign: TextAlign.center,
              maxLines: 4,
            ),
          ),
        ),
      );
    }

    if (_auth.isSignedIn) {
      return _buildSignedInView(context);
    }

    if (_pendingConfirmationEmail != null) {
      return _buildPendingConfirmationView(context);
    }

    return _buildSignedOutView(context);
  }

  Widget _buildSignedInView(BuildContext context) {
    final String email = _auth.currentUserEmail ?? '';
    final String displayName = _profile?.displayName ?? 'Spendwise Account';
    final String handle = _profile?.handle ?? '';
    final Color cardColor = getColor(context, 'lightDarkAccentHeavyLight');

    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFont(
                    text: displayName,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    maxLines: 2,
                  ),
                  if (handle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    TextFont(
                      text: '@$handle',
                      fontSize: 15,
                      textColor: getColor(context, 'textLight'),
                      maxLines: 1,
                    ),
                  ],
                  if (email.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    TextFont(
                      text: email,
                      fontSize: 14,
                      textColor: getColor(context, 'textLight'),
                      maxLines: 2,
                    ),
                  ],
                  if (_loadingProfile)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
            if (_error != null) _buildMessageBanner(context, _error!, true),
            if (_infoMessage != null)
              _buildMessageBanner(context, _infoMessage!, false),
            const SizedBox(height: 14),
            SettingsContainer(
              title: _syncing ? 'Syncing…' : 'Sync now',
              description: appStateSettings['lastSynced'] != null
                  ? 'Last synced: ${appStateSettings['lastSynced']}'
                  : 'Push and pull cloud backup',
              icon: Icons.sync_rounded,
              isOutlined: true,
              onTap: _triggerManualSync,
            ),
            if (email.isNotEmpty)
              SettingsContainer(
                title: 'Reset password',
                description: 'Send password reset email',
                icon: Icons.lock_reset_rounded,
                isOutlined: true,
                onTap: () => _sendPasswordReset(email),
              ),
            SettingsContainer(
              title: 'Sign out',
              description: 'Keep local personal data on this device',
              icon: Icons.logout_rounded,
              isOutlined: true,
              onTap: _signOut,
            ),
            const SizedBox(height: 12),
            if (!_showDeleteConfirm)
              SettingsContainer(
                title: 'Delete account',
                description: 'Permanently delete cloud account and local ledger',
                icon: Icons.delete_forever_rounded,
                isOutlined: true,
                onTap: () {
                  setState(() {
                    _showDeleteConfirm = true;
                    _error = null;
                  });
                },
              )
            else
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer.withValues(
                        alpha: 0.35,
                      ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFont(
                      text: 'Permanently delete account?',
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      textColor: Theme.of(context).colorScheme.error,
                      maxLines: 2,
                    ),
                    const SizedBox(height: 6),
                    const TextFont(
                      text:
                          'Deletes your personal cloud data, owned receipt files, and clears this device. Shared group ledgers remain balanced under Deleted User.',
                      fontSize: 13,
                      maxLines: 5,
                    ),
                    const SizedBox(height: 10),
                    TextInput(
                      labelText: 'Type DELETE to confirm',
                      controller: _deleteConfirmController,
                      padding: EdgeInsetsDirectional.zero,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: _loading
                                ? null
                                : () => setState(() {
                                      _showDeleteConfirm = false;
                                      _deleteConfirmController.clear();
                                      _error = null;
                                    }),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Button(
                            label: _loading ? 'Deleting…' : 'Confirm delete',
                            color: Theme.of(context).colorScheme.error,
                            expandedLayout: true,
                            onTap: _confirmAndDeleteAccount,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingConfirmationView(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Confirm your email')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.mark_email_read_rounded,
                size: 56,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              const TextFont(
                text: 'Check your email',
                fontSize: 22,
                fontWeight: FontWeight.bold,
                textAlign: TextAlign.center,
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              TextFont(
                text:
                    'We sent a verification link to $_pendingConfirmationEmail. Confirm your address, then sign in.',
                fontSize: 15,
                textAlign: TextAlign.center,
                maxLines: 5,
              ),
              const SizedBox(height: 24),
              Button(
                label: 'Back to sign in',
                expandedLayout: true,
                onTap: () {
                  setState(() {
                    _pendingConfirmationEmail = null;
                    _isSignUp = false;
                    _error = null;
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSignedOutView(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isSignUp ? 'Create account' : 'Sign in')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: TextFont(
                text: _isSignUp
                    ? 'Create your Spendwise account'
                    : 'Welcome back',
                fontSize: 24,
                fontWeight: FontWeight.bold,
                maxLines: 2,
              ),
            ),
            if (_isSignUp) ...[
              TextInput(labelText: 'Name', controller: _name, autoFocus: true),
              const SizedBox(height: 10),
            ],
            TextInput(
              labelText: 'Email',
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autoFocus: !_isSignUp,
            ),
            const SizedBox(height: 10),
            TextInput(
              labelText: 'Password',
              controller: _password,
              obscureText: true,
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) _buildMessageBanner(context, _error!, true),
            if (_infoMessage != null)
              _buildMessageBanner(context, _infoMessage!, false),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Button(
                label: _loading
                    ? 'Please wait…'
                    : (_isSignUp ? 'Create account' : 'Sign in'),
                expandedLayout: true,
                onTap: () {
                  _submit();
                },
              ),
            ),
            if (!_isSignUp) ...[
              const SizedBox(height: 4),
              TextButton(
                onPressed: _loading
                    ? null
                    : () => _sendPasswordReset(_email.text),
                child: const Text('Forgot password?'),
              ),
            ],
            const SizedBox(height: 4),
            TextButton(
              onPressed: _loading
                  ? null
                  : () => setState(() {
                        _isSignUp = !_isSignUp;
                        _error = null;
                        _infoMessage = null;
                      }),
              child: Text(_isSignUp
                  ? 'Have an account? Sign in'
                  : 'New here? Create an account'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBanner(
    BuildContext context,
    String text,
    bool isError,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
      child: TextFont(
        text: text,
        fontSize: 14,
        maxLines: 5,
        textColor: isError
            ? Theme.of(context).colorScheme.error
            : Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
