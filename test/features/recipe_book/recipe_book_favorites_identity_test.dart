import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_listing_identity.dart';
import 'package:flutter_test/flutter_test.dart';

const harmony = 'Harmony Draught';
const party = 'Harmony Draught - Demihuman';

PlannerState favoritesFixture({CraftMode active = CraftMode.processing}) {
  ModeState mode(CraftMode mode, String target) => ModeState(
    target: target,
    want: 11,
    bonusTarget: target,
    inventory: const {'Sugar': 33},
    completedSteps: const {'Synthetic completed step'},
    market: MarketState(),
    appearance: AppearanceSettings.defaultsFor(mode),
  );
  return PlannerState(
    applicationVersion: 'synthetic-favorites-test',
    lastSuccessfulWriteUtc: DateTime.utc(2026, 11, 10),
    activeMode: active,
    alchemy: mode(CraftMode.alchemy, 'Clear Liquid Reagent'),
    cooking: mode(CraftMode.cooking, 'Beer'),
    processing: mode(CraftMode.processing, 'Wheat Flour'),
    processingYields: const {'defaultYield': 2.5},
    marketTax: MarketTax(),
  );
}

RecipeBookController favoritesBook(
  PlannerApplicationController app,
  CraftMode mode, {
  RecipeBookCallingContext context = RecipeBookCallingContext.planner,
  Iterable<String>? allowed,
}) {
  final source = app.modes[mode]!;
  return RecipeBookController(
    modeController: source,
    catalogRepository: CatalogRepository(app.catalog),
    callingContext: context,
    allowedTargets: allowed ?? source.craftableNames,
  );
}

