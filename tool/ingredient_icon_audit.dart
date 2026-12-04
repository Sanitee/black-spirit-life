import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';

void main(List<String> args) {
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  final repository = CatalogRepository(catalog);
  const assembly = PlannerAssembly();
  final rows = <Map<String, Object?>>[];
  for (final mode in CraftMode.values) {
    final recipes = assembly.assembleRecipes(
      catalog: catalog.forMode(mode),
      state: ModeState(
        target: '',
        bonusTarget: '',
        market: MarketState(),
        appearance: AppearanceSettings.defaultsFor(mode),
      ),
      supportingData: catalog.supportingData,
      mode: mode,
      sharedMetadata: catalog.alchemy.metadata,
      processingRecipes: catalog.processing.items,
    );
    for (final recipe in recipes.values) {
      final uri = repository.iconDataUriAcrossModes(
        mode,
        recipe.name,
        preferCleanArtwork: true,
      );
      rows.add({
        'mode': mode.key,
        'name': recipe.name,
        'marketId': recipe.marketId,
        'registryId': repository.bundledMarketId(recipe.name),
        'qualityBase': recipe.qualityBase,
        'grade': recipe.qualityGrade,
        'icon': uri != null,
        'type': recipe.type,
      });
    }
  }
  final missing = rows.where((row) => row['icon'] == false).toList();
  final result = {'count': rows.length, 'missing': missing, 'rows': rows};
  if (args.isNotEmpty) {
    File(
      args.first,
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(result));
  }
  stdout.writeln(jsonEncode({'count': rows.length, 'missing': missing}));
}
