import 'package:flutter/foundation.dart';

import '../../domain/state/planner_state.dart';

/// Content consumers do not need to rebuild when only the sidebar route changes.
/// The latest state is still available, including its route, and every other
/// mode-state input remains observable. Own and dispose this with the source.
final class ModeContentListenable extends ChangeNotifier
    implements ValueListenable<ModeState> {
  ModeContentListenable(this.source) : _previous = source.value {
    source.addListener(_changed);
  }

  final ValueListenable<ModeState> source;
  ModeState _previous;

  @override
  ModeState get value => source.value;

  void _changed() {
    final next = source.value;
    final unchanged = sameModeContent(_previous, next);
    _previous = next;
    if (!unchanged) notifyListeners();
  }

  @override
  void dispose() {
    source.removeListener(_changed);
    super.dispose();
  }
}

@visibleForTesting
bool sameModeContent(ModeState a, ModeState b) =>
    identical(a, b) ||
    (a.target == b.target &&
        a.want == b.want &&
        a.bonusTarget == b.bonusTarget &&
        a.bonusWant == b.bonusWant &&
        mapEquals(a.inventory, b.inventory) &&
        mapEquals(a.recipeEdits, b.recipeEdits) &&
        mapEquals(a.iconAliases, b.iconAliases) &&
        mapEquals(a.customIcons, b.customIcons) &&
        mapEquals(a.ingredientMeta, b.ingredientMeta) &&
        listEquals(a.customCategories, b.customCategories) &&
        mapEquals(a.substituteChoices, b.substituteChoices) &&
        mapEquals(a.ingredientGrades, b.ingredientGrades) &&
        mapEquals(a.recipeVariantChoices, b.recipeVariantChoices) &&
        listEquals(a.favoriteRecipes, b.favoriteRecipes) &&
        setEquals(a.hiddenItems, b.hiddenItems) &&
        a.bookFavoritesOnly == b.bookFavoritesOnly &&
        a.bookSearchIngredients == b.bookSearchIngredients &&
        (identical(a.market, b.market) ||
            _sameExtension(a.market.toJson(), b.market.toJson())) &&
        a.appearance == b.appearance &&
        a.ignoreTargetInventory == b.ignoreTargetInventory &&
        a.ignoreIngredientInventory == b.ignoreIngredientInventory &&
        a.alchemyMastery == b.alchemyMastery &&
        a.cookingMastery == b.cookingMastery &&
        a.processingMastery == b.processingMastery &&
        a.useMassProcessing == b.useMassProcessing &&
        setEquals(a.completedSteps, b.completedSteps) &&
        mapEquals(a.afkCraftProgress, b.afkCraftProgress) &&
        a.compatibility == b.compatibility &&
        _sameExtension(a.extensions, b.extensions));

bool _sameExtension(Object? a, Object? b) {
  if (identical(a, b) || a == b) return true;
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every(
          (key) => b.containsKey(key) && _sameExtension(a[key], b[key]),
        );
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        Iterable<int>.generate(
          a.length,
        ).every((i) => _sameExtension(a[i], b[i]));
  }
  return false;
}
