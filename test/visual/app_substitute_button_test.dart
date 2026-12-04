import 'dart:ui' as ui;
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final spec in RetainedThemeRegistry.themes) {
    testWidgets('substitute action pointer keyboard semantics ${spec.id}', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        var selected = false;
        var enabled = true;
        var presses = 0;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            theme: spec.materialTheme(),
            home: ThemeSpecScope(
              spec: spec,
              child: Scaffold(
                body: Center(
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      rebuild = setState;
                      return AppSubstituteButton(
                        semanticLabel: 'Substitutes for Wheat',
                        focusNode: focus,
                        selected: selected,
                        onPressed: enabled
                            ? () => setState(() {
                                presses++;
                                selected = !selected;
                              })
                            : null,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        final button = find.byType(AppSubstituteButton);
        final initialRect = tester.getRect(button);
        expect(tester.getSemantics(button).label, 'Substitutes for Wheat');
        expect(
          tester
              .getSemantics(button)
              .getSemanticsData()
              .hasAction(ui.SemanticsAction.tap),
          isTrue,
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(1, 1));
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(button));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(button),
          initialRect,
          reason: 'Hover must not shift the row.',
        );
        expect(find.byType(Tooltip), findsNothing);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(presses, 1);
        expect(
          tester
              .getSemantics(button)
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          ui.Tristate.isTrue,
        );
        focus.requestFocus();
        await tester.pumpAndSettle();
        expect(focus.hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(presses, 2);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(presses, 3);
        expect(tester.getRect(button), initialRect);
        rebuild(() => enabled = false);
        await tester.pumpAndSettle();
        await tester.tap(button);
        expect(presses, 3);
        expect(
          tester
              .getSemantics(button)
              .getSemanticsData()
              .hasAction(ui.SemanticsAction.tap),
          isFalse,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        semantics.dispose();
      }
    });
  }
}
