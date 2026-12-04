import 'dart:io';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/exchange_catalog.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/opportunities/exchange_models.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book.dart';
import 'package:flutter_test/flutter_test.dart';

import '../planner/planner_review_projection_test.dart' as fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('new seals retain separate regional costs and limits', () {
    final currency = exchangeCatalog.singleWhere((c) => c.item.id == 980202);
    expect(currency.legacy, isFalse);
    final routes = currency.routes;
    expect(
      routes.where((r) => r.limit.kind == ExchangeLimitKind.oncePerFamily),
      hasLength(10),
    );
    expect(
      routes.where((r) => r.limit.kind == ExchangeLimitKind.weekly),
      hasLength(11),
    );
    expect(routes.where((r) => r.limit.isRepeatable), hasLength(7));
    List<(int, int, int?)> offers(int itemId) => [
      for (final r in routes.where((r) => r.rewards.single.item?.id == itemId))
        (r.inputCount, r.rewards.single.quantity, r.limit.maximum),
    ];
    expect(offers(761907), [(50, 1, 10)]);
    expect(offers(16080), [(700, 1000, 5), (100, 100, 5)]);
    for (final id in [1178, 820022, 734, 771, 748, 1161, 1200]) {
      expect(offers(id), [(80, 10, 1)]);
    }
  });
  test('shared item pages display boss box and seal sources', () async {
    final catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
    final app = fixture.controller(
      catalog,
      CraftMode.cooking,
      'Eilton Sandwich',
      100,
    );
    addTearDown(app.dispose);
    final repository = CatalogRepository.cached(catalog);
    final book = RecipeBookController(
      modeController: app.active,
      catalogRepository: repository,
      callingContext: RecipeBookCallingContext.planner,
      allowedTargets: const [],
    );
    addTearDown(book.dispose);
    expect(repository.bundledMarketId('Seal of the Undying'), '65619');
    final legacy = book.itemInfoFor('Seal of the Undying');
    expect(legacy?.summary ?? '', isNot(contains('Weekly duels')));
    for (final name in const [
      "Ancient Magic Crystal - Cobelinus",
      "Ancient Magic Crystal - Hystria",
      "Ancient Magic Crystal - Harphia",
      "Ancient Magic Crystal - Addis",
      "Ancient Magic Crystal - Carmae",
      "Ancient Magic Crystal - Viper",
      "Ancient Magic Crystal of Abundance - Armor",
      "Ancient Magic Crystal of Enchantment - Agility",
      "Ancient Magic Crystal of Abundance - Resonance",
      "Ancient Magic Crystal of Nature - Adamantine",
      "Ancient Magic Crystal of Crimson Flame - Power",
      "Ancient Magic Crystal of Abundance - Healing",
      "Ancient Magic Crystal of Nature - Fighting Spirit",
      "Ancient Magic Crystal of Nature - Giant",
      "Combined Magic Crystal - Gervish",
      "Combined Magic Crystal - Hoom",
      "Combined Magic Crystal - Macalod",
    ]) {
      final info = book.itemInfoFor(name);
      expect(
        info?.acquisitionNotes,
        contains(contains('Magic Crystal Box')),
        reason: '$name ${info?.acquisitionNotes}',
      );
    }
    for (final name in const [
      'HAN Combined Magic Crystal - Gervish',
      'HAN Combined Magic Crystal - Hoom',
      'HAN Combined Magic Crystal - Macalod',
    ]) {
      final info = book.itemInfoFor(name);
      expect(
        info?.acquisitionNotes ?? [],
        isNot(contains(contains('Magic Crystal Box'))),
        reason: name,
      );
    }
    for (final name in ['Corrupt Oil of Immortality', 'Sturdy Forest Tread']) {
      final notes = book.itemInfoFor(name)?.acquisitionNotes;
      expect(
        notes,
        contains(contains('80 Seal of the Undying')),
        reason: '$name $notes',
      );
    }
    expect(
      exchangeCatalog.singleWhere((c) => c.item.id == 761952).sourceActivity,
      contains('Hwanghae'),
    );
  });
}
