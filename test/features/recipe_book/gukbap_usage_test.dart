import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/gukbap_lab.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/gukbap_usage.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_controller.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_item_info.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_item_info_view.dart';
import 'package:bdo_craft_planner_flutter/features/shared/shared_silver_amount.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ApplicationTestHarness harness;
  late RecipeBookController book;
  setUpAll(() async {
    harness = await ApplicationTestHarness.create();
    book = RecipeBookController(
      modeController: harness.bundle.controller.modes[CraftMode.cooking]!,
      catalogRepository: CatalogRepository.cached(harness.bundle.catalog),
      callingContext: RecipeBookCallingContext.planner,
      allowedTargets: const [],
    );
  });
  tearDownAll(() async {
    book.dispose();
    await harness.dispose();
  });
  if (!GukbapLab.enabled) {
    test('normal recipe details stay on the original food data', () {
      final food = book.itemInfoFor('Moodle Gukbap')!;
      expect(food.effects, ['Immediate Breath EXP (up to Breath Lv. 40)']);
      expect(food.summary, isNot(contains('Global Lab')));
      expect(isGukbapVendorItem(GukbapLab.broth), isFalse);
    });
    return;
  }
  test('each usage line describes its own tier and stat', () {
    for (final meal in GukbapLab.meals) {
      final card = book.itemInfoFor(meal.name)!;
      expect(card.summary, isNot(contains('Global Lab')), reason: meal.name);
      expect(card.summary, contains(meal.benefit));
      expect(
        card.effects.first,
        '${meal.fitnessLevel} · ${meal.fitnessExperience}',
      );
      expect(card.effects, contains(meal.sharedCooldown));
      expect(
        card.effects.contains('Fitness EXP boosts do not apply.'),
        meal.advanced || meal.special,
      );
      expect(
        card.acquisitionNotes.contains('Cooking · Master 1'),
        meal.advanced && !meal.special,
      );
      expect(
        card.acquisitionNotes.contains('Cooking · Artisan 1'),
        !meal.advanced && !meal.special,
      );
      expect(card.acquisitionNotes.join(), isNot(contains('Estimated yield')));
      expect(card.acquisitionFormulas, isNotEmpty);
      expect(
        card.acquisitionNotes.where((n) => n.startsWith('Global Lab ·')),
        isEmpty,
      );
      if (meal.special) {
        expect(
          book.itemInfoFor(meal.name, mode: CraftMode.processing)!.effects,
          card.effects,
        );
      }
    }
  });
  final spec = WaterThemes.koiRain;
  Widget render(Widget child) => MaterialApp(
    theme: spec.materialTheme(),
    home: ThemeSpecScope(
      spec: spec,
      child: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            textScaler: TextScaler.linear(1.6),
          ),
          child: SingleChildScrollView(
            child: SizedBox(width: 306, child: child),
          ),
        ),
      ),
    ),
  );
  testWidgets('usage wraps at large text and keeps its labels', (tester) async {
    final meal = GukbapLab.find('Special: Yukjo Gukbap')!;
    await tester.pumpWidget(
      render(GukbapUsage(meal: meal, style: ItemDetailStyle.meta(spec))),
    );
    expect(find.text('Strength Lv. 51+'), findsOneWidget);
    expect(find.text('+110.000 EXP'), findsOneWidget);
    expect(find.text('Global Lab'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('both Big Auntie prices use the standard silver artwork', (
    tester,
  ) async {
    for (final (name, price) in [
      (GukbapLab.sauce, 1000000),
      (GukbapLab.broth, 2500000),
    ]) {
      final info = book.itemInfoFor(name)!;
      expect(
        info.acquisitionNotes,
        contains('Buy from Big Auntie in Land of the Morning Light.'),
      );
      await tester.pumpWidget(
        render(
          ItemReferenceSections(
            controller: book,
            mode: CraftMode.cooking,
            name: name,
            info: info.copyWith(craftUses: const []),
            spec: spec,
          ),
        ),
      );
      expect(
        find.text('Big Auntie · Land of the Morning Light'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SharedSilverAmount>(find.byType(SharedSilverAmount))
            .value,
        price,
      );
      expect(tester.takeException(), isNull);
    }
  });
}
