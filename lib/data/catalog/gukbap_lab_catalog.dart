import '../../domain/gukbap_lab.dart';
import '../../domain/models/catalog_models.dart';
import 'gukbap_lab_art.dart';
import 'resource_map_vendor_prices.dart';

const _shop = 'Big Auntie';
const _region = 'Land of the Morning Light';
const gukbapShopPrices = {GukbapLab.sauce: 1000000, GukbapLab.broth: 2500000};

// Group 4 has 15 meats. Goat already exists in Cooking, and these four
// have the same item artwork as Deer Meat (00007901) in the game data.
const _additionalMeats = {
  'Gazelle Meat': 7925,
  'Sea Lion Meat': 7960,
  'Rabbit Meat': 7961,
  'Rock Elephant Meat': 7962,
};

/// Apply the PC recipes in memory for local Beta only. Metadata and yields
/// come from BDOLytics crafting data checked against NA/EU on 31 Dec 2026.
CatalogSnapshot withGukbapLab(CatalogSnapshot original) {
  final ingredients = {
    for (final entry in gukbapShopPrices.entries)
      entry.key: _material(entry.key, price: entry.value.toDouble()),
  };
  final cooking = original.cooking;
  final meats = {
    'Pork',
    ...cooking.items['Moodle Gukbap']!.ingredients
        .singleWhere((item) => item.substituteGroup == 'BDO group 4')
        .options,
    'Goat Meat',
    ..._additionalMeats.keys,
  };
  final dishes = {
    for (final meal in GukbapLab.meals)
      meal.name: meal.advanced || meal.special
          ? _labRecipe(meal, meats)
          : _withMeats(cooking.items[meal.name]!, meats),
  };
  final support = original.supportingData;
  Map<String, Object?> existing(String key) =>
      support[key] as Map<String, Object?>;
  const tradeable = {...GukbapLab.bowlIds, ..._additionalMeats};
  const items = {...tradeable, ...GukbapLab.shopIds};
  return CatalogSnapshot(
    sourceSha256: original.sourceSha256,
    sourceByteCount: original.sourceByteCount,
    alchemy: original.alchemy,
    collisions: original.collisions,
    cooking: _extend(
      cooking,
      {
        for (final item in _additionalMeats.entries)
          item.key: _material(item.key, marketId: item.value.toString()),
        ...ingredients,
        ...dishes,
        GukbapLab.batchSauce: original.processing.items[GukbapLab.batchSauce]!,
      },
      {
        for (final name in _additionalMeats.keys)
          name: cooking.iconDataUris['Deer Meat']!,
        ...gukbapArt,
        GukbapLab.batchSauce:
            ?original.processing.iconDataUris[GukbapLab.batchSauce],
      },
    ),
    // As with Cron Meals, Simple Cooking here starts with prepared dishes.
    // Cooking mode also plans the underlying utensil recipes.
    processing: _extend(
      original.processing,
      {
        GukbapLab.sauce: ingredients[GukbapLab.sauce]!,
        for (final meal in GukbapLab.meals)
          if (meal.special) meal.name: dishes[meal.name]!,
      },
      {
        GukbapLab.sauce: gukbapArt[GukbapLab.sauce]!,
        for (final meal in GukbapLab.meals)
          meal.name: gukbapArt[meal.name] ?? cooking.iconDataUris[meal.name]!,
      },
    ),
    supportingData: {
      ...support,
      'marketIds': {
        ...existing('marketIds'),
        for (final item in tradeable.entries) item.key: item.value.toString(),
      },
      'marketNameIds': {
        ...existing('marketNameIds'),
        for (final item in tradeable.entries)
          item.key.toLowerCase(): item.value.toString(),
      },
      'itemWeightIds': {
        ...existing('itemWeightIds'),
        for (final item in items.entries) item.key: item.value.toString(),
      },
      'itemWeightsLtById': {
        ...existing('itemWeightsLtById'),
        for (final item in items.entries)
          item.value.toString(): _additionalMeats.containsKey(item.key)
              ? 0.03
              : 0.1,
      },
      'itemIconGrades': {
        ...existing('itemIconGrades'),
        for (final name in items.keys)
          name.toLowerCase(): _additionalMeats.containsKey(name) ? 0 : 3,
      },
      'itemIconGradesById': {
        ...existing('itemIconGradesById'),
        for (final item in items.entries)
          item.value.toString(): _additionalMeats.containsKey(item.key) ? 0 : 3,
      },
      'vendorInfo': {
        ...existing('vendorInfo'),
        // Buckwheat already has six map listings but no catalog purchase
        // price. Carry that same vendor price through to Cooking costs.
        for (final entry in {
          ...gukbapShopPrices,
          'Buckwheat': resourceMapVendorPrices['9082']!,
        }.entries)
          entry.key: {
            'vendor': _shop,
            'location': _region,
            'price': entry.value,
          },
      },
    },
  );
}

