import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/features/appearance/planner_appearance_popover.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/choice_market_transport.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = Platform.environment['BSL_PALETTE_CAPTURE'];
  if (studioTrial && Platform.isWindows) setUpAll(loadNativePreviewFonts);

  testWidgets(
    'Palette opens size on secondary click and full Appearance on primary click',
    (tester) async {
      configureApplicationTestSurface(tester, const Size(1570, 980));
      final theme = WaterThemes.koiRain;
      final h = (await tester.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = h.bundle.controller;
      app.active.selectTarget('Adaptation Draught');
      app.active.commitAmount('100');
      final market = SharedMarketRepository(
        transport: ChoiceMarketTransport(),
        requestSpacing: Duration.zero,
      );
      final boundary = GlobalKey();
      await tester.pumpWidget(
        AppOverlayCoordinatorHost(
          child: ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme.materialTheme(),
              builder: (_, child) =>
                  RepaintBoundary(key: boundary, child: child!),
              home: Scaffold(
                body: ApplicationWorkspace(
                  bundle: h.bundle,
                  marketGateway: const EmptyMarketGateway(),
                  sharedMarket: market,
                  enableOpportunityAutoCheck: false,
                  enableBetaUpdates: false,
                  diagnosticDeferFishPrewarm: true,
                  fishMapWorkspace: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        // The animated background keeps ticking while the panel is open.
        for (var i = 0; i < 7; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        expect(tester.takeException(), isNull);
      }

      Future<void> snap(String name) async {
        if (capture == null) return;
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
              '$capture/palette-$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      final palette = find.byKey(const ValueKey('lantern-appearance'));
      final popup = find.byKey(PlannerAppearancePopover.surfaceKey);
      final slider = find.byKey(PlannerAppearancePopover.sliderKey);
      Future<void> secondaryClick() async {
        await tester.tap(
          palette,
          kind: ui.PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await settle();
      }

      try {
        await settle();
        await tester.tap(
          find.byKey(const ValueKey('top-workspace-tab-planner')),
        );
        await settle();
        final plan = app.active.plan.value;
        final paletteBounds = tester.getRect(palette);
        await secondaryClick();
        expect(popup, findsOneWidget);
        expect(
          tester.getRect(popup).top,
          greaterThanOrEqualTo(paletteBounds.bottom),
        );
        expect(tester.getRect(popup).right, closeTo(paletteBounds.right, 1));
        expect(tester.getRect(palette), paletteBounds);
        expect(
          find.descendant(of: popup, matching: find.byType(AppSlider)),
          findsOneWidget,
        );
        expect(app.active.state.value.view, 'plan');
        final max = tester.widget<AppSlider>(slider).max;
        expect(max, greaterThan(100));
        await tester.tapAt(
          tester.getRect(slider).centerRight - const Offset(8, 0),
        );
        await settle();
        expect(
          app.documentSnapshot.plannerContentScale,
          closeTo(max / 100, .001),
        );
        expect(app.active.plan.value, same(plan));
        await snap('planner');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        expect(popup, findsNothing);
        expect(tester.widget<InkWell>(palette).focusNode!.hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
        await settle();
        expect(popup, findsOneWidget);
        await secondaryClick();
        expect(popup, findsNothing);

        tester.view.physicalSize = const Size(1200, 780);
        tester.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await settle();
        await secondaryClick();
        expect(popup, findsOneWidget);
        expect(tester.getRect(popup).bottom, lessThan(780));
        expect(
          tester.getCenter(find.text('Planner size')).dy,
          closeTo(
            tester.getCenter(find.byKey(PlannerAppearancePopover.closeKey)).dy,
            2,
          ),
        );
        expect(
          app.documentSnapshot.plannerContentScale,
          closeTo(max / 100, .001),
        );
        await snap('small');
        await tester.tap(palette);
        await settle();
        expect(popup, findsNothing);
        expect(app.active.state.value.view, 'appearance');
        expect(slider.hitTestable(), findsOneWidget);
        // The hidden Planner may still have the old window's geometry.
        // Its shortcut should use the current limit shown in Appearance.
        tester.view.physicalSize = const Size(1610, 980);
        await settle();
        final inline = tester.widget<AppSlider>(slider.hitTestable());
        await secondaryClick();
        final quick = tester.widget<AppSlider>(
          find.descendant(of: popup, matching: slider),
        );
        expect(quick.max, inline.max);
        expect(quick.value, inline.value);
        await tester.tap(palette);
        await settle();
        expect(popup, findsNothing);
        expect(app.active.state.value.view, 'plan');

        await secondaryClick();
        await tester.tap(find.byKey(PlannerAppearancePopover.resetKey));
        await settle();
        expect(app.documentSnapshot.plannerContentScale, 1);
        await tester.tapAt(const Offset(600, 300));
        await settle();
        expect(popup, findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await market.close();
        await tester.runAsync(h.dispose);
      }
    },
    skip: !studioTrial,
  );
}
