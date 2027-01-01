import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/domain/state/recipe_search_recents.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_shared.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart'
    show studioTrial;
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

  test(
    'recents survive the real codec, cap at five, and preserve other state',
    () {
      final harness = PlannerTestHarness();
      addTearDown(harness.controller.dispose);
      final c = harness.controller.active;
      final before = harness.controller.documentSnapshot;
      final plan = c.plan.value;
      for (final name in [
        'One',
        'Two',
        'Three',
        'Four',
        'Five',
        'Six',
        'Two',
      ]) {
        c.rememberRecipeChoice('main', name);
      }
      c.rememberRecipeChoice('bonus', 'Bonus');
      c.rememberRecipeChoice('unsupported', 'Ignored');
      expect(c.recentRecipeChoices('main'), [
        'Two',
        'Six',
        'Five',
        'Four',
        'Three',
      ]);
      const codec = PlannerStateJsonCodec();
      final restored = codec.decode(
        codec.encode(harness.controller.documentSnapshot),
      );
      expect(recipeSearchRecents(restored.alchemy, 'main'), [
        'Two',
        'Six',
        'Five',
        'Four',
        'Three',
      ]);
      expect(recipeSearchRecents(restored.alchemy, 'bonus'), ['Bonus']);
      expect(restored.cooking.toJson(), before.cooking.toJson());
      expect(restored.processing.toJson(), before.processing.toJson());
      expect(
        c.state.value.copyWith(extensions: before.alchemy.extensions).toJson(),
        before.alchemy.toJson(),
      );
      expect(identical(c.plan.value, plan), isTrue);
      c.forgetRecipeChoice('main', 'two');
      expect(c.recentRecipeChoices('main'), ['Six', 'Five', 'Four', 'Three']);
      expect(c.recentRecipeChoices('bonus'), ['Bonus']);
    },
  );

  test('malformed histories are ignored and deduplicated', () {
    final harness = PlannerTestHarness();
    addTearDown(harness.controller.dispose);
    final original = harness.controller.active.state.value;
    final malformed = original.copyWith(
      extensions: {
        'untouched': {'a': 1},
        recipeSearchRecentsKey: {
          'main': [null, 12, '', 'Beer', 'beer', 'Milk'],
          'other': 7,
        },
      },
    );
    expect(recipeSearchRecents(malformed, 'main'), ['Beer', 'Milk']);
    final next = changeRecipeSearchRecent(
      malformed,
      'main',
      'Beer',
      remove: true,
    );
    expect(recipeSearchRecents(next, 'main'), ['Milk']);
    expect(next.extensions['untouched'], {'a': 1});
    expect((next.extensions[recipeSearchRecentsKey] as Map)['other'], 7);
    expect(
      recipeSearchRecents(
        original.copyWith(extensions: {recipeSearchRecentsKey: 4}),
        'main',
      ),
      isEmpty,
    );
  });

  testWidgets(
    'wide Bonus recipe selection feeds compact search history on resize',
    (tester) async {
      final c = await host(tester, width: 1440);
      final main = c.active.state.value.target;
      const name = 'Pure Powder Reagent';
      if (studioTrial) {
        await tester.tap(find.byKey(const ValueKey('bonus-quick:$name')));
      } else {
        await tester.tap(clear());
        await tester.pumpAndSettle();
        await tester.tap(option(name));
      }
      await tester.pumpAndSettle();
      expect(c.active.state.value.bonusTarget, name);
      expect(c.active.recentRecipeChoices('bonus'), [name]);
      tester.view.physicalSize = const Size(800, 900);
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, name);
      await tester.tap(clear());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('remove-recent:bonus:$name')),
        findsOneWidget,
      );
      expect(c.active.state.value.target, main);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'clear opens all Bonus choices; recent removal does not select or erase a recipe',
    (tester) async {
      final c = await host(tester);
      c.active.rememberRecipeChoice('bonus', 'Pure Powder Reagent');
      c.active.rememberRecipeChoice('bonus', 'Removed old recipe');
      await tester.pumpAndSettle();
      final before = c.documentSnapshot;
      await tester.tap(clear());
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, isEmpty);
      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('A–Z'), findsOneWidget);
      expect(find.text('Removed old recipe'), findsNothing);
      expect(
        tester.getTopLeft(option('Pure Powder Reagent')).dy,
        lessThan(tester.getTopLeft(option('Clear Liquid Reagent')).dy),
      );
      expect(
        tester.getTopLeft(option('Clear Liquid Reagent')).dy,
        lessThan(tester.getTopLeft(option("Clown's Blood")).dy),
      );
      await tester.tap(
        find.byKey(const ValueKey('remove-recent:bonus:Pure Powder Reagent')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recent'), findsNothing);
      expect(option('Pure Powder Reagent'), findsOneWidget);
      expect(field(tester).controller!.text, isEmpty);
      expect(c.active.state.value.bonusTarget, before.alchemy.bonusTarget);
      expect(c.active.state.value.inventory, before.alchemy.inventory);
      await tester.tap(option("Clown's Blood"));
      await tester.pumpAndSettle();
      expect(c.active.state.value.bonusTarget, "Clown's Blood");
      expect(c.active.recentRecipeChoices('bonus').first, "Clown's Blood");
      expect(find.text('Recent'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'clearing and dismissing main search preserves completed steps and the selected plan',
    (tester) async {
      final c = await host(tester, bonus: false);
      c.active.updateState(
        (s) => s.copyWith(completedSteps: {'Clear Liquid Reagent'}),
      );
      await tester.pumpAndSettle();
      final before = c.documentSnapshot;
      await tester.tap(clear());
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tapAt(const Offset(1300, 650));
      await tester.pumpAndSettle();
      expect(c.documentSnapshot.toJson(), before.toJson());
      expect(field(tester).controller!.text, before.alchemy.target);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'typed filtering ignores recents; keyboard selection records the actual chosen recipe',
    (tester) async {
      final c = await host(tester);
      c.active.rememberRecipeChoice('bonus', 'Pure Powder Reagent');
      await tester.enterText(
        find.descendant(
          of: find.byType(PlannerTargetChooser),
          matching: find.byType(TextField),
        ),
        'Clown',
      );
      await tester.pumpAndSettle();
      expect(find.text('Recent'), findsNothing);
      expect(option('Pure Powder Reagent'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(c.active.state.value.bonusTarget, "Clown's Blood");
      expect(c.active.recentRecipeChoices('bonus'), [
        "Clown's Blood",
        'Pure Powder Reagent',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final theme in [
    SakuraNightGardenSpec.theme,
    IlluminatedLedgerSpec.theme,
    StandardSpec.theme,
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Bonus clear and recents geometry ${theme.id} $scale', (
        tester,
      ) async {
        final c = await host(tester, spec: theme, scale: scale);
        c.active.rememberRecipeChoice('bonus', 'Pure Powder Reagent');
        await tester.pumpAndSettle();
        final trigger = find.byType(PlannerTargetChooser);
        final clearRect = tester.getRect(clear());
        final fieldRect = tester.getRect(
          find.descendant(of: trigger, matching: find.byType(TextField)),
        );
        expect((clearRect.center.dy - fieldRect.center.dy).abs(), lessThan(2));
        expect(clearRect.right, lessThan(fieldRect.right - 20));
        await capture(
          tester,
          'closed-${theme.id}-$scale',
          tester.getRect(trigger).inflate(16),
        );
        await tester.tap(clear());
        await tester.pumpAndSettle();
        final remove = find.byKey(
          const ValueKey('remove-recent:bonus:Pure Powder Reagent'),
        );
        final row = option('Pure Powder Reagent');
        expect(
          (tester.getCenter(remove).dy - tester.getCenter(row).dy).abs(),
          lessThan(2),
        );
        expect(
          tester.getRect(remove).left,
          greaterThan(tester.getRect(row).right),
        );
        final popup = find.byWidgetPredicate(
          (w) =>
              w is AppSurface &&
              w.semanticLabel == 'Bonus recipe target choices',
        );
        expect(
          tester.getRect(popup).right,
          lessThanOrEqualTo(tester.view.physicalSize.width),
        );
        await capture(
          tester,
          'recent-${theme.id}-$scale',
          tester
              .getRect(trigger)
              .expandToInclude(tester.getRect(popup))
              .inflate(16),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}

Finder clear() => find.descendant(
  of: find.byType(PlannerTargetChooser),
  matching: find.byWidgetPredicate(
    (w) => w is AppSearchClear && w.semanticLabel == 'Clear search',
  ),
);
Finder option(String name) => find.byWidgetPredicate(
  (w) => w is AppButton && w.semanticLabel == 'Select $name',
);
TextField field(WidgetTester tester) => tester.widget<TextField>(
  find.descendant(
    of: find.byType(PlannerTargetChooser),
    matching: find.byType(TextField),
  ),
);

Future<PlannerApplicationController> host(
  WidgetTester tester, {
  bool bonus = true,
  ThemeSpec? spec,
  double scale = 1,
  double? width,
}) async {
  // Wide trial windows expose all choices directly. The search field is
  // retained in compact windows and when the UI text is enlarged.
  final compact = studioTrial && bonus && scale <= 1.25;
  await setPlannerTestSize(tester, Size(width ?? (compact ? 800 : 1440), 900));
  final fixture = PlannerTestHarness();
  final c = PlannerApplicationController(
    catalog: catalog,
    initialState: fixture.controller.documentSnapshot,
    saveState: (s) async => s,
    saveDebounce: Duration.zero,
  );
  await fixture.controller.dispose();
  addTearDown(c.dispose);
  final theme = spec ?? SakuraNightGardenSpec.theme;
  final actions = PlannerExternalActions(
    openRecipeBook: (_) {},
    copyName: (_) async {},
    checkPrices: (_) async => throw StateError('No network'),
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('search-capture'),
      child: MaterialApp(
        theme: theme.materialTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: ThemeSpecScope(
          spec: theme,
          child: Scaffold(
            body: bonus
                ? BonusView(controller: c.active, externalActions: actions)
                : PlannerView(controller: c.active, externalActions: actions),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return c;
}

Future<void> capture(WidgetTester tester, String name, Rect rect) async {
  final folder = Platform.environment['BSL_SEARCH_CAPTURE_DIR'];
  if (folder == null) return;
  for (final element in find.byType(Image).evaluate()) {
    await tester.runAsync(
      () => precacheImage((element.widget as Image).image, element),
    );
  }
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('search-capture')),
  );
  final layer = boundary.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    await Directory(folder).create(recursive: true);
    final image = await layer.toImage(
      rect.intersect(const Rect.fromLTWH(0, 0, 1440, 900)),
      pixelRatio: 1,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$folder/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
