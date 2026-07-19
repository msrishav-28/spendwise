import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:flutter_test/flutter_test.dart';

/// Offline-first safety contract (budget/lib/social/supabaseConfig.dart).
///
/// The whole personal-finance app must work with NO Supabase keys. These tests
/// pin that: with no --dart-defines, Supabase is "not configured", never "ready",
/// initializeSupabase() is a safe no-op that never throws, and AuthService
/// reports signed-out without touching a client. (Boot mirrors this for Firebase
/// via the try/catch guard in main.dart.)
void main() {
  test('unconfigured by default (no --dart-define supplied)', () {
    expect(isSupabaseConfigured, isFalse);
    expect(isSupabaseReady, isFalse);
  });

  test('initializeSupabase is a no-op that never throws when unconfigured',
      () async {
    await initializeSupabase(); // must complete
    expect(isSupabaseReady, isFalse);
  });

  test('AuthService reports signed-out and does not touch a client', () {
    expect(authService.isSignedIn, isFalse);
    expect(authService.currentUser, isNull);
    expect(authService.currentUserId, isNull);
  });
}
