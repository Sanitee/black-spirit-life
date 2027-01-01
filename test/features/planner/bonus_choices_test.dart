import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_shared.dart';
import 'package:bdo_craft_planner_flutter/features/shell/shell.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_scenery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = Platform.environment['BSL_BONUS_CAPTURE'];
  if (studioTrial && Platform.isWindows) setUpAll(loadNativePreviewFonts);
  for (final (mode, targets) in [
    (CraftMode.cooking, ['Beer', 'Grilled Bird Meat', 'Pickled Vegetables']),
    (
      CraftMode.alchemy,
      ['Clear Liquid Reagent', 'Pure Powder Reagent', "Clown's Blood"],
    ),
  ]) {
    testWidgets(
      'Bonus choices fit the ${mode.key} workspace and preserve the main plan',
      (tester) async {
        configureApplicationTestSurface(tester, const Size(1570, 940));
        final spec = WaterThemes.koiRain;
        final h = (await tester.runAsync(
          () => ApplicationTestHarness.create(
            backgroundId: spec.id,
            activeMode: mode,
            view: 'bonus',
          ),
        ))!;
        final controller = h.bundle.controller.active;
        final original = controller.state.value.target;
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: spec.materialTheme(),
              home: ThemeSpecScope(
                spec: spec,
                child: Scaffold(
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      WaterScenery(spec: spec, rail: false),
                      WorkspaceShell(
                        mode: mode,
                        destination: ShellDestination.bonusRecipes,
                        onDestinationChanged: (_) {},
                        onModeChanged: (_) {},
                        child: BonusView(
                          controller: controller,
                          externalActions: PlannerExternalActions(
                            openRecipeBook: (_) {},
                            copyName: (_) async {},
                            checkPrices: (_) async =>
                                throw UnsupportedError('Offline'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        try {
          await tester.pumpAndSettle();
          for (final width in [1570.0, 1200.0]) {
            tester.view.physicalSize = Size(width, width == 1200 ? 712 : 940);
            await tester.pumpAndSettle();
            for (final name in [targets[1], targets.first, targets.last]) {
              final choice = find.byKey(ValueKey('bonus-quick:$name'));
              expect(
                choice.hitTestable(),
                findsOneWidget,
                reason: '$name at $width',
              );
              final label = find.descendant(
                of: choice,
                matching: find.text(name),
              );
              expect(
                tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
                isFalse,
              );
              final icon = tester.widget<PlannerItemIcon>(
                find.descendant(
                  of: choice,
                  matching: find.byType(PlannerItemIcon),
                ),
              );
              expect(icon.size, greaterThanOrEqualTo(42));
              await tester.tap(choice);
              await tester.pumpAndSettle();
              expect(controller.state.value.bonusTarget, name);
              expect(controller.state.value.target, original);
            }
            if (capture != null) {
              for (final element in find.byType(Image).evaluate()) {
                await tester.runAsync(
                  () => precacheImage((element.widget as Image).image, element),
                );
              }
              await tester.pumpAndSettle();
              final layer =
                  boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary;
              await tester.runAsync(() async {
                final image = await layer.toImage();
                try {
                  final bytes = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  await File(
                    '$capture/bonus-${mode.key}-${width.round()}.png',
                  ).writeAsBytes(bytes!.buffer.asUint8List());
                } finally {
                  image.dispose();
                }
              });
            }
            expect(tester.takeException(), isNull);
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(h.dispose);
        }
      },
      skip: !studioTrial || !Platform.isWindows,
    );
  }
}
