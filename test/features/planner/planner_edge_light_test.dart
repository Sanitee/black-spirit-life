import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_keys.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_light_controls.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

const _captures = String.fromEnvironment('EDGE_LIGHT_CAPTURES');
const _root = ValueKey('edge-light-window');

void main() {
  setUpAll(loadNativePreviewFonts);
  for (final spec in RetainedThemeRegistry.themes) {
    for (final sample in [
      (const Size(1600, 1000), 1.0),
      (const Size(1200, 800), 1.0),
      (const Size(1440, 1100), 2.0),
    ]) {
      testWidgets(
        'whole Planner window ${spec.id} ${sample.$1.width} ${sample.$2}',
        (tester) async {
          configureApplicationTestSurface(
            tester,
            sample.$1,
            textScaleFactor: sample.$2,
          );
          final original = (await tester.runAsync(
            () => ApplicationTestHarness.create(
              backgroundId: spec.isStandard ? 'greenhouse' : spec.id,
              activeMode: CraftMode.alchemy,
            ),
          ))!;
          final harness = original.rebindControllerInCurrentZone();
          await tester.runAsync(original.disposeControllerOnly);
          final mode = harness.bundle.controller.active;
          mode.selectTarget('Harmony Draught');
          mode.commitAmount('1000');
          mode.updateState(
            (s) => s.copyWith(
              ignoreTargetInventory: true,
              ignoreIngredientInventory: false,
            ),
            immediate: true,
          );
          try {
            await tester.pumpWidget(
              RepaintBoundary(
                key: _root,
                child: BdoCraftPlannerApp(
                  enableOpportunityAutoCheck: false,
                  applicationFuture: Future.value(harness.bundle),
                  marketGateway: const EmptyMarketGateway(),
                ),
              ),
            );
            await _settle(tester);
            expect(tester.takeException(), isNull);
            final full = find.byKey(PlannerActionKeys.p05);
            final inventory = find.byKey(PlannerActionKeys.p06);
            final fullRect = tester.getRect(full);
            final inventoryRect = tester.getRect(inventory);
            expect(inventoryRect.left - fullRect.right, 8);
            expect(inventoryRect.top, fullRect.top);
            expect(inventoryRect.size, fullRect.size);
            expect(fullRect.width, greaterThanOrEqualTo(52));
            expect(fullRect.width, fullRect.height);
            expect(inventoryRect.right, lessThanOrEqualTo(sample.$1.width));
            final label = tester.renderObject<RenderParagraph>(
              find.text('Full\nAmount'),
            );
            expect(label.didExceedMaxLines, isFalse);
            final measured = TextPainter(
              text: label.text,
              textDirection: TextDirection.ltr,
              textScaler: label.textScaler,
            )..layout(maxWidth: label.size.width);
            expect(measured.computeLineMetrics().length, 2);
            measured.dispose();
            expect(find.text(PlannerLightControls.fullOnMessage), findsNothing);
            final name = '${spec.id}-${sample.$1.width.toInt()}-${sample.$2}';
            await _capture(tester, '$name-idle');
            await tester.tap(full);
            await tester.pumpAndSettle();
            expect(mode.state.value.ignoreTargetInventory, isFalse);
            expect(mode.state.value.ignoreIngredientInventory, isFalse);
            expect(
              find.text(PlannerLightControls.fullOffMessage),
              findsOneWidget,
            );
            expect(tester.getRect(full), fullRect);
            await _capture(tester, '$name-full-off');
            await tester.tap(full);
            await tester.pumpAndSettle();
            expect(
              find.text(PlannerLightControls.fullOnMessage),
              findsOneWidget,
            );
            expect(tester.getRect(full), fullRect);
            await _capture(tester, '$name-feedback');
            expect(tester.takeException(), isNull);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.runAsync(harness.dispose);
          }
        },
      );
    }
  }

  for (final mode in CraftMode.values) {
    testWidgets('independent saved flags and inventory meaning ${mode.name}', (
      tester,
    ) async {
      configureApplicationTestSurface(tester, const Size(1440, 1000));
      final original = (await tester.runAsync(
        () => ApplicationTestHarness.create(activeMode: mode),
      ))!;
      final harness = original.rebindControllerInCurrentZone();
      await tester.runAsync(original.disposeControllerOnly);
      final controller = harness.bundle.controller.active;
      controller.updateState(
        (s) => s.copyWith(
          ignoreTargetInventory: true,
          ignoreIngredientInventory: false,
        ),
        immediate: true,
      );
      try {
        await tester.pumpWidget(
          BdoCraftPlannerApp(
            enableOpportunityAutoCheck: false,
            applicationFuture: Future.value(harness.bundle),
            marketGateway: const EmptyMarketGateway(),
          ),
        );
        await _settle(tester);
        await tester.tap(find.byKey(PlannerActionKeys.p06));
        await tester.pumpAndSettle();
        expect(controller.state.value.ignoreIngredientInventory, isTrue);
        expect(controller.state.value.ignoreTargetInventory, isTrue);
        expect(find.text('Ignore inventory'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(controller.state.value.ignoreIngredientInventory, isFalse);
        expect(find.text('Use inventory'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(controller.state.value.ignoreIngredientInventory, isTrue);
        final saved = harness.bundle.controller.documentSnapshot.forMode(mode);
        expect(saved.ignoreIngredientInventory, isTrue);
        expect(saved.ignoreTargetInventory, isTrue);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text('Ignore inventory'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(harness.dispose);
      }
    });
  }

  for (final reduced in [false, true]) {
    testWidgets(
      'lights, pointer cancellation and rapid feedback reduced=$reduced',
      (tester) async {
        tester.view.physicalSize = const Size(500, 300);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var full = false;
        var inventory = true;
        await tester.pumpWidget(
          MaterialApp(
            home: ThemeSpecScope(
              spec: SakuraNightGardenSpec.theme,
              child: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: StatefulBuilder(
                  builder: (context, update) => Align(
                    alignment: Alignment.topRight,
                    child: PlannerLightControls(
                      fullAmount: full,
                      useInventory: inventory,
                      feedbackWidth: 360,
                      onFullAmountChanged: (value) =>
                          update(() => full = value),
                      onUseInventoryChanged: (value) =>
                          update(() => inventory = value),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(PlannerActionKeys.p05);
        final semantics = tester.ensureSemantics();
        expect(
          tester.getSemantics(button).flagsCollection.isToggled,
          ui.Tristate.isFalse,
        );
        final gesture = await tester.startGesture(tester.getCenter(button));
        await tester.pump(const Duration(milliseconds: 150));
        await gesture.cancel();
        await tester.pumpAndSettle();
        expect(full, isFalse);
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(full, isTrue);
        expect(
          tester.getSemantics(button).flagsCollection.isToggled,
          ui.Tristate.isTrue,
        );
        expect(tester.hasRunningAnimations, !reduced);
        await tester.tap(button);
        await tester.pump(const Duration(milliseconds: 90));
        await tester.tap(find.byKey(PlannerActionKeys.p06));
        await tester.pumpAndSettle();
        expect(full, isFalse);
        expect(inventory, isFalse);
        expect(find.text('Ignore inventory'), findsOneWidget);
        expect(find.text(PlannerLightControls.fullOnMessage), findsNothing);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text('Ignore inventory'), findsNothing);
        expect(tester.hasRunningAnimations, isFalse);
        expect(tester.takeException(), isNull);
        semantics.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  for (final element in find.byType(Image).evaluate()) {
    await tester.runAsync(
      () => precacheImage((element.widget as Image).image, element),
    );
  }
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captures.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_root),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_captures/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
