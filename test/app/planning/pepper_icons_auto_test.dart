import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/ingredient_quality.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_engine.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart'
    as stored;
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  final repository = CatalogRepository(catalog);
  const assembly = PlannerAssembly();
  final rules = assembly.plannerRules(catalog.supportingData);
  final recipes = assembly.assembleRecipes(
    catalog: catalog.cooking,
    state: _state(CraftMode.cooking),
    supportingData: catalog.supportingData,
    mode: CraftMode.cooking,
    processingRecipes: catalog.processing.items,
  );

  test(
    'every assembled item and generated grade resolves real decodable artwork',
    () async {
      final artwork = <String, String>{};
      for (final mode in CraftMode.values) {
        final items = assembly.assembleRecipes(
          catalog: catalog.forMode(mode),
          state: _state(mode),
          supportingData: catalog.supportingData,
          mode: mode,
          processingRecipes: catalog.processing.items,
        );
        for (final name in items.keys) {
          final uri = repository.iconDataUriAcrossModes(
            mode,
            name,
            preferCleanArtwork: true,
          );
          expect(uri, isNotNull, reason: '${mode.key}: $name');
          artwork[uri!] = name;
        }
        for (final entry in catalog.forMode(mode).iconDataUris.entries) {
          artwork[entry.value] = entry.key;
        }
      }
      for (final entry in artwork.entries) {
        final codec = await ui.instantiateImageCodec(
          base64Decode(entry.key.split(',').last),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, greaterThan(1), reason: entry.value);
        expect(frame.image.height, greaterThan(1), reason: entry.value);
        frame.image.dispose();
        codec.dispose();
      }
    },
  );

  test(
    'Pepper quality identity, artwork and native grade agree in all modes',
    () {
      expect(recipes['High-Quality Pepper']!.marketId, '7323');
      expect(repository.bundledMarketId('High-Quality Pepper'), '7323');
      expect(repository.itemIconGrade('High-Quality Pepper'), 1);
      for (final mode in CraftMode.values) {
        expect(
          repository.iconDataUri(
            mode,
            'High-Quality Pepper',
            preferCleanArtwork: true,
          ),
          repository.iconDataUriAcrossModes(
            mode,
            'Pepper',
            preferCleanArtwork: true,
          ),
        );
      }
      expect(recipes['Cron Stone']?.marketId, isNull);
    },
  );

  test('unknown mushroom names cannot invent grades or artwork', () {
    for (final name in [
      'Rainbow Button Mushroom',
      'Volcanic Umbrella Mushroom',
      'Blue Umbrella Mushroom',
      'Rainbow Button Mushroom Sandwich',
      'Seafood Mushroom Salad',
      'Mild Rainbow Button Mushroom Cheese Melt',
    ]) {
      expect(
        ingredientQualityAlternatives(rules: rules, ingredientName: name),
        isEmpty,
        reason: name,
      );
      expect(recipes.containsKey('High-Quality $name'), isFalse);
    }
    expect(
      ingredientQualityAlternatives(
        rules: rules,
        ingredientName: 'Sky Mushroom',
      ),
      hasLength(2),
    );
  });

  PlanResult plan({
    double owned = 0,
    double stock = 4,
    bool ignore = false,
    String? grade,
    bool unknown = false,
    double? bid,
  }) => const PlannerEngine().buildPlan(
    mode: CraftMode.cooking,
    recipes: {...recipes, 'Pepper test': _recipe()},
    rules: rules,
    state: PlannerState(
      target: 'Pepper test',
      want: 4,
      ignoreIngredientInventory: ignore,
      inventory: {'High-Quality Pepper': owned},
      marketPrices: {
        'Pepper': 5100,
        'High-Quality Pepper': 2000,
        'Special Pepper': 14100,
      },
      marketStock: {
        'Pepper': 0,
        if (!unknown) 'High-Quality Pepper': stock,
        'Special Pepper': 1831,
      },
      marketPreorderPrices: {'High-Quality Pepper': ?bid},
      ingredientGrades: {'Pepper': ?grade},
    ),
  );

  test('HQ Pepper has a price and Auto chooses its lower covered cost', () {
    final row = plan(stock: 31964).missing.single;
    expect(row.name, 'High-Quality Pepper');
    expect(row.market.price, 2000);
    expect(row.market.total, 8000);
  });
  test('enough stock outranks a cheaper partial listing', () {
    expect(plan(stock: 1).missing.single.name, 'Special Pepper');
  });
  test(
    'owned plus stock covers the missing amount and only buying is costed',
    () {
      final row = plan(owned: 3, stock: 1).missing.single;
      expect(row.name, 'High-Quality Pepper');
      expect(row.missing, 1);
      expect(row.market.total, 2000);
      expect(row.market.status, 'ready');
    },
  );
  test('ignore inventory remains respected', () {
    expect(
      plan(owned: 3, stock: 1, ignore: true).missing.single.name,
      'Special Pepper',
    );
  });
  test('unknown stock does not outrank known coverage', () {
    expect(plan(unknown: true).missing.single.name, 'Special Pepper');
  });
  test(
    'manual grade remains available and uses the actual highest bid when sold out',
    () {
      final row = plan(grade: 'high', stock: 0, bid: 2500).missing.single;
      expect(row.name, 'High-Quality Pepper');
      expect(row.market.total, 10000);
    },
  );
  test('fully owned choice is used even if no units are listed', () {
    final result = plan(owned: 4, stock: 0);
    expect(result.steps.single.ingredients.single.name, 'High-Quality Pepper');
    expect(result.missing, isEmpty);
  });
  test('repeated inputs cannot spend the same listed units twice', () {
    final result = const PlannerEngine().buildPlan(
      mode: CraftMode.cooking,
      recipes: {...recipes, 'Pepper test': _recipe(twice: true)},
      rules: rules,
      state: PlannerState(
        target: 'Pepper test',
        want: 4,
        marketPrices: const {
          'Pepper': 5100,
          'High-Quality Pepper': 2000,
          'Special Pepper': 14100,
        },
        marketStock: const {
          'Pepper': 0,
          'High-Quality Pepper': 4,
          'Special Pepper': 1831,
        },
      ),
    );
    expect(result.steps.single.ingredients.map((row) => row.name), [
      'High-Quality Pepper',
      'Special Pepper',
    ]);
  });
}

stored.ModeState _state(CraftMode mode) => stored.ModeState(
  target: '',
  bonusTarget: '',
  market: stored.MarketState(),
  appearance: stored.AppearanceSettings.defaultsFor(mode),
);

Recipe _recipe({bool twice = false}) => Recipe(
  name: 'Pepper test',
  type: 'simple_alchemy',
  baseOutput: 1,
  group: null,
  method: null,
  ingredients: [
    for (var index = 0; index < (twice ? 2 : 1); index++)
      Ingredient(
        name: 'Pepper',
        quantity: 1,
        options: [],
        substituteGroup: null,
        substituteRatios: {},
      ),
  ],
  marketId: null,
  sourceNote: null,
  vendor: null,
  location: null,
  npcPrice: 0,
  qualityBase: null,
  qualityGrade: null,
  outputMinimum: null,
  outputMaximum: null,
);
