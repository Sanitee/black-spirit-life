import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'planner_test_fixture.dart';

late CatalogSnapshot catalog;

void main() {
  setUpAll(() async {
    catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
    for (final entry in {
      'Segoe UI': [
        'C:/Windows/Fonts/segoeui.ttf',
        'C:/Windows/Fonts/seguisb.ttf',
      ],
      'Georgia': [
        'C:/Windows/Fonts/georgia.ttf',
        'C:/Windows/Fonts/georgiab.ttf',
      ],
      'MaterialIcons': [
        'D:/Tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ],
    }.entries) {
      final loader = FontLoader(entry.key);
      for (final path in entry.value) {
        if (File(path).existsSync()) {
          loader.addFont(File(path).readAsBytes().then(ByteData.sublistView));
        }
      }
      await loader.load();
    }
  });

  for (final mode in [
    CraftMode.processing,
    CraftMode.cooking,
    CraftMode.alchemy,
  ]) {
    testWidgets(
      'real catalog ${mode.key} estimate and reserve, no personal profile',
      (tester) async {
        final controller = await pumpPlan(tester, mode: mode);
        await tester.tap(
          find.byKey(const ValueKey('planner-afk-mode-maximum')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Estimated batch'), findsOneWidget);
        expect(find.text('Expected finish'), findsNothing);
        expect(find.text('Keep free'), findsNothing);
        expect(
          find.byKey(const ValueKey('profile-vector-icon:hourglass')),
          mode == CraftMode.processing ? findsNothing : findsOneWidget,
        );
        if (mode == CraftMode.processing) {
          expect(value(tester, 'planner-afk-safe-attempts'), '×19.291');
        }
        final inventory = controller.active.state.value.inventory;
        await capture(tester, mode.key);
        await tester.tap(find.byKey(const ValueKey('planner-afk-mode-needed')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('planner-afk-reserved-weight')),
          findsNothing,
        );
        await capture(tester, '${mode.key}-needed');
        await tester.tap(find.byKey(const ValueKey('planner-afk-close')));
        await tester.pumpAndSettle();
        if (mode == CraftMode.alchemy) {
          final recipe = controller.active.state.value.target;
          final toggle = find.byKey(ValueKey('P09:$recipe'));
          final card = find.byWidgetPredicate(
            (w) => w is AppSurface && w.semanticLabel == '$recipe craft step',
          );
          await tester.ensureVisible(toggle);
          expect(
            find.descendant(of: card, matching: find.text('Batch total')),
            findsOneWidget,
          );
          await capture(tester, 'craft-queue', region: card);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: card, matching: find.text('Batch total')),
            findsNothing,
          );
        }
        expect(controller.active.state.value.inventory, inventory);
        expect(tester.takeException(), isNull);
        await controller.dispose();
      },
    );
  }

  testWidgets('a timer uses the active batch without completing crafts', (
    tester,
  ) async {
    final controller = await pumpPlan(
      tester,
      mode: CraftMode.alchemy,
      alchemySeconds: 0,
    );
    final inventory = controller.active.state.value.inventory;
    const durationKey = 'afk-batch-duration';
    final hourglass = find.byKey(
      const ValueKey('profile-vector-icon:hourglass'),
    );
    expect(find.byKey(const ValueKey(durationKey)), findsNothing);
    expect(hourglass, findsNothing);
    controller.setUtensilSeconds(CraftMode.alchemy, 1.5);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('utensil-seconds:alchemy')), findsNothing);
    final needed = value(tester, durationKey)!;
    final crafts = int.parse(
      value(tester, 'planner-afk-needed-attempts')!.substring(1),
    );
    expect(needed, '${(crafts * 1.5).round()}s');
    Future<void> tapControl(Finder control) async {
      await tester.tap(control);
      await tester.pump();
    }

    expect(find.byIcon(Icons.replay_rounded), findsNothing);
    await tapControl(hourglass);
    await tester.pump(const Duration(seconds: 2));
    await tapControl(find.byIcon(Icons.pause_rounded));
    final paused = value(tester, durationKey);
    expect(paused, '${(crafts * 1.5).round() - 2}s');
    await tester.pump(const Duration(seconds: 5));
    expect(value(tester, durationKey), paused);
    await tapControl(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump(const Duration(minutes: 1));
    expect(value(tester, durationKey), '0s');
    await tapControl(find.byIcon(Icons.replay_rounded));
    expect(value(tester, durationKey), needed);
    await tapControl(find.byKey(const ValueKey(durationKey)));
    await tester.tap(find.byKey(const ValueKey('planner-afk-mode-maximum')));
    await tester.pumpAndSettle();
    expect(value(tester, durationKey), isNot(needed));
    expect(hourglass, findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
    expect(controller.active.state.value.inventory, inventory);
    controller.setUtensilSeconds(CraftMode.alchemy, 0);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(durationKey)), findsNothing);
    await controller.dispose();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('Beer times mass cooks and aligns both numbers at ${scale}x', (
      tester,
    ) async {
      final controller = await pumpPlan(
        tester,
        mode: CraftMode.cooking,
        cookingMastery: 2000,
        scale: scale,
      );
      expect(controller.active.state.value.target, 'Beer');
      final step = controller.active.plan.value.steps.singleWhere(
        (s) => s.name == 'Beer',
      );
      final crafts = step.count.toInt();
      expect(crafts, greaterThanOrEqualTo(10));
      expect(step.produced, greaterThan(crafts));
      expect(value(tester, 'planner-afk-needed-attempts'), '×$crafts');
      // At 2000 mastery every full group of ten consumes one action.
      final actions = crafts ~/ 10 + crafts % 10;
      expect(
        value(tester, 'afk-batch-duration'),
        '${(actions * 1.2).round()}s',
      );
      for (final mode in ['needed', 'maximum']) {
        if (mode == 'maximum') {
          await tester.tap(
            find.byKey(const ValueKey('planner-afk-mode-maximum')),
          );
          await tester.pumpAndSettle();
        }
        final count = find.byKey(
          ValueKey(
            mode == 'needed'
                ? 'planner-afk-needed-attempts'
                : 'planner-afk-safe-attempts',
          ),
        );
        final time = find.byKey(const ValueKey('afk-batch-duration'));
        final icon = find.byKey(
          const ValueKey('profile-vector-icon:hourglass'),
        );
        double baseline(Finder finder) {
          final box = tester.renderObject<RenderBox>(finder);
          return tester.getTopLeft(finder).dy +
              box.getDryBaseline(box.constraints, TextBaseline.alphabetic)!;
        }

        expect(baseline(time), closeTo(baseline(count), .5));
        expect(
          tester.getCenter(icon).dy,
          closeTo(tester.getCenter(count).dy, 1),
        );
        expect(
          tester.getRect(count).right,
          lessThan(tester.getRect(icon).left),
        );
        expect(tester.getRect(icon).right, lessThan(tester.getRect(time).left));
        await capture(tester, 'beer-$scale-$mode');
      }
      expect(tester.takeException(), isNull);
      await controller.dispose();
    });
  }

  testWidgets(
    'large text in a narrow batch keeps all ingredients and actions reachable',
    (tester) async {
      final controller = await pumpPlan(
        tester,
        mode: CraftMode.alchemy,
        size: const Size(1200, 752),
        scale: 1.7,
      );
      // Keep the desktop queue at its normal size while exercising the same
      // opened panel inside a small overlay, including a large font setting.
      final panel = tester.widget(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_AfkLoadCard',
        ),
      );
      final spec = SakuraNightGardenSpec.theme;
      await tester.pumpWidget(
        MaterialApp(
          theme: spec.materialTheme(),
          home: ThemeSpecScope(
            spec: spec,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.7)),
              child: Scaffold(
                body: Align(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 400,
                      maxHeight: 470,
                    ),
                    child: panel,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final split = find.byKey(const ValueKey('planner-afk-split'));
      final done = find.byKey(const ValueKey('planner-afk-complete-round'));
      expect(tester.getSize(split).width, lessThanOrEqualTo(540));
      expect(tester.getSize(split).height, lessThanOrEqualTo(640));
      expect(find.text('1 each'), findsWidgets);
      final close = find.byKey(const ValueKey('planner-afk-close'));
      final originalClose = tester.getRect(close);
      final element = tester.element(done);
      await Scrollable.of(
        element,
      ).position.ensureVisible(element.findRenderObject()!);
      await tester.pumpAndSettle();
      expect(tester.getRect(split).contains(tester.getCenter(done)), isTrue);
      expect(tester.getRect(close), originalClose);
      expect(tester.takeException(), isNull);
      await controller.dispose();
    },
  );

  for (final theme in RetainedThemeRegistry.themes) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('AFK summary fits ${theme.id} at 1200x752 / $scale', (
        tester,
      ) async {
        final controller = await pumpPlan(
          tester,
          mode: CraftMode.processing,
          size: const Size(1200, 752),
          scale: scale,
          theme: theme,
        );
        await tester.tap(
          find.byKey(const ValueKey('planner-afk-mode-maximum')),
        );
        await tester.pumpAndSettle();
        final panel = tester.getRect(
          find.byKey(const ValueKey('planner-afk-split')),
        );
        final maximum = find.byKey(const ValueKey('planner-afk-mode-maximum'));
        final label = find.descendant(
          of: maximum,
          matching: find.text('Max weight'),
        );
        expect(label, findsOneWidget);
        final buttonRect = tester.getRect(maximum);
        final labelRect = tester.getRect(label);
        expect(labelRect.center.dy, closeTo(buttonRect.center.dy, 1));
        expect(buttonRect.contains(labelRect.topLeft), isTrue);
        expect(buttonRect.contains(labelRect.bottomRight), isTrue);
        final heading = tester.getRect(find.text('Estimated batch'));
        expect(panel.contains(heading.topLeft), isTrue);
        expect(panel.contains(heading.bottomRight), isTrue);
        expect(
          tester
              .renderObject<RenderParagraph>(find.text('Estimated batch'))
              .didExceedMaxLines,
          isFalse,
        );
        final close = tester.getRect(
          find.byKey(const ValueKey('planner-afk-close')),
        );
        expect(close.bottom, lessThan(heading.top));
        expect(
          find.byKey(const ValueKey('planner-afk-estimate-note')),
          findsNothing,
        );
        await capture(tester, 'batch-${theme.id}-$scale');
        for (final key in [
          'planner-afk-safe-attempts',
          'planner-afk-close',
          'planner-afk-complete-round',
        ]) {
          final element = tester.element(find.byKey(ValueKey(key)));
          // Scroll only the popup's own viewport; scrolling its underlying
          // planner would correctly dismiss the now-detached anchored popup.
          final scrollable = Scrollable.maybeOf(element);
          if (scrollable != null) {
            await scrollable.position.ensureVisible(
              element.findRenderObject()!,
            );
          }
          await tester.pumpAndSettle();
          final rect = tester.getRect(find.byKey(ValueKey(key)));
          expect(panel.inflate(1).contains(rect.topLeft), isTrue, reason: key);
          expect(
            panel.inflate(1).contains(rect.bottomRight),
            isTrue,
            reason: key,
          );
        }
        expect(tester.takeException(), isNull);
        await controller.dispose();
      });
    }
  }

  for (final mode in [CraftMode.cooking, CraftMode.alchemy]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '${mode.key} actual output keeps mastery forecast and ingredient use ($scale)',
        (tester) async {
          final controller = await pumpPlan(
            tester,
            mode: mode,
            size: const Size(1200, 752),
            scale: scale,
          );
          final feature = controller.active;
          final target = feature.state.value.target;
          final step = feature.plan.value.steps.singleWhere(
            (s) => s.name == target,
          );
          final initialMastery = (
            feature.state.value.cookingMastery,
            feature.state.value.alchemyMastery,
          );
          final input = find.byKey(const ValueKey('planner-afk-actual-output'));
          Future<void> reveal(Finder finder) async {
            final element = tester.element(finder);
            final scroll = Scrollable.maybeOf(element);
            if (scroll != null) {
              await scroll.position.ensureVisible(element.findRenderObject()!);
            }
            await tester.pumpAndSettle();
          }

          await reveal(input);
          await tester.enterText(input, '85');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          await capture(tester, '${mode.key}-actual-$scale');
          final done = find.byKey(const ValueKey('planner-afk-complete-round'));
          await reveal(done);
          await tester.tap(done);
          await tester.pumpAndSettle();
          expect(feature.state.value.inventory[target], 85);
          expect(feature.state.value.completedSteps, isNot(contains(target)));
          final remainder = feature.plan.value.steps.singleWhere(
            (s) => s.name == target,
          );
          expect(remainder.net, 15);
          expect(
            remainder.produced / remainder.count,
            closeTo(step.produced / step.count, 1e-10),
          );
          expect((
            feature.state.value.cookingMastery,
            feature.state.value.alchemyMastery,
          ), initialMastery);
          expect(feature.undoCompletion(), isTrue);
          expect(feature.state.value.inventory[target] ?? 0, 0);
          expect(
            feature.plan.value.steps.singleWhere((s) => s.name == target).count,
            step.count,
          );
          expect(tester.takeException(), isNull);
          await controller.dispose();
        },
      );
    }
  }
}

