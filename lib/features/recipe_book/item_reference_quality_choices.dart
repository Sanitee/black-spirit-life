part of 'recipe_book_item_info_view.dart';

// Use the same quality conversions and whole-item rounding as the planner.
// Processing only accepts its explicitly recorded alternatives, never a
// residence-Cooking/Alchemy quality inference.
List<List<_FormulaAlternative>> _qualityChoiceRows(
  RecipeBookController book,
  RecipeBookFormula formula,
  Ingredient ingredient,
  CraftMode fallbackMode,
) {
  if (formula.type.toLowerCase() == 'processing') return const [];
  final mode = formula.mode ?? fallbackMode;
  final recipes = book.modeController.owner.modes[mode]!.recipes;
  final rows = <List<_FormulaAlternative>>[];
  final bases = [
    _FormulaAlternative(
      name: ingredient.name,
      quantity: ingredient.unitsPerCraft(ingredient.name),
    ),
    ..._formulaAlternatives(ingredient, recipes: recipes),
  ];
  final seen = <String>{};
  var hasQuality = false;
  for (final base in bases) {
    if (!seen.add(base.name.toLowerCase())) continue;
    final row = <_FormulaAlternative>[base];
    for (final quality in ingredientQualityAlternatives(
      rules: book.modeController.owner.plannerRules,
      ingredientName: base.name,
    )) {
      final id = book.catalogRepository.bundledMarketId(quality.name);
      // Do not manufacture a grade that has no actual reference identity.
      if (id == null || isTemporarilyArchivedItem(quality.name, itemId: id)) {
        continue;
      }
      if (!seen.add(quality.name.toLowerCase())) continue;
      final explicit = bases
          .where((b) => b.name.toLowerCase() == quality.name.toLowerCase())
          .firstOrNull;
      row.add(
        explicit ??
            _FormulaAlternative(
              name: quality.name,
              quantity: ingredient.unitsPerCraft(
                base.name,
                qualityName: quality.name,
                qualityValue: quality.ratio,
              ),
            ),
      );
      hasQuality = true;
    }
    rows.add(row);
  }
  return hasQuality ? rows : const [];
}

List<String> _referenceFormulaNames(
  RecipeBookController book,
  RecipeBookFormula formula,
  CraftMode mode,
) {
  // The default is always the ingredient's base row. Resolving inventory,
  // vendor and alternative badges is unnecessary just to register its name.
  if (formula.ingredients.every(
    (ingredient) => book.referenceIngredientName(formula, ingredient) == null,
  )) {
    return formula.ingredients
        .map((ingredient) => ingredient.name)
        .toSet()
        .toList();
  }
  return _referenceChoices(
    book,
    formula,
    formula.mode ?? mode,
  ).map((row) => row.name).toSet().toList();
}
