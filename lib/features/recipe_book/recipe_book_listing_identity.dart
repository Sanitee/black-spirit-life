import 'dart:convert';

import '../../domain/models/catalog_models.dart';
import 'recipe_book_item_info.dart';
import 'recipe_book_preview_routes.dart';

final _identities = Expando<Map<String?, String>>(
  'recipe book listing identities',
);

/// The same item and complete recipe family may appear in multiple catalogs.
/// Different item IDs, formulas, batches, yields or substitutes stay separate.
/// Recipe definitions are immutable, so favorite/market changes reuse this work.
String recipeBookListingIdentity(Recipe recipe, {String? marketId}) =>
    (_identities[recipe] ??= {})[marketId ?? recipe.marketId] ??= jsonEncode([
      recipe.name.trim().toLowerCase(),
      marketId ?? recipe.marketId,
      recipe.role.name,
      (recipeBookFormulas(
        recipe,
      ).map(_formulaIdentityWithYields).toSet().toList()..sort()),
    ]);

String _formulaIdentityWithYields(RecipeBookFormula formula) => jsonEncode([
  recipeBookPreviewFormulaIdentity(formula),
  // Residence output uses a base multiplier. Processing with explicit bounds
  // ignores its historical baseOutput fallback. Do not collapse those rules.
  switch (formula.type) {
    'alchemy' || 'cooking' => [formula.type, formula.baseOutput],
    'processing'
        when formula.outputMinimum == null && formula.outputMaximum == null =>
      ['legacy-processing', formula.baseOutput],
    _ => null,
  },
]);
