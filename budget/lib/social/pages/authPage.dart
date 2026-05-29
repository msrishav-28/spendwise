import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/personalSync.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

/// Email/password sign-in / sign-up for Spendwise accounts (cloud + social).
///
/// Built from Cashew's own widgets (TextInput/Button/TextFont) to stay native.
/// Personal finance never requires this — it gates only the social/cloud layer.
/// Pops `true` on success. NEEDS runtime/visual validation (and a live Supabase
/// project + email-confirmation off) to verify the flow end-to-end.
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  bool _isSignUp = false;
  bool _loading = false;
  String? _error;

  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_isSignUp) {
        await authService.signUp(
          email: email,
          password: password,
          displayName: _name.text.trim().isEmpty ? null : _name.text.trim(),
        );
      } else {
        await authService.signIn(email: email, password: password);
      }
      // Push this device's data up and pull anything already in the cloud.
      personalSync.syncNow();
      if (mounted) Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isSupabaseConfigured) {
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
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                child: TextFont(
                  text: _error!,
                  fontSize: 14,
                  maxLines: 5,
                  textColor: Theme.of(context).colorScheme.error,
                ),
              ),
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
            const SizedBox(height: 8),
            TextButton(
              onPressed: _loading
                  ? null
                  : () => setState(() {
                        _isSignUp = !_isSignUp;
                        _error = null;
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
}
