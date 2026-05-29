import 'package:budget/social/models/profile.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Email/password authentication over Supabase (Google deferred, ADR-012).
///
/// Safe to instantiate and reference when Supabase is unconfigured — only the
/// network methods throw (with a clear message) if actually called without
/// config. Personal finance never requires being signed in.
class AuthService {
  SupabaseClient get _client => supabase;

  bool get isSignedIn =>
      isSupabaseReady && _client.auth.currentUser != null;

  User? get currentUser =>
      isSupabaseReady ? _client.auth.currentUser : null;

  String? get currentUserId => currentUser?.id;

  /// Emits on sign-in/out/token-refresh. Empty stream when unconfigured.
  Stream<AuthState> get onAuthStateChange =>
      isSupabaseReady ? _client.auth.onAuthStateChange : const Stream.empty();

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    String? displayName,
  }) {
    _ensureReady();
    return _client.auth.signUp(
      email: email,
      password: password,
      data: displayName == null ? null : {'full_name': displayName},
    );
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    _ensureReady();
    return _client.auth.signInWithPassword(email: email, password: password);
  }

  Future<void> sendPasswordReset(String email) {
    _ensureReady();
    return _client.auth.resetPasswordForEmail(email);
  }

  Future<void> signOut() async {
    if (isSupabaseReady) await _client.auth.signOut();
  }

  /// Fetch the signed-in user's profile row (null if not signed in / not found).
  Future<Profile?> fetchMyProfile() async {
    final id = currentUserId;
    if (id == null) return null;
    final row =
        await _client.from('profiles').select().eq('id', id).maybeSingle();
    return row == null ? null : Profile.fromJson(row);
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

/// Shared singleton (the app has no DI container; matches existing global style).
final AuthService authService = AuthService();