void main() {
  late CatalogSnapshot catalog;
  late PlannerApplicationController app;
  late RecipeBookController book;
  final saved = <PlannerState>[];
  setUpAll(() {
    catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
  });
  setUp(() {
    saved.clear();
    app = PlannerApplicationController(
      catalog: catalog,
      initialState: favoritesFixture(),
      saveState: (state) async {
        saved.add(state);
        return state;
      },
      saveDebounce: Duration.zero,
    );
    book = favoritesBook(app, CraftMode.processing);
  });
  tearDown(() async {
    book.dispose();
    await app.dispose();
  });

  for (final origin in CraftMode.values) {
    test('$origin finds saved Harmony favorites after clearing search', () {
      final host = favoritesBook(app, origin);
      addTearDown(host.dispose);
      host.setSearch('harmony');
      host.controllerForMode(CraftMode.alchemy).toggleFavorite(harmony);
      host.controllerForMode(CraftMode.alchemy).toggleFavorite(party);
      host.setSearch('');
      host.setFavoritesOnly(true);
      expect(
        host.snapshot.entries.map((e) => e.name),
        unorderedEquals([harmony, party]),
      );
      expect(host.snapshot.entries.every((e) => e.favorite), isTrue);
      host.setSearch('demihuman');
      expect(host.snapshot.entries.single.name, party);
      host.setSearch('');
      expect(host.snapshot.filteredCount, 2);
      expect(app.activeMode.value, CraftMode.processing);
      expect(app.active.state.value.target, 'Wheat Flour');
      expect(app.active.state.value.inventory, {'Sugar': 33});
    });

    test('$origin search lists identical Harmony only once', () {
      final host = favoritesBook(app, origin);
      addTearDown(host.dispose);
      host.setSearch('harmony');
      final entries = host.snapshot.entries.where((e) => e.name == harmony);
      expect(entries, hasLength(1));
      expect(entries.single.mode, CraftMode.alchemy);
      expect(host.previewRoutesFor(harmony).single.equivalentModes, {
        CraftMode.alchemy,
        CraftMode.processing,
      });
    });
  }

  test(
    'favorite saved through either identical copy survives reopen and removes once',
    () async {
      book.toggleFavorite(harmony);
      book.controllerForMode(CraftMode.alchemy).toggleFavorite(party);
      book.setFavoritesOnly(true);
      await app.flush();
      final restored = PlannerApplicationController(
        catalog: catalog,
        initialState: const PlannerStateJsonCodec().decode(
          const PlannerStateJsonCodec().encode(saved.last),
        ),
        saveState: (state) async => state,
      );
      addTearDown(restored.dispose);
      final reopened = favoritesBook(restored, CraftMode.processing);
      addTearDown(reopened.dispose);
      expect(reopened.favoritesOnly, isTrue);
      expect(
        reopened.snapshot.entries.map((e) => e.name),
        unorderedEquals([harmony, party]),
      );
      final entry = reopened.snapshot.entries.singleWhere(
        (e) => e.name == harmony,
      );
      reopened.controllerForMode(entry.mode!).toggleFavorite(entry.name);
      expect(reopened.snapshot.entries.map((e) => e.name), [party]);
      expect(
        restored.modes[CraftMode.processing]!.state.value.favoriteRecipes,
        isEmpty,
      );
      expect(restored.active.state.value.inventory, {'Sugar': 33});
    },
  );

  test('old favorites in both copies are removed in one action', () {
    for (final mode in [CraftMode.alchemy, CraftMode.processing]) {
      app.modes[mode]!.updateState(
        (s) => s.copyWith(favoriteRecipes: [harmony]),
      );
    }
    book.setFavoritesOnly(true);
    expect(book.snapshot.entries, hasLength(1));
    book.controllerForMode(CraftMode.alchemy).toggleFavorite(harmony);
    expect(book.snapshot.entries, isEmpty);
    for (final mode in [CraftMode.alchemy, CraftMode.processing]) {
      expect(app.modes[mode]!.state.value.favoriteRecipes, isEmpty);
    }
  });

  test(
    'different perfume formulas remain distinct and independently favoriteable',
    () {
      const name = 'Perfume of Tenacity';
      book.setSearch(name);
      expect(book.snapshot.entries.where((e) => e.name == name), hasLength(2));
      book.toggleFavorite(name);
      book.setFavoritesOnly(true);
      expect(book.snapshot.entries.single.mode, CraftMode.processing);
      book.setSearchByIngredient(true);
      book.setSearch('Caphras Essence');
      expect(book.snapshot.entries.single.mode, CraftMode.processing);
      expect(
        book.activateInMode(name, CraftMode.processing)?.mode,
        CraftMode.processing,
      );
    },
  );

  test('Bonus favorites remain inside the allowed target pool', () {
    book.controllerForMode(CraftMode.alchemy).toggleFavorite(party);
    final bonus = favoritesBook(
      app,
      CraftMode.processing,
      context: RecipeBookCallingContext.bonus,
      allowed: ['Wheat Flour'],
    );
    addTearDown(bonus.dispose);
    bonus.setFavoritesOnly(true);
    bonus.setSearch('');
    expect(bonus.snapshot.entries, isEmpty);
    bonus.toggleFavorite('Wheat Flour');
    expect(bonus.snapshot.entries.single.name, 'Wheat Flour');
  });

  test(
    'market refresh includes favorites from other categories with no search',
    () async {
      book.controllerForMode(CraftMode.alchemy).toggleFavorite(party);
      final requests = <PlannerMarketRequest>[];
      final marketBook = RecipeBookController(
        modeController: app.active,
        catalogRepository: CatalogRepository(catalog),
        callingContext: RecipeBookCallingContext.planner,
        allowedTargets: app.active.craftableNames,
        checkPrices: (request) async {
          requests.add(request);
          return PlannerMarketRefresh(
            prices: {party: 12345},
            stock: {party: 7},
            unlistedItemNames: {},
            fetchedAt: DateTime.now().millisecondsSinceEpoch,
            summary: 'Synthetic quotes',
          );
        },
      );
      addTearDown(marketBook.dispose);
      marketBook.setFavoritesOnly(true);
      await marketBook.checkMarket();
      expect(
        requests.any(
          (r) =>
              r.controller.mode == CraftMode.alchemy &&
              r.materialNames.contains(party),
        ),
        isTrue,
      );
      expect(marketBook.snapshot.entries.single.name, party);
      expect(marketBook.snapshot.entries.single.marketStock, 7);
    },
  );

  test(
    'edited formulas split again without stale identity or lost favorites',
    () {
      book.controllerForMode(CraftMode.alchemy).toggleFavorite(harmony);
      book.setSearch(harmony);
      expect(
        book.snapshot.entries.where((e) => e.name == harmony),
        hasLength(1),
      );
      app.active.updateState(
        (s) => s.copyWith(
          recipeEdits: {
            harmony: RecipeState(
              type: 'simple_alchemy',
              method: 'Simple Alchemy',
              baseOutput: 1,
              ingredients: [IngredientState(name: 'Sugar', quantity: 1)],
            ),
          },
        ),
      );
      final entries = book.snapshot.entries.where((e) => e.name == harmony);
      expect(entries, hasLength(2));
      expect(
        entries.singleWhere((e) => e.mode == CraftMode.alchemy).favorite,
        isTrue,
      );
      expect(
        entries.singleWhere((e) => e.mode == CraftMode.processing).favorite,
        isFalse,
      );
      app.active.updateState((s) => s.copyWith(recipeEdits: {}));
      expect(
        book.snapshot.entries.where((e) => e.name == harmony),
        hasLength(1),
      );
      final snapshot = book.snapshot;
      expect(
        snapshot.groupCounts
            .singleWhere((g) => g.group == ProcessingRecipeGroup.all)
            .count,
        snapshot.poolCount,
      );
      expect(
        snapshot.groupCounts
            .where((g) => g.group != ProcessingRecipeGroup.all)
            .fold(0, (n, g) => n + g.count),
        snapshot.poolCount,
      );
    },
  );

  test(
    'one shared star update saves once and keeps unrelated document fields',
    () async {
      for (final mode in [CraftMode.alchemy, CraftMode.processing]) {
        app.modes[mode]!.updateState(
          (s) => s.copyWith(favoriteRecipes: [harmony]),
        );
      }
      await app.flush();
      saved.clear();
      final before = app.documentSnapshot.toJson();
      book.toggleFavorite(harmony);
      await app.flush();
      expect(saved, hasLength(1));
      for (final mode in CraftMode.values) {
        expect(app.modes[mode]!.state.value.inventory, {'Sugar': 33});
        expect(app.modes[mode]!.state.value.completedSteps, {
          'Synthetic completed step',
        });
      }
      final after = app.documentSnapshot.toJson();
      for (final key in before.keys.where(
        (k) => ![
          'alchemy',
          'cooking',
          'processing',
          'lastSuccessfulWriteUtc',
        ].contains(k),
      )) {
        expect(after[key], before[key], reason: key);
      }
    },
  );

  for (final difference in [
    'item',
    'quantity',
    'substitute',
    'yield',
    'batch',
    'multiplier',
  ]) {
    test('listing identity retains a different $difference', () {
      Recipe recipe({bool changed = false}) => Recipe(
        name: 'Synthetic same name',
        type: difference == 'multiplier' ? 'alchemy' : 'processing',
        baseOutput: changed && difference == 'multiplier' ? 2 : 1,
        group: null,
        method: 'Grinding',
        ingredients: [
          Ingredient(
            name: 'Input',
            quantity: changed && difference == 'quantity' ? 2 : 1,
            options: changed && difference == 'substitute' ? ['Other'] : [],
            substituteGroup: null,
            substituteRatios: {},
          ),
        ],
        marketId: changed && difference == 'item' ? '2' : '1',
        sourceNote: null,
        vendor: null,
        location: null,
        npcPrice: 0,
        qualityBase: null,
        qualityGrade: null,
        outputMinimum: 1,
        outputMaximum: changed && difference == 'yield' ? 4 : 1,
        variants: changed && difference == 'batch'
            ? [
                RecipeVariant(
                  id: 'batch',
                  label: '10x',
                  type: 'processing',
                  method: 'Grinding',
                  baseOutput: 10,
                  ingredients: [],
                  outputMinimum: 10,
                  outputMaximum: 10,
                  batchMultiplier: 10,
                ),
              ]
            : [],
      );
      expect(
        recipeBookListingIdentity(recipe()),
        isNot(recipeBookListingIdentity(recipe(changed: true))),
      );
    });
  }
}
