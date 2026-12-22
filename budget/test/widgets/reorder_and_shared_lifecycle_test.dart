import 'dart:async';

import 'package:budget/colors.dart';
import 'package:budget/modified/reorderable_list.dart' as modified;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/fadeIn.dart';
import 'package:budget/widgets/pinWheelReveal.dart';
import 'package:budget/widgets/selectCategoryImage.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:implicitly_animated_reorderable_list/implicitly_animated_reorderable_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initWidgetSettings() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  sharedPreferences = await SharedPreferences.getInstance();
  appStateSettings = await getDefaultPreferences();
}

void main() {
  group('Task 4.1 lifecycle/controller/timer leaks (F-042/F-049/F-050)', () {
    testWidgets('SlideFadeTransition cancels delayed timer on dispose',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      await tester.pumpWidget(
        MaterialApp(
          home: SlideFadeTransition(
            delayStart: const Duration(milliseconds: 500),
            animate: true,
            child: const Text('slide'),
          ),
        ),
      );
      expect(find.text('slide'), findsOneWidget);
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      // Would throw "A Timer is still pending..." if delay timer leaked.
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('AnimateFABDelayed cancels delayed timer on dispose',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      appStateSettings['appAnimations'] = 2; // AppAnimations.all.index
      await tester.pumpWidget(
        const MaterialApp(
          home: AnimateFABDelayed(
            delay: Duration(milliseconds: 500),
            fab: FloatingActionButton(onPressed: null, child: Icon(Icons.add)),
          ),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('PinWheelReveal cancels delay timer on dispose and guards mounted',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      await tester.pumpWidget(
        const MaterialApp(
          home: PinWheelReveal(
            duration: Duration(milliseconds: 200),
            delay: Duration(milliseconds: 500),
            child: SizedBox(width: 40, height: 40),
          ),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('SettingsContainerSwitch ignores overlapping taps and is safe after dispose while awaiting',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      final Completer<bool> completer = Completer<bool>();
      int calls = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: Scaffold(
            body: SettingsContainerSwitch(
              title: 'Toggle',
              initialValue: false,
              onSwitched: (bool value) async {
                calls++;
                return completer.future;
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Toggle'));
      await tester.pump();
      await tester.tap(find.text('Toggle'));
      await tester.pump();
      expect(calls, 1, reason: 'double-tap should be ignored while in flight');

      // Dispose while awaiting to prove no post-await setState crash.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      completer.complete(true);
      await tester.pump();
    });

    testWidgets('SuggestIconPopup disposes controller and has no Firestore submit',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: const Scaffold(body: SuggestIconPopup()),
        ),
      );
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'heart icon');
      await tester.pump();
      await tester.tap(find.byType(Button));
      await tester.pump();
      // No exception and popup uses local path only.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump();
    });

    testWidgets('ImplicitlyAnimatedReorderableList disposes without leaked tickers/timers',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      final List<int> items = <int>[1, 2, 3];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ImplicitlyAnimatedReorderableList<int>(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                items: items,
              areItemsTheSame: (int a, int b) => a == b,
              onReorderFinished: (int item, int from, int to, List<int> next) {},
              itemBuilder: (BuildContext context, Animation<double> animation,
                  int item, int index) {
                return Reorderable(
                  key: ValueKey<int>(item),
                  builder: (BuildContext context, Animation<double> dragAnim,
                      bool inDrag) {
                    return Handle(
                      delay: Duration.zero,
                      child: SizedBox(
                        height: 56,
                        child: Text('AnimItem $item'),
                      ),
                    );
                  },
                );
              },
            ),
            ),
          ),
        ),
      );
      await tester.pump();
      // Start a drag via Handle and unmount while active to verify _cancelReorder disposes translation controllers cleanly.
      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('AnimItem 1')));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, 70));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('modified.ReorderableList reverse drag & unmounted _dropCompleted safety',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      final Completer<bool> dropGate = Completer<bool>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 300,
              child: modified.ReorderableList(
                reverse: true,
                itemBuilder: (BuildContext context, int index) {
                  return modified.ReorderableDragStartListener(
                    key: ValueKey<int>(index),
                    index: index,
                    child: SizedBox(height: 56, child: Text('RevRow $index')),
                  );
                },
                itemCount: 3,
                onReorder: (int oldIndex, int newIndex) => dropGate.future,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final TestGesture drag =
          await tester.startGesture(tester.getCenter(find.text('RevRow 0')));
      await tester.pump(const Duration(milliseconds: 50));
      await drag.moveBy(const Offset(0, -180));
      await tester.pump(const Duration(milliseconds: 50));
      await drag.up();
      await tester.pump();

      // Unmount while onReorder future is still pending; completing it afterwards must not throw.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      dropGate.complete(true);
      await tester.pump(const Duration(milliseconds: 100));
    });
  });
}
