import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../catalog/temporarily_archived_items.dart';
import '../gukbap_lab.dart';
import '../models/catalog_models.dart';
import '../models/craft_mode.dart';

part 'recipe_experience_data.dart';
part 'reviewed_recipe_experience_data.dart';

/// Base experience for one successful execution of an audited recipe formula.
///
/// This is not experience per produced item, per hour, or mastery-adjusted EXP.
/// Missing and unverified source zeroes deliberately have no record.
final class RecipeExperience {
  const RecipeExperience({
    required this.value,
    required this.estimated,
    required this.skill,
    required this.sourceReference,
  });

  final double value;
  final bool estimated;
  final String skill;

  /// Internal reference/estimate provenance; not an additional UI tooltip.
  final String sourceReference;
}

/// Returns EXP only for the active, audited formula. Resolve selected variants
/// before calling: a different batch, method or edited ingredient is not assumed
/// to award the same experience merely because its product has the same name.
RecipeExperience? experienceFor(Recipe recipe, CraftMode mode) {
  if (!recipe.isCraftable ||
      _obsoleteRecipeNames.contains(_fold(recipe.name)) ||
      _obsoleteRecipeIds.contains(recipe.marketId) ||
      isTemporarilyArchivedItem(recipe.name, itemId: recipe.marketId)) {
    return null;
  }
  final key =
      '${mode.key}|${_fold(recipe.name)}|${recipeExperienceSignature(recipe)}';
  final reference =
      _reviewedRecipeExperienceReferences[key] ??
      _recipeExperienceReferences[key] ??
      (GukbapLab.enabled ? _gukbapExperience[key] : null);
  if (reference == null || reference.skill != experienceSkillFor(recipe)) {
    return null;
  }
  return reference;
}

// Exact NA/EU formulas reviewed 31 Dec 2026, including the expanded group 4.
// Simple Cooking records with zero XP remain outside the EXP calculation.
const _gukbapRecipeKeys = {
  'cooking|moodle gukbap|22c30d9830d1b3ac21cb62000339406669fa214fa634401a66cd108e7b0085c5':
      '820856:d17d841f28f2',
  'cooking|byeot county gukbap|a7ce770eb1ec15eca8586c431a491d7fec8b66da6a342e336c6357b60c22c106':
      '820858:3372faa0e2bb',
  'cooking|bukpo gukbap|0b94694df1370ee8bda59c41dad727437d87985a2764c42d93dbdaa18fbdaf10':
      '821489:1806d66793e0',
  'cooking|yukjo gukbap|33e0f206f2f7e79b0e28340e809e4709bd690a4ac3b6787beccaef432beb0473':
      '821490:e74bd4a272c8',
  'cooking|unjongga gukbap|08aac05ca6fd8a2c26a34876de13e854764c54e8fb63b1500609d9f2a052861a':
      '821491:8259bbaf028e',
};
final _gukbapExperience = {
  for (final entry in _gukbapRecipeKeys.entries)
    entry.key: RecipeExperience(
      value: 1000,
      estimated: false,
      skill: 'cooking',
      sourceReference:
          'https://bdolytics.com/api/trpc/calculator.getCraftingRecipes recipes=${entry.value}',
    ),
};

/// The life skill rewarded by the active method, independent of the tab that
/// contains it. Worker/refinery and unsupported production methods are omitted.
String? experienceSkillFor(Recipe recipe) {
  if (!recipe.isCraftable) return null;
  final method = _fold(recipe.method ?? '').replaceAll(RegExp(r'[\s_-]+'), '');
  if (method.startsWith('simplealchemy')) return 'alchemy';
  if (method.startsWith('simplecooking')) return 'cooking';
  if (_processingMethods.contains(method)) return 'processing';
  final type = _fold(recipe.type);
  if (type == 'alchemy' || type == 'simple_alchemy') return 'alchemy';
  if (type == 'cooking' || type == 'simple_cooking') return 'cooking';
  return null;
}

const _processingMethods = <String>{
  'chopping',
  'drying',
  'filtering',
  'grinding',
  'heating',
  'shaking',
  'manufacture',
};

// Removed from the game in September 2026. Historical values are not current
// crafting choices, even while older reference catalog entries remain present.
const _obsoleteRecipeNames = <String>{
  'tenacious origin of life',
  'rough opulent crystal',
  'flawless spirit stone',
};
const _obsoleteRecipeIds = <String>{'5303', '5304', '5305'};

/// Stable formula identity shared with the reference generator. It includes
/// substitution semantics and output bounds, but not presentation metadata.
/// Adding source coverage requires an audited regeneration, not a name-only
/// fallback that would silently assign EXP to user-authored formulas.
String recipeExperienceSignature(Recipe recipe) {
  final ingredients = recipe.ingredients.map((ingredient) {
    final options = ingredient.options.map(_fold).toSet().toList()..sort();
    final ratios =
        ingredient.substituteRatios.entries
            .map((entry) => <Object>[_fold(entry.key), entry.value.toDouble()])
            .toList()
          ..sort((a, b) => (a.first as String).compareTo(b.first as String));
    return <String, Object?>{
      'name': _fold(ingredient.name),
      'quantity': ingredient.quantity.toDouble(),
      'options': options,
      'group': ingredient.substituteGroup == null
          ? null
          : _fold(ingredient.substituteGroup!),
      'ratios': ratios,
    };
  }).toList()..sort((a, b) => jsonEncode(a).compareTo(jsonEncode(b)));
  return sha256
      .convert(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'type': _fold(recipe.type),
            'method': recipe.method == null ? null : _fold(recipe.method!),
            'baseOutput': recipe.baseOutput.toDouble(),
            'outputMinimum': recipe.outputMinimum?.toDouble(),
            'outputMaximum': recipe.outputMaximum?.toDouble(),
            'marketId': recipe.marketId,
            'ingredients': ingredients,
          }),
        ),
      )
      .toString();
}

String _fold(String value) => value.trim().toLowerCase();
