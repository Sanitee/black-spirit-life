import 'package:bdo_craft_planner_flutter/app/state/mode_content_listenable.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

ModeState _base() => ModeState(
  target: 'Beer',
  bonusTarget: 'Good Beer',
  market: MarketState(),
  appearance: AppearanceSettings.defaultsFor(CraftMode.alchemy),
  extensions: {
    'future': {
      'list': [1, 2],
    },
  },
);

void main() {
  test('all mode content fields remain observable, only view is omitted', () {
    final a = _base();
    final cases = <String, ModeState>{
      'target': a.copyWith(target: 'Milk Tea'),
      'want': a.copyWith(want: 101),
      'bonusTarget': a.copyWith(bonusTarget: 'other'),
      'bonusWant': a.copyWith(bonusWant: 101),
      'inventory': a.copyWith(inventory: {'Beer': 3}),
      'recipeEdits': a.copyWith(recipeEdits: {'Beer': RecipeState()}),
      'iconAliases': a.copyWith(iconAliases: {'Beer': 'other'}),
      'customIcons': a.copyWith(
        customIcons: {
          'Beer': const CustomIconReference(
            relativePath: 'icons/test.png',
            sha256: 'test',
            mediaType: 'image/png',
            byteCount: 1,
          ),
        },
      ),
      'ingredientMeta': a.copyWith(
        ingredientMeta: {'Beer': IngredientMetadata(sourceNote: 'test')},
      ),
      'customCategories': a.copyWith(customCategories: ['test']),
      'substituteChoices': a.copyWith(substituteChoices: {'Beer:1': 'Potato'}),
      'ingredientGrades': a.copyWith(ingredientGrades: {'Beer:1': 'blue'}),
      'recipeVariantChoices': a.copyWith(
        recipeVariantChoices: {'Beer': 'other'},
      ),
      'favoriteRecipes': a.copyWith(favoriteRecipes: ['Beer']),
      'hiddenItems': a.copyWith(hiddenItems: {'Beer'}),
      'bookFavoritesOnly': a.copyWith(bookFavoritesOnly: true),
      'bookSearchIngredients': a.copyWith(bookSearchIngredients: true),
      'market': a.copyWith(market: a.market.copyWith(fetchedAt: 123)),
      'appearance': a.copyWith(
        appearance: AppearanceSettings.defaultsFor(CraftMode.cooking),
      ),
      'ignoreTargetInventory': a.copyWith(ignoreTargetInventory: false),
      'ignoreIngredientInventory': a.copyWith(ignoreIngredientInventory: false),
      'alchemyMastery': a.copyWith(alchemyMastery: 100),
      'cookingMastery': a.copyWith(cookingMastery: 100),
      'processingMastery': a.copyWith(processingMastery: 100),
      'useMassProcessing': a.copyWith(useMassProcessing: true),
      'completedSteps': a.copyWith(completedSteps: {'Beer'}),
      'afkCraftProgress': a.copyWith(
        afkCraftProgress: {
          'Beer': AfkCraftProgress(
            stepKey: 'Beer',
            targetName: 'Beer',
            targetAmount: 100,
            recipeName: 'Beer',
            planSignature: 'test',
            totalAttempts: 10,
            attemptsPerRound: 2,
          ),
        },
      ),
      'compatibility': a.copyWith(
        compatibility: LegacyModeState(alchemyYield: 4),
      ),
      'extensions': a.copyWith(
        extensions: {
          'future': {
            'list': [1, 3],
          },
        },
      ),
    };
    expect(cases.keys.toSet(), a.toJson().keys.toSet()..remove('view'));
    expect(sameModeContent(a, a.copyWith(view: 'inventory')), isTrue);
    for (final entry in cases.entries) {
      expect(sameModeContent(a, entry.value), isFalse, reason: entry.key);
    }
  });

  test('navigation and unchanged market receipts do not rebuild content', () {
    final source = ValueNotifier(_base());
    final content = ModeContentListenable(source);
    var events = 0;
    content.addListener(() => events++);
    for (final view in ['inventory', 'appearance', 'data', 'plan']) {
      source.value = source.value.copyWith(view: view);
      expect(content.value, same(source.value));
    }
    source.value = source.value.copyWith(
      market: source.value.market.copyWith(),
    );
    expect(events, 0);
    source.value = source.value.copyWith(
      market: source.value.market.copyWith(stock: {'Beer': 12}),
    );
    expect(events, 1);
    source.value = source.value.copyWith(
      market: source.value.market.copyWith(fetchedAt: 123),
    );
    expect(events, 2, reason: 'Freshness remains a visible change.');
    content.dispose();
    source.value = source.value.copyWith(want: 103);
    expect(events, 2);
    source.dispose();
  });

  test(
    'immutable theme specs reuse their material theme without crossing themes',
    () {
      final materialThemes = <Object>{};
      for (final spec in RetainedThemeRegistry.themes) {
        expect(spec.materialTheme(), same(spec.materialTheme()));
        materialThemes.add(spec.materialTheme());
      }
      expect(materialThemes.length, 3);
      final original = SakuraNightGardenSpec.theme;
      final changed = ThemeSpec(
        id: 'changed',
        displayName: 'changed',
        family: original.family,
        layoutProfile: original.layoutProfile,
        brightness: original.brightness,
        palette: StandardSpec.palette,
        typography: original.typography,
        geometry: original.geometry,
        materials: original.materials,
        motion: original.motion,
      );
      expect(changed.materialTheme(), isNot(same(original.materialTheme())));
      expect(
        changed.materialTheme().colorScheme.primary,
        changed.palette.primary,
      );
    },
  );
}
