import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Flutter test harness renders a minimal widget',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Text('Cashew web smoke test'),
      ),
    );

    expect(find.text('Cashew web smoke test'), findsOneWidget);
  });
}
