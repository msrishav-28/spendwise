import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widget-harness smoke test.
///
/// The substantive coverage for the new code lives in the pure-Dart suites under
/// `test/social/` (split engine, balance calculator, JSON parse helpers, model
/// `fromJson` tolerance, and the Supabase offline-safety contract) — those don't
/// depend on the app's widget graph and run deterministically.
///
/// A full widget test that mounts the app's own screens is intentionally NOT here
/// yet: the app's widget graph transitively imports `win32` 5.0.6, which does not
/// compile on Dart 3.12 (it references the removed `UnmodifiableUint8ListView`).
/// `win32` is a Windows-only dependency — the web build (`flutter build web`)
/// gates it out and is green — but it blocks compiling app-widget tests under
/// this toolchain. Bumping `win32` to a Dart-3.12-compatible release (a small,
/// Windows-only change) is a tracked follow-up; see docs/08_TASK_TRACKER.md.
void main() {
  testWidgets('flutter_test harness renders a Material widget tree',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('Spendwise test harness'))),
      ),
    );

    expect(find.text('Spendwise test harness'), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
  });
}
