import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const assembly = PlannerAssembly();
  late CatalogSnapshot catalog;
  setUpAll(() {
    catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
  });

  ModeState state(
    CraftMode mode, {
    String target = '',
    int want = 1,
    String? fruit,
  }) => ModeState(
    target: target,
    want: want,
    bonusTarget: '',
    appearance: AppearanceSettings.defaultsFor(mode),
    market: MarketState(),
    substituteChoices: {'recipe:Fruit Juice:BDO group 3': ?fruit},
  );

  test(
    '31 Fruit Juice crafts use the same fruit count with Auto or a pinned fruit',
    () {
      const mode = CraftMode.cooking;
      final yieldPerCraft = assembly.engine.outputPerCraft(
        recipe: catalog.cooking.items['Fruit Juice']!,
        state: assembly.plannerState(state(mode)),
      );
      for (final choice in [null, 'Strawberry', 'Apple']) {
        final result = assembly.build(
          catalog: catalog,
          mode: mode,
          state: state(
            mode,
            target: 'Fruit Juice',
            want: (31 * yieldPerCraft).floor(),
            fruit: choice,
          ),
        );
        expect(result.steps.single.count, 31);
        final fruit = choice ?? 'Strawberry';
        final price = fruit == 'Apple' ? 1000 : 700;
        expect(
          {
            for (final row in result.missing)
              row.name: (row.need, row.market.price, row.market.total),
          },
          {
            fruit: (124, price, 124 * price),
            'Sugar': (93, 20, 1860),
            'Salt': (31, 20, 620),
            'Mineral Water': (155, 30, 4650),
          },
        );
      }
    },
  );

  test(
    'normal fruit and blood use the recipe group count across bundled formulas',
    () {
      // PC cooking/alchemy material groups 3 and 15–19. Grades are separate.
      const groups = [
        {
          'Apple',
          'Strawberry',
          'Grape',
          'Cherry',
          'Banana',
          'Pear',
          'Pineapple',
        },
        {'Wolf Blood', 'Rhino Blood', 'Flamingo Blood', 'Cheetah Dragon Blood'},
        {
          'Pig Blood',
          'Deer Blood',
          'Sheep Blood',
          'Ox Blood',
          'Goat Blood',
          'Waragon Blood',
          'Llama Blood',
        },
        {
          'Fox Blood',
          'Weasel Blood',
          'Raccoon Blood',
          'Marmot Blood',
          'Scorpion Blood',
          'Monkey Blood',
        },
        {
          'Troll Blood',
          'Bear Blood',
          'Ogre Blood',
          'Dinosaur Blood',
          'Lion Blood',
          'Yak Blood',
          'Tiger Blood',
        },
        {
          'Lizard Blood',
          'Bat Blood',
          'Kuku Bird Blood',
          'Cobra Blood',
          'Worm Blood',
        },
      ];
      final checked = <String, double>{};
      for (final mode in [CraftMode.alchemy, CraftMode.cooking]) {
        final recipes = assembly.assembleRecipes(
          catalog: catalog.forMode(mode),
          state: state(mode),
          supportingData: catalog.supportingData,
          sharedMetadata: catalog.alchemy.metadata,
          mode: mode,
        );
        for (final recipe in recipes.values) {
          for (final formula in [
            recipe,
            ...recipe.variants.map((v) => recipe.resolveVariant(v.id)),
          ]) {
            if (formula.type != 'cooking' && formula.type != 'alchemy') {
              continue;
            }
            for (final ingredient in formula.ingredients) {
              for (final group in groups.where(
                (g) => g.contains(ingredient.name),
              )) {
                for (final member in group) {
                  expect(
                    ingredient.options,
                    contains(member),
                    reason: formula.name,
                  );
                  expect(
                    ingredient.substituteRatios[member],
                    1,
                    reason: '${formula.name} / $member',
                  );
                }
                checked[recipe.name] = ingredient.quantity;
              }
            }
          }
        }
      }
      // Independent recipe amounts catch an error in the group quantity itself.
      expect(checked, containsPair('Fruit Juice', 4));
      expect(checked, containsPair('Fruit Wine', 5));
      expect(checked, containsPair('Fruit Pie', 6));
      expect(checked, containsPair('Dark Pudding', 7));
      expect(checked, containsPair('Antidote Elixir', 2));
      expect(checked, containsPair('Elixir of Wings', 4));
    },
  );
}
