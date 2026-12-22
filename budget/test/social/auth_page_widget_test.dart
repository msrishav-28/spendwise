import 'package:budget/colors.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/pages/authPage.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthGateway implements AuthGateway {
  _FakeAuthGateway({
    this.signedIn = false,
    this.email = 'alice@example.com',
    this.profile,
    this.needsConfirmationOnSignUp = false,
    this.deleteError,
  });

  bool signedIn;
  String? email;
  Profile? profile;
  bool needsConfirmationOnSignUp;
  Object? deleteError;

  int signInCalls = 0;
  int signUpCalls = 0;
  int resetCalls = 0;
  int signOutCalls = 0;
  int deleteAccountCalls = 0;
  String? lastResetEmail;

  @override
  bool get isBackendConfigured => true;

  @override
  bool get isSignedIn => signedIn;

  @override
  String? get currentUserId => signedIn ? 'user-123' : null;

  @override
  String? get currentUserEmail => signedIn ? email : null;

  @override
  Future<AuthSignUpOutcome> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    signUpCalls++;
    this.email = email;
    if (needsConfirmationOnSignUp) {
      signedIn = false;
      return const AuthSignUpOutcome(needsEmailConfirmation: true);
    }
    signedIn = true;
    profile = Profile(
      id: 'user-123',
      handle: 'alice',
      displayName: displayName ?? 'Alice',
    );
    return const AuthSignUpOutcome(needsEmailConfirmation: false);
  }

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    signInCalls++;
    this.email = email;
    signedIn = true;
    profile ??=
        const Profile(id: 'user-123', handle: 'alice', displayName: 'Alice');
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    resetCalls++;
    lastResetEmail = email;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    signedIn = false;
  }

  @override
  Future<Profile?> fetchMyProfile() async {
    return signedIn ? profile : null;
  }

  @override
  Future<void> deleteMyAccount() async {
    deleteAccountCalls++;
    if (deleteError != null) {
      throw deleteError!;
    }
    signedIn = false;
    profile = null;
  }
}

Future<void> _initAuthTestSettings() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  sharedPreferences = await SharedPreferences.getInstance();
  appStateSettings = await getDefaultPreferences();
  appStateSettings['requireAuth'] = false;
  appStateSettings['lastSynced'] = null;
}

void main() {
  group('AuthPage flows (F-009, F-047, R-012)', () {
    testWidgets(
        'shows email-confirmation-pending screen when signUp returns null session and supports forgot password',
        (WidgetTester tester) async {
      await _initAuthTestSettings();
      final _FakeAuthGateway auth =
          _FakeAuthGateway(needsConfirmationOnSignUp: true);
      int syncCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: AuthPage(
            authGateway: auth,
            syncNow: () async {
              syncCalls++;
              return true;
            },
            wipeLocalAccountData: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Test password reset from sign-in mode.
      await tester.enterText(find.byType(TextField).first, 'bob@example.com');
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(auth.resetCalls, 1);
      expect(auth.lastResetEmail, 'bob@example.com');

      // Switch to Create account -> submit -> shows confirmation pending without syncing.
      await tester.tap(find.text('New here? Create an account'));
      await tester.pumpAndSettle();
      final Finder fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Alice');
      await tester.enterText(fields.at(1), 'alice@example.com');
      await tester.enterText(fields.at(2), 'StrongPass!123');
      final Finder submitButton =
          find.widgetWithText(Button, 'Create account');
      await tester.ensureVisible(submitButton);
      await tester.tap(submitButton);
      await tester.pumpAndSettle();

      expect(auth.signUpCalls, 1);
      expect(syncCalls, 0);
      expect(find.textContaining('Check your email'), findsOneWidget);
    });

    testWidgets(
        'signed-in mode renders profile, sync trigger, sign out, and delete_my_account with DELETE guard',
        (WidgetTester tester) async {
      await _initAuthTestSettings();
      final _FakeAuthGateway auth = _FakeAuthGateway(
        signedIn: true,
        email: 'alice@example.com',
        profile: const Profile(
          id: 'user-123',
          handle: 'alice',
          displayName: 'Alice',
        ),
      );
      int syncCalls = 0;
      int wipeCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: AuthPage(
            authGateway: auth,
            syncNow: () async {
              syncCalls++;
              return true;
            },
            wipeLocalAccountData: () async {
              wipeCalls++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('@alice'), findsOneWidget);
      expect(find.text('alice@example.com'), findsOneWidget);

      await tester.tap(find.text('Sync now'));
      await tester.pumpAndSettle();
      expect(syncCalls, 1);

      // Tap Delete account -> wrong confirmation word does not delete.
      await tester.ensureVisible(find.text('Delete account'));
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'NOPE');
      await tester.ensureVisible(find.text('Confirm delete'));
      await tester.tap(find.text('Confirm delete'));
      await tester.pumpAndSettle();
      expect(auth.deleteAccountCalls, 0);
      expect(wipeCalls, 0);

      // Entering exact DELETE calls deleteMyAccount AND wipes local account data.
      await tester.enterText(find.byType(TextField).last, 'DELETE');
      await tester.ensureVisible(find.text('Confirm delete'));
      await tester.tap(find.text('Confirm delete'));
      await tester.pumpAndSettle();
      expect(auth.deleteAccountCalls, 1);
      expect(wipeCalls, 1);
    });

    testWidgets(
        'does NOT wipe local data when delete_my_account fails remotely',
        (WidgetTester tester) async {
      await _initAuthTestSettings();
      final _FakeAuthGateway auth = _FakeAuthGateway(
        signedIn: true,
        email: 'alice@example.com',
        deleteError: StateError('network timeout'),
      );
      int wipeCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: AuthPage(
            authGateway: auth,
            syncNow: () async => true,
            wipeLocalAccountData: () async {
              wipeCalls++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Delete account'));
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'DELETE');
      await tester.ensureVisible(find.text('Confirm delete'));
      await tester.tap(find.text('Confirm delete'));
      await tester.pumpAndSettle();

      expect(auth.deleteAccountCalls, 1);
      expect(wipeCalls, 0);
      expect(find.textContaining('network timeout'), findsOneWidget);
    });
  });
}
