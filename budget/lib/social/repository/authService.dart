import 'package:budget/social/models/profile.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/social/sync/sync_interfaces.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Result returned by [AuthGateway.signUp] indicating whether email verification
/// is still pending before a live session exists.
class AuthSignUpOutcome {
  const AuthSignUpOutcome({required this.needsEmailConfirmation});

  final bool needsEmailConfirmation;
}

/// Testable contract for Spendwise account & auth operations.
abstract interface class AuthGateway implements AuthClient {
  bool get isBackendConfigured;
  String? get currentUserEmail;

  Future<AuthSignUpOutcome> signUp({
    required String email,
    required String password,
    String? displayName,
  });

  Future<void> signIn({
    required String email,
    required String password,
  });

  Future<void> sendPasswordReset(String email);
  Future<void> signOut();
  Future<Profile?> fetchMyProfile();
  Future<void> deleteMyAccount();
}

/// Email/password authentication over Supabase (Google deferred, ADR-012).
///
/// Safe to instantiate and reference when Supabase is unconfigured — only the
/// network methods throw (with a clear message) if actually called without
/// config. Personal finance never requires being signed in.
class AuthService implements AuthClient, AuthGateway {
  SupabaseClient get _client => supabase;

  @override
  bool get isBackendConfigured => isSupabaseConfigured;

  @override
  bool get isSignedIn =>
      isSupabaseReady && _client.auth.currentUser != null;

  User? get currentUser =>
      isSupabaseReady ? _client.auth.currentUser : null;

  @override
  String? get currentUserId => currentUser?.id;

  @override
  String? get currentUserEmail => currentUser?.email;

  /// Emits on sign-in/out/token-refresh. Empty stream when unconfigured.
  Stream<AuthState> get onAuthStateChange =>
      isSupabaseReady ? _client.auth.onAuthStateChange : const Stream.empty();

  @override
  Future<AuthSignUpOutcome> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    _ensureReady();
    final AuthResponse response = await _client.auth.signUp(
      email: email,
      password: password,
      data: displayName == null ? null : {'full_name': displayName},
    );
    return AuthSignUpOutcome(needsEmailConfirmation: response.session == null);
  }

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    _ensureReady();
    await _client.auth.signInWithPassword(email: email, password: password);
  }

  @override
  Future<void> sendPasswordReset(String email) {
    _ensureReady();
    return _client.auth.resetPasswordForEmail(email);
  }

  @override
  Future<void> signOut() async {
    if (isSupabaseReady) await _client.auth.signOut();
  }

  /// Fetch the signed-in user's profile row (null if not signed in / not found).
  @override
  Future<Profile?> fetchMyProfile() async {
    final id = currentUserId;
    if (id == null) return null;
    final row =
        await _client.from('profiles').select().eq('id', id).maybeSingle();
    return row == null ? null : Profile.fromJson(row);
  }

  /// Deletes cloud personal tables, owned receipt objects, anonymizes the
  /// user's social profile, and removes the auth user via Postgres RPC.
  @override
  Future<void> deleteMyAccount() async {
    _ensureReady();
    await _client.rpc('delete_my_account');
    await signOut();
  }

  void _ensureReady() {
    if (!isSupabaseReady) {
      throw StateError(
        'Supabase is not configured. Provide SUPABASE_URL and '
        'SUPABASE_ANON_KEY via --dart-define to enable accounts.',
      );
    }
  }
}

/// Shared singleton; UI layers accept [AuthGateway] via injection for tests.
final AuthService authService = AuthService();