ModeCatalog _extend(
  ModeCatalog mode,
  Map<String, Recipe> additions,
  Map<String, String> icons,
) => ModeCatalog(
  mode: mode.mode,
  items: {...mode.items, ...additions},
  iconDataUris: {...mode.iconDataUris, ...icons},
  defaults: mode.defaults,
  metadata: mode.metadata,
  searchAliases: mode.searchAliases,
);

Recipe _material(String name, {double price = 0, String? marketId}) => Recipe(
  name: name,
  type: 'gathered',
  group: price > 0 ? 'NPC items' : 'Meat',
  baseOutput: 1,
  ingredients: const [],
  method: null,
  vendor: price > 0 ? _shop : null,
  location: price > 0 ? _region : null,
  npcPrice: price,
  marketId: marketId,
  qualityBase: null,
  qualityGrade: null,
  outputMinimum: null,
  outputMaximum: null,
  sourceNote: 'PC NA/EU · 31 Dec 2026',
);

Recipe _labRecipe(GukbapMeal meal, Set<String> meats) => Recipe(
  name: meal.name,
  type: meal.special ? 'processing' : 'cooking',
  group: meal.special ? 'Processing - Simple Cooking' : 'Cooking',
  method: meal.method,
  // Match Simple Cooking's normalized base and explicit, mastery-independent
  // bounds. One bowl per standard craft, ten for the bulk variant.
  baseOutput: meal.special ? 0.4 : 1,
  outputMinimum: 1,
  outputMaximum: 1,
  ingredients: [
    for (final item in meal.ingredients.entries)
      Ingredient(
        name: item.key,
        quantity: item.value.toDouble(),
        options: item.key == 'Pork' ? meats : const [],
        substituteGroup: switch (item.key) {
          'Pork' => 'BDO group 4',
          'Radish' => 'BDO group 79',
          'Napa Cabbage' => 'BDO group 8201200',
          _ => null,
        },
        substituteRatios: const {},
      ),
  ],
  marketId: GukbapLab.bowlIds[meal.name]!.toString(),
  vendor: null,
  location: null,
  npcPrice: 0,
  qualityBase: null,
  qualityGrade: null,
  defaultVariantId: meal.special ? 'standard-1x' : null,
  variants: [
    if (meal.special)
      for (final n in const [1, 10])
        RecipeVariant(
          id: 'standard-${n}x',
          label: 'Standard',
          routeId: 'standard',
          batchMultiplier: n,
          type: 'processing',
          method: meal.method,
          baseOutput: 0.4 * n,
          outputMinimum: n.toDouble(),
          outputMaximum: n.toDouble(),
          ingredients: [
            for (final e in {
              for (final entry in meal.ingredients.entries)
                entry.key: entry.value * n,
              if (n == 10) GukbapLab.batchSauce: 1,
            }.entries)
              Ingredient(
                name: e.key,
                quantity: e.value.toDouble(),
                options: const [],
                substituteGroup: null,
                substituteRatios: const {},
              ),
          ],
        ),
  ],
  sourceNote: 'PC NA/EU · 31 Dec 2026',
);

// Keep the original ingredient name, group and saved choices. Pork wins ties.
Recipe _withMeats(Recipe recipe, Set<String> meats) {
  if (!recipe.ingredients.any((item) => item.options.contains('Pork'))) {
    return recipe;
  }
  return Recipe(
    name: recipe.name,
    type: recipe.type,
    group: recipe.group,
    method: recipe.method,
    baseOutput: recipe.baseOutput,
    outputMinimum: recipe.outputMinimum,
    outputMaximum: recipe.outputMaximum,
    ingredients: [
      for (final item in recipe.ingredients)
        if (item.options.contains('Pork'))
          Ingredient(
            name: item.name,
            quantity: item.quantity,
            options: meats,
            substituteGroup: item.substituteGroup,
            substituteRatios: item.substituteRatios,
          )
        else
          item,
    ],
    marketId: recipe.marketId,
    vendor: recipe.vendor,
    location: recipe.location,
    npcPrice: recipe.npcPrice,
    qualityBase: recipe.qualityBase,
    qualityGrade: recipe.qualityGrade,
    sourceNote: recipe.sourceNote,
    variants: recipe.variants,
    defaultVariantId: recipe.defaultVariantId,
    role: recipe.role,
  );
}