String? value(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data;

Future<PlannerApplicationController> pumpPlan(
  WidgetTester tester, {
  required CraftMode mode,
  Size size = const Size(1500, 940),
  double scale = 1,
  ThemeSpec? theme,
  int cookingMastery = 1900,
  double alchemySeconds = 1.5,
}) async {
  await setPlannerTestSize(tester, size);
  final spec = theme ?? SakuraNightGardenSpec.theme;
  ModeState state(CraftMode skill, String target) => ModeState(
    target: target,
    want: 100,
    bonusTarget: '',
    cookingMastery: cookingMastery,
    alchemyMastery: 1900,
    processingMastery: 1767,
    useMassProcessing: false,
    market: MarketState(),
    appearance: AppearanceSettings.defaultsFor(skill),
  );
  final controller = PlannerApplicationController(
    catalog: catalog,
    initialState: PlannerState(
      applicationVersion: 'test',
      lastSuccessfulWriteUtc: DateTime.utc(2026, 10, 25),
      activeMode: mode,
      alchemy: state(CraftMode.alchemy, 'Clear Liquid Reagent'),
      cooking: state(CraftMode.cooking, 'Beer'),
      processing: state(CraftMode.processing, 'Corn Flour'),
      processingYields: const {},
      marketTax: MarketTax(),
      showDeleteTools: false,
      afkWeightProfile: AfkWeightProfile(
        maximumWeightLt: 4024,
        cookingSeconds: 1.2,
        alchemySeconds: alchemySeconds,
        currentCarriedWeightLt: 107.1,
        safetyBufferLt: 100,
        featheryStepsLevel: 5,
      ),
    ),
    saveState: (document) async => document,
    saveDebounce: Duration.zero,
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('afk-capture'),
      child: AppOverlayCoordinatorHost(
        child: MaterialApp(
          theme: spec.materialTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: ThemeSpecScope(
            spec: spec,
            child: Scaffold(
              body: PlannerView(
                controller: controller.active,
                externalActions: PlannerExternalActions(
                  openRecipeBook: (_) {},
                  copyName: (_) async {},
                  checkPrices: (_) async =>
                      throw StateError('No network in this test'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final target = controller.active.state.value.target;
  final button = find.byKey(ValueKey('planner-afk-load:${mode.key}:$target'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
  return controller;
}

Future<void> capture(WidgetTester tester, String name, {Finder? region}) async {
  final folder = Platform.environment['BSL_AFK_CAPTURE_DIR'];
  if (folder == null) return;
  for (final element in find.byType(Image).evaluate()) {
    await tester.runAsync(
      () => precacheImage((element.widget as Image).image, element),
    );
  }
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('afk-capture')),
  );
  final rect = tester
      .getRect(region ?? find.byKey(const ValueKey('planner-afk-split')))
      .shift(-tester.getTopLeft(find.byKey(const ValueKey('afk-capture'))));
  final layer = boundary.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    await Directory(folder).create(recursive: true);
    final image = await layer.toImage(rect.inflate(4), pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$folder/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
