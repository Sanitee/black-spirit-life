import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/appearance/appearance_view.dart';
import 'package:bdo_craft_planner_flutter/features/data/profile_mastery_controls.dart';
import 'package:bdo_craft_planner_flutter/features/inventory/inventory.dart';
import 'package:bdo_craft_planner_flutter/features/inventory/inventory_storage_item_row.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_view.dart';
import 'package:bdo_craft_planner_flutter/features/shell/shell.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

const _captureKey = ValueKey('sidebar-navigation-capture');

void main() {
  setUpAll(() async {
    for (final entry in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'Georgia': 'C:/Windows/Fonts/georgia.ttf',
      'MaterialIcons':
          'D:/Tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(entry.key);
      loader.addFont(
        File(entry.value).readAsBytes().then(ByteData.sublistView),
      );
      await loader.load();
    }
  });
  for (final spec in RetainedThemeRegistry.themes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'sidebar keeps live content and reading positions ${spec.id} $scale',
        (tester) async {
          configureApplicationTestSurface(
            tester,
            const Size(1575, 987),
            textScaleFactor: scale,
            disableAnimations: scale == 2,
          );
          final original = (await tester.runAsync(
            () => ApplicationTestHarness.create(
              backgroundId: spec.id == 'standard' ? 'greenhouse' : spec.id,
              activeMode: CraftMode.processing,
            ),
          ))!;
          final harness = original.rebindControllerInCurrentZone();
          await tester.runAsync(original.disposeControllerOnly);
          final app = harness.bundle.controller;
          app.active.selectTarget("Ah'krad Crystal");
          app.active.commitAmount('100');
          try {
            await tester.pumpWidget(
              MaterialApp(
                theme: spec.materialTheme(),
                scrollBehavior: const AppScrollBehavior(),
                home: ThemeSpecScope(
                  spec: spec,
                  child: RepaintBoundary(
                    key: _captureKey,
                    child: ApplicationWorkspace(
                      bundle: harness.bundle,
                      fishMapWorkspace: const SizedBox(),
                      diagnosticDeferFishPrewarm: true,
                      marketGateway: const EmptyMarketGateway(),
                      enableBetaUpdates: false,
                      enableOpportunityAutoCheck: false,
                    ),
                  ),
                ),
              ),
            );
            await _frames(tester);
            await _capture(tester, spec.id, scale, 'planner');
            Future<void> navigate(ShellDestination destination) async {
              final key = switch (destination) {
                ShellDestination.appearance when studioTrial => const ValueKey(
                  'lantern-appearance',
                ),
                ShellDestination.data when studioTrial => const ValueKey(
                  'lantern-profile',
                ),
                _ => destination.actionKey,
              };
              await tester.tapAt(tester.getCenter(find.byKey(key).first));
              await _frames(tester);
            }

            await navigate(ShellDestination.inventory);
            final inventory = tester.element(find.byType(InventoryView));
            expect(
              find.byType(InventoryStorageItemRow).evaluate().length,
              inExclusiveRange(0, 60),
            );
            await _capture(tester, spec.id, scale, 'inventory');
            final list = find.descendant(
              of: find.byKey(InventoryActionKeys.i14),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              ),
            );
            final position = tester.state<ScrollableState>(list).position;
            position.jumpTo(400);
            await _frames(tester);
            final offset = position.pixels;
            await navigate(ShellDestination.appearance);
            final appearance = find.byType(AppearanceView);
            expect(
              find.descendant(
                of: appearance,
                matching: find.byType(PlannerView),
              ),
              findsNWidgets(RetainedThemeRegistry.themes.length),
            );
            await _capture(tester, spec.id, scale, 'appearance');
            await navigate(ShellDestination.data);
            await _capture(tester, spec.id, scale, 'profile');
            app.active.updateState(
              (state) => state.copyWith(processingMastery: 1337),
              immediate: true,
            );
            await _frames(tester);
            expect(
              tester
                  .widget<ProfileMasteryControls>(
                    find.byType(ProfileMasteryControls),
                  )
                  .processingMastery,
              contains('337'),
            );
            final plan = app.active.plan.value;
            await navigate(ShellDestination.planner);
            expect(app.active.plan.value, same(plan));
            expect(app.active.state.value.target, "Ah'krad Crystal");
            expect(app.active.state.value.want, 100);
            await navigate(ShellDestination.inventory);
            expect(tester.element(find.byType(InventoryView)), same(inventory));
            expect(
              tester.state<ScrollableState>(list).position,
              same(position),
            );
            expect(position.pixels, closeTo(offset, .01));
            await tester.enterText(
              find.byKey(InventoryActionKeys.i01),
              'Magical Shard',
            );
            await _frames(tester);
            final amount = find.byKey(
              InventoryActionKeys.row('I10', 'Magical Shard'),
            );
            expect(amount, findsOneWidget);
            await tester.enterText(amount, '31');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await _frames(tester);
            expect(app.active.state.value.inventory['Magical Shard'], 31);
            await navigate(ShellDestination.data);
            expect(app.active.commitInventory('Magical Shard', '47'), isTrue);
            await navigate(ShellDestination.inventory);
            expect(
              tester
                  .widget<InventoryStorageItemRow>(
                    find.byType(InventoryStorageItemRow).first,
                  )
                  .amount,
              47,
            );
            expect(
              tester
                  .widget<TextField>(
                    find.descendant(
                      of: find.byKey(InventoryActionKeys.i01),
                      matching: find.byType(TextField),
                    ),
                  )
                  .controller!
                  .text,
              'Magical Shard',
            );
            tester.view.physicalSize = const Size(1200, 752);
            await _frames(tester);
            expect(tester.takeException(), isNull);
          } finally {
            await tester.pumpWidget(const SizedBox());
            await harness.disposeControllerOnly();
            await tester.runAsync(
              () => harness.temporaryDirectory.delete(recursive: true),
            );
          }
        },
      );
    }
  }
}

Future<void> _frames(WidgetTester tester) async {
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _capture(
  WidgetTester tester,
  String theme,
  double scale,
  String page,
) async {
  final directory = Platform.environment['BSL_NAV_CAPTURE_DIR'];
  if (directory == null) return;
  final entries = find.byType(Image).evaluate().toList();
  await tester.runAsync(
    () async => Future.wait([
      for (final element in entries)
        precacheImage((element.widget as Image).image, element),
    ]),
  );
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$directory/$theme-${scale.toInt()}-$page.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
