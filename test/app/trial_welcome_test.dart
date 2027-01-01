import 'dart:io';
import 'dart:ui' as ui;
import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/app/beta_setup_preview.dart';
import 'package:bdo_craft_planner_flutter/app/first_run_setup.dart';
import 'package:bdo_craft_planner_flutter/app/trial_welcome.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/data/data.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/application_test_harness.dart';
import '../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNativePreviewFonts);
  if (BetaSetupPreview.enabled &&
      const bool.fromEnvironment('BSL_ATELIER_TRIAL')) {
    for (final completed in [false, true]) {
      testWidgets(
        'Beta opens Planner and tests setup on a draft (completed $completed)',
        (t) async {
          configureApplicationTestSurface(
            t,
            const Size(1200, 800),
            disableAnimations: !completed,
          );
          var h = (await t.runAsync(
            () => ApplicationTestHarness.create(setupCompleted: completed),
          ))!;
          await t.runAsync(h.disposeControllerOnly);
          h = h.rebindControllerInCurrentZone();
          final boundary = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: BdoCraftPlannerApp(
                enableOpportunityAutoCheck: false,
                enableBetaUpdates: false,
                diagnosticDeferFishPrewarm: true,
                marketGateway: const EmptyMarketGateway(),
                applicationFuture: Future.value(h.bundle),
              ),
            ),
          );
          Future<void> wait() async {
            for (int i = 0; i < 16; i++) {
              await t.pump(const Duration(milliseconds: 100));
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 15)),
              );
            }
            expect(t.takeException(), isNull);
          }

          Finder keyed(String name) => find.byKey(ValueKey(name));
          Future<void> tap(String name) async {
            final button = keyed(name);
            await t.ensureVisible(button);
            await t.pump();
            await t.tap(button);
            await wait();
          }

          Future<void> snap(String name) async {
            final folder = Platform.environment['BSL_SETUP_TEST_CAPTURE'];
            if (folder == null || !completed) return;
            final layer =
                boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await t.runAsync(() async {
              final image = await layer.toImage();
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '$folder/$name.png',
              ).writeAsBytes(data!.buffer.asUint8List());
              image.dispose();
            });
          }

          await wait();
          expect(find.byType(TrialWelcome), findsNothing);
          expect(find.byType(PlannerView), findsOneWidget);
          expect(keyed('page-imperial'), findsNothing);
          await tap('lantern-profile');
          expect(keyed('data-test-setup'), findsNothing);
          final build = keyed('data-editor-unlock-build');
          await t.ensureVisible(build);
          await t.pump();
          for (var i = 0; i < DataSessionController.editorUnlockTapCount; i++) {
            await t.tap(build);
          }
          await wait();
          expect(find.text('Show setup on startup'), findsNothing);
          expect(keyed('data-test-setup'), findsOneWidget);
          final before = h.bundle.controller.documentSnapshot;
          await tap('data-test-setup');
          expect(find.byType(TrialWelcome), findsOneWidget);
          await tap('theme-pick-koi-rain');
          await snap('test-setup-themes');
          await tap('theme-continue');
          expect(find.text('Show setup on startup'), findsNothing);
          expect(find.text('Finish test'), findsOneWidget);
          await t.enterText(
            find.descendant(
              of: keyed('setup-cooking-mastery'),
              matching: find.byType(EditableText),
            ),
            '2002',
          );
          await t.pump();
          await snap('test-setup-profile');
          expect(h.bundle.controller.documentSnapshot, same(before));
          await tap('back-to-themes');
          await tap('theme-continue');
          await tap('first-run-setup-finish');
          void expectReturned() {
            expect(find.byType(TrialWelcome), findsNothing);
            expect(keyed('data-test-setup'), findsOneWidget);
            expect(h.bundle.controller.documentSnapshot, same(before));
          }

          expectReturned();
          await tap('data-test-setup');
          await tap('theme-continue');
          await tap('first-run-setup-skip');
          expectReturned();
          await tap('data-test-setup');
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await wait();
          expectReturned();
          await tap('data-test-setup');
          await tap('setup-test-close');
          expectReturned();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          await h.disposeControllerOnly();
          await t.runAsync(() => h.temporaryDirectory.delete(recursive: true));
        },
      );
    }
  }
  testWidgets(
    'trial gallery, motion, theme drafts and setup',
    (t) async {
      configureApplicationTestSurface(
        t,
        const Size(1570, 980),
        disableAnimations: false,
      );
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: 'koi-rain'),
      ))!;
      final d = h.bundle.controller.documentSnapshot;
      final doc = d.copyWith(
        cooking: d.cooking.copyWith(cookingMastery: 1894),
        alchemy: d.alchemy.copyWith(alchemyMastery: 1914),
        processing: d.processing.copyWith(processingMastery: 1767),
        waterMotion: d.waterMotion.withTheme(
          'koi-rain',
          d.waterMotion.forTheme('koi-rain').copyWith(animated: true),
        ),
      );
      TrialThemeChoice? choice;
      final key = GlobalKey();
      final dir = Platform.environment['BSL_MARKET_CAPTURE'];
      final recording =
          Platform.environment['BSL_CAPTURE_WELCOME_VIDEO'] == '1';
      if (recording) t.view.physicalSize = const Size(1440, 900);
      int frame = 0;
      Future<void> snap(String name) async {
        if (dir == null) return;
        final layer =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await t.runAsync(() async {
          final img = await layer.toImage(pixelRatio: 1);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          await File('$dir/$name.png').writeAsBytes(data!.buffer.asUint8List());
          img.dispose();
        });
      }

      Future<void> wait([int frames = 42]) async {
        for (var i = 0; i < (recording ? frames : 12); i++) {
          await t.pump(Duration(milliseconds: recording ? 33 : 108));
          if (recording) {
            await snap('movie/f${(frame++).toString().padLeft(4, '0')}');
          } else {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 35)),
            );
          }
        }
        expect(t.takeException(), isNull);
      }

      Finder f(String k) => find.byKey(ValueKey(k));
      Future<void> click(String k, [int frames = 42]) async {
        await t.tap(f(k));
        await wait(frames);
      }

      await t.pumpWidget(
        ThemeSpecScope(
          spec: WaterThemes.koiRain,
          child: MaterialApp(
            theme: WaterThemes.koiRain.materialTheme(),
            builder: (_, c) => RepaintBoundary(key: key, child: c!),
            home: TrialWelcome(
              document: doc,
              groups: FirstRunSetupSchema.groups,
              busy: false,
              error: null,
              onSkip: () {},
              onFinish: (a, c) => choice = c,
            ),
          ),
        ),
      );
      await wait(60);
      await snap('theme-gallery');
      await click('theme-pick-sakura-night-garden', 53);
      await snap('theme-sakura');
      await click('theme-pick-blue-below', 56);
      await snap('theme-blue');
      await click('theme-pick-stillwater', 55);
      await snap('theme-still');
      await click('theme-pick-koi-rain', 56);
      await click('theme-animation', 22);
      await click('theme-continue', 37);
      await snap('planner-setup');
      await click('setup-section-afkLoad', 36);
      await snap('planner-weight');
      await click('setup-section-marketSales', 35);
      await snap('planner-market');
      if (!recording) {
        await click('setup-section-masteryAndOutput');
        await t.enterText(
          find.descendant(
            of: f('setup-cooking-mastery'),
            matching: find.byType(EditableText),
          ),
          '2001',
        );
        await click('back-to-themes');
        t.view.physicalSize = const Size(1200, 752);
        await wait();
        await snap('theme-compact');
        await click('theme-continue');
        expect(find.text('2.001'), findsOneWidget);
        await click('first-run-setup-finish');
        expect(
          choice!.apply(doc).waterMotion.forTheme('koi-rain').animated,
          isFalse,
        );
        await click('back-to-themes');
        await click('theme-pick-illuminated-ledger');
        await snap('theme-ledger');
        expect(f('theme-animation'), findsNothing);
        await click('theme-pick-${StandardSpec.theme.id}');
        await snap('theme-classic');
        await click('theme-pick-blue-below');
        await click('theme-continue');
        await click('first-run-setup-finish');
        expect(choice!.apply(doc).cooking.appearance.background, 'blue-below');
        expect(
          choice!.apply(doc).waterMotion.forTheme('blue-below').animated,
          isTrue,
        );
        t.view.physicalSize = const Size(930, 720);
        await click('back-to-themes');
        await snap('theme-small');
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        t.platformDispatcher.textScaleFactorTestValue = 1.35;
        await wait();
        expect(f('theme-animation'), findsNothing);
        await t.ensureVisible(f('theme-continue'));
        await click('theme-continue');
        expect(find.text('2.001'), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox.shrink());
      await t.runAsync(h.dispose);
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
