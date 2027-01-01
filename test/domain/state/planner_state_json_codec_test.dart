import 'dart:convert';
import 'dart:typed_data';

import 'package:bdo_craft_planner_flutter/domain/gukbap_lab.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_content_scale.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:flutter_test/flutter_test.dart';

import 'state_test_fixture.dart';

void main() {
  const codec = PlannerStateJsonCodec();

  test('regional Gukbap names follow targets and stock only in local Beta', () {
    final raw = jsonDecode(codec.encode(buildStateFixture())) as JsonMap;
    final mode = raw['cooking'] as JsonMap;
    const old = 'Special Unjong Gukbap';
    const current = 'Special: Unjongga Gukbap';
    const name = GukbapLab.enabled ? current : old;
    mode['target'] = old;
    mode['favoriteRecipes'] = [old];
    mode['customCategories'] = [old];
    mode['inventory'] = {old: 5, 'Beef Bone Broth': 2};
    mode['substituteChoices'] = {'recipe:$old:Meat': 'Unjong Gukbap'};
    mode['extensions'] = {
      'customNote': old,
      'inventoryStorageV1': {
        'locations': [
          {
            'name': old,
            'quantities': {old: 5},
          },
        ],
      },
      'craftCompletionCredits': {
        jsonEncode([old, 1]): {old: 2},
      },
    };
    (raw['processing'] as JsonMap)['inventory'] = {old: 3, current: 4};
    final saved = codec.decode(jsonEncode(raw));
    final result = saved.cooking;
    expect(result.target, name);
    expect(result.favoriteRecipes, [name]);
    expect(result.inventory[name], 5);
    expect(
      result.inventory[GukbapLab.enabled ? 'Beef Stock' : 'Beef Bone Broth'],
      2,
    );
    expect(
      result.substituteChoices['recipe:$name:Meat'],
      GukbapLab.enabled ? 'Unjongga Gukbap' : 'Unjong Gukbap',
    );
    expect(result.customCategories, [old]);
    expect(result.extensions['customNote'], old);
    expect(result.extensions['inventoryStorageV1'], {
      'locations': [
        {
          'name': old,
          'quantities': {name: 5},
        },
      ],
    });
    expect(result.extensions['craftCompletionCredits'], {
      jsonEncode([name, 1]): {name: 2},
    });
    expect(saved.processing.inventory, {old: 3, current: 4});
    expect(
      codec.encode(codec.decode(codec.encode(saved))),
      codec.encode(saved),
    );
  });

  group('appearance after updating', () {
    const sakura = 'sakura-night-garden';
    const koi = 'koi-rain';
    const water = {
      koi: {'animated': true, 'strength': 43, 'loader': 'smoke'},
      'stillwater': {'animated': true, 'paused': true, 'speed': 61},
      'blue-below': {'animated': false, 'speed': 56},
    };

    JsonMap profile(String version, String background) {
      final json = jsonDecode(codec.encode(buildStateFixture())) as JsonMap;
      json['applicationVersion'] = version;
      for (final mode in CraftMode.values) {
        final data = json[mode.key] as JsonMap;
        (data['appearance'] as JsonMap)['background'] = background;
      }
      return json;
    }

    JsonMap oldLive(String background) => profile('0.1.24', background)
      ..remove('waterMotion')
      ..remove('sakuraMotion')
      ..['extensions'] = {
        'waterMotion': water,
        'sakuraMotion': {'animated': true, 'speed': 32},
        'unrelated': {'value': 17},
      };

    test(
      'an old Live save keeps the visible theme and recovers Beta controls',
      () {
        for (final id in water.keys) {
          final restored = codec.decode(jsonEncode(oldLive(id)));
          for (final mode in CraftMode.values) {
            expect(restored.forMode(mode).appearance.background, sakura);
          }
          expect(restored.sakuraMotion.animated, isTrue);
          expect(restored.sakuraMotion.speed, 32);
          expect(restored.waterMotion.forTheme(koi).strength, 43);
          expect(restored.waterMotion.forTheme(koi).loader, 'smoke');
          expect(restored.waterMotion.forTheme('stillwater').paused, isTrue);
          expect(restored.waterMotion.forTheme('blue-below').animated, isFalse);
          expect(restored.extensions, {
            'unrelated': {'value': 17},
          });
          expect(
            codec.decode(codec.encode(restored)).toJson(),
            restored.toJson(),
          );
        }
      },
    );

    test(
      'the empty motion defaults written on first 0.1.25 restart are repairable',
      () {
        final json = oldLive(koi)
          ..['applicationVersion'] = '0.1.25'
          ..['waterMotion'] = {}
          ..['sakuraMotion'] = buildStateFixture().sakuraMotion.toJson();
        final restored = codec.decode(jsonEncode(json));
        expect(restored.alchemy.appearance.background, sakura);
        expect(restored.sakuraMotion.animated, isTrue);
        expect(restored.sakuraMotion.speed, 32);
        expect(restored.waterMotion.forTheme(koi).animated, isTrue);
      },
    );

    test('a later choice wins per theme, including stop or pause', () {
      final json = oldLive(koi)
        ..['applicationVersion'] = '0.1.25'
        ..['waterMotion'] = {
          koi: {'animated': false, 'strength': 72},
          'blue-below': {'animated': true, 'paused': true},
        }
        ..['sakuraMotion'] = {'animated': false, 'size': 188};
      final restored = codec.decode(jsonEncode(json));
      expect(restored.processing.appearance.background, koi);
      expect(restored.sakuraMotion.animated, isFalse);
      expect(restored.sakuraMotion.size, 188);
      expect(restored.waterMotion.forTheme(koi).animated, isFalse);
      expect(restored.waterMotion.forTheme(koi).strength, 72);
      expect(restored.waterMotion.forTheme(koi).loader, 'theme');
      expect(restored.waterMotion.forTheme('blue-below').paused, isTrue);
      expect(restored.waterMotion.forTheme('stillwater').speed, 61);
      expect(codec.decode(codec.encode(restored)).toJson(), restored.toJson());
    });

    test('water themes without a saved animation choice start moving', () {
      for (final id in water.keys) {
        final json = profile('0.1.25', id)
          ..['waterMotion'] = {
            id: {'loader': 'blossom'},
          };
        final restored = codec.decode(jsonEncode(json));
        expect(restored.alchemy.appearance.background, id);
        final motion = restored.waterMotion.forTheme(id);
        expect(motion.animated, isTrue);
        expect(motion.paused, isFalse);
        expect(motion.speed, id == 'stillwater' ? 60 : 50);
        expect(motion.strength, id == koi ? 40 : 60);
        expect(motion.loader, 'blossom');
        for (final data in [<String, Object?>{}, null]) {
          json['waterMotion'] = data;
          final loaded = codec.decode(jsonEncode(json));
          for (final mode in CraftMode.values) {
            expect(loaded.forMode(mode).appearance.background, id);
          }
          expect(loaded.waterMotion.forTheme(id).animated, isTrue);
        }
      }
    });

    test(
      'a supported background stays selected even with old Beta controls',
      () {
        final json = oldLive('illuminated-ledger');
        final cooking = json['cooking'] as JsonMap;
        (cooking['appearance'] as JsonMap)['background'] = koi;
        final restored = codec.decode(jsonEncode(json));
        expect(restored.alchemy.appearance.background, 'illuminated-ledger');
        expect(restored.cooking.appearance.background, sakura);
        expect(restored.processing.appearance.background, 'illuminated-ledger');
      },
    );
  });

  test('utensil times survive weight edits and old saves start unset', () {
    final original = buildStateFixture();
    final initial = codec.decode(codec.encode(original)).afkWeightProfile;
    expect(initial.toJson(), isNot(contains('cookingSeconds')));
    expect(initial.cookingSeconds, 0);
    expect(initial.alchemySeconds, 0);
    final edited = original.copyWith(
      afkWeightProfile: initial
          .copyWith(cookingSeconds: 1.25, alchemySeconds: 3.5)
          .copyWith(safetyBufferLt: 12),
    );
    final profile = codec.decode(codec.encode(edited)).afkWeightProfile;
    expect(profile.cookingSeconds, 1.25);
    expect(profile.alchemySeconds, 3.5);
    expect(profile.safetyBufferLt, 12);
  });

  test(
    'loading spirit survives reload and defaults for missing or unknown names',
    () {
      final smoke = buildStateFixture();
      expect(smoke.marketLoadingSpirit, MarketLoadingSpirit.smoke);
      final blossom = smoke.copyWith(
        marketLoadingSpirit: MarketLoadingSpirit.blossom,
      );
      expect(
        codec.decode(codec.encode(blossom)).marketLoadingSpirit,
        MarketLoadingSpirit.blossom,
      );
      final old = smoke.toJson()..remove('marketLoadingSpirit');
      expect(
        codec.decode(jsonEncode(old)).marketLoadingSpirit,
        MarketLoadingSpirit.smoke,
      );
      old['marketLoadingSpirit'] = 'future';
      expect(
        codec.decode(jsonEncode(old)).marketLoadingSpirit,
        MarketLoadingSpirit.smoke,
      );
    },
  );

  test(
    'Planner content size defaults and survives native copies and reload',
    () {
      final initial = buildStateFixture();
      expect(initial.plannerContentScale, 1);
      final changed = initial.copyWith(plannerContentScale: 1.2);
      final copied = changed.copyWith(showDeleteTools: true);
      expect(copied.plannerContentScale, 1.2);
      final restored = codec.decode(codec.encode(copied));
      expect(restored.toJson(), copied.toJson());
      expect(restored.plannerContentScale, 1.2);
      final old = jsonDecode(codec.encode(changed)) as Map<String, Object?>;
      old.remove('plannerContentScale');
      expect(codec.decode(jsonEncode(old)).plannerContentScale, 1);
    },
  );

  test(
    'Planner content size safely normalizes invalid and oversized values',
    () {
      final source =
          jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
      for (final entry in <Object?, double>{
        null: 1,
        'large': 1,
        true: 1,
        -2: 1,
        0: 1,
        1.12: 1.12,
        3: 1.25,
      }.entries) {
        source['plannerContentScale'] = entry.key;
        expect(
          codec.decode(jsonEncode(source)).plannerContentScale,
          entry.value,
        );
      }
      expect(PlannerContentScale.normalize(double.nan), 1);
      expect(PlannerContentScale.normalize(double.infinity), 1);
      expect(PlannerContentScale.normalize(double.negativeInfinity), 1);
      expect(
        buildStateFixture()
            .copyWith(plannerContentScale: 3)
            .plannerContentScale,
        1.25,
      );
    },
  );

  test(
    'preorder prices round-trip separately and older saves need no migration',
    () {
      final initial = buildStateFixture();
      final old = codec.decode(codec.encode(initial));
      expect(old.alchemy.market.preorderPrices, isEmpty);
      expect(old.alchemy.market.preorderObservedAt, isEmpty);
      final state = initial.copyWith(
        alchemy: initial.alchemy.copyWith(
          market: initial.alchemy.market.copyWith(
            preorderPrices: const {'Old Item': 1200},
            preorderObservedAt: const {'Old Item': 10000},
          ),
        ),
      );
      final decoded = codec.decode(codec.encode(state));
      expect(decoded.toJson(), state.toJson());
      expect(decoded.alchemy.market.prices, initial.alchemy.market.prices);
      expect(decoded.alchemy.market.preorderPrices['Old Item'], 1200);
      expect(
        () => decoded.alchemy.market.preorderPrices['Old Item'] = 0,
        throwsUnsupportedError,
      );
    },
  );

  test('round-trips the complete native schema without losing extensions', () {
    final state = buildStateFixture();

    final decoded = codec.decode(codec.encode(state));

    expect(decoded.toJson(), state.toJson());
    expect(decoded.extensions['rootFuture'], [1, 2]);
    expect(decoded.afkWeightProfile.extensions['weightFuture'], isTrue);
    expect(decoded.alchemy.extensions['modeFuture'], {'enabled': true});
    expect(decoded.alchemy.market.unlistedItemNames, {
      'old item',
      'second item',
    });
    expect(decoded.alchemy.market.totalTrades['Old Item'], 1200);
    expect(decoded.alchemy.market.observedDailyTrades['Old Item'], 48);
    expect(decoded.alchemy.market.tradeObservationHours['Old Item'], 6);
    expect(decoded.alchemy.recipeVariantChoices, {
      'Old Item': 'preferred-low-cost',
    });
    expect(
      () => decoded.alchemy.recipeVariantChoices['Other Item'] = 'variant',
      throwsUnsupportedError,
    );
    expect(
      decoded
          .alchemy
          .recipeEdits['Old Item']!
          .ingredients
          .single
          .extensions['ingredientFuture'],
      isTrue,
    );
  });

  test('older native state defaults missing AFK weight profile safely', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    document.remove('afkWeightProfile');

    final decoded = codec.decode(jsonEncode(document));

    expect(decoded.afkWeightProfile.maximumWeightLt, 0);
    expect(decoded.afkWeightProfile.currentCarriedWeightLt, 0);
    expect(decoded.afkWeightProfile.safetyBufferLt, 20);
    expect(decoded.afkWeightProfile.featheryStepsLevel, 0);
    final reencoded = jsonDecode(codec.encode(decoded)) as Map<String, Object?>;
    expect(reencoded['afkWeightProfile'], {
      'maximumWeightLt': 0,
      'currentCarriedWeightLt': 0,
      'safetyBufferLt': 20,
      'featheryStepsLevel': 0,
    });
  });

  test('rejects invalid AFK weight values with precise paths', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    final profile = document['afkWeightProfile']! as Map<String, Object?>;

    profile['safetyBufferLt'] = -1;
    expect(
      () => codec.decode(jsonEncode(document)),
      throwsA(
        isA<PlannerStateFormatException>().having(
          (error) => error.path,
          'path',
          r'$.afkWeightProfile.safetyBufferLt',
        ),
      ),
    );

    profile['safetyBufferLt'] = 20;
    profile['featheryStepsLevel'] = 6;
    expect(
      () => codec.decode(jsonEncode(document)),
      throwsA(
        isA<PlannerStateFormatException>().having(
          (error) => error.path,
          'path',
          r'$.afkWeightProfile.featheryStepsLevel',
        ),
      ),
    );
  });

  test('older native market state defaults later market evidence safely', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    const laterFields = <String>[
      'unlistedItemNames',
      'tradeMarketIds',
      'totalTrades',
      'tradeObservedAt',
      'observedDailyTrades',
      'tradeObservationHours',
      'lastSoldAtEpochSeconds',
    ];
    for (final mode in const <String>['alchemy', 'cooking', 'processing']) {
      final modeState = document[mode]! as Map<String, Object?>;
      final market = modeState['market']! as Map<String, Object?>;
      for (final field in laterFields) {
        market.remove(field);
      }
    }

    final decoded = codec.decode(jsonEncode(document));

    expect(decoded.alchemy.market.unlistedItemNames, isEmpty);
    expect(decoded.cooking.market.unlistedItemNames, isEmpty);
    expect(decoded.processing.market.unlistedItemNames, isEmpty);
    expect(decoded.alchemy.market.tradeMarketIds, isEmpty);
    expect(decoded.alchemy.market.totalTrades, isEmpty);
    expect(decoded.alchemy.market.tradeObservedAt, isEmpty);
    expect(decoded.alchemy.market.observedDailyTrades, isEmpty);
    expect(decoded.alchemy.market.tradeObservationHours, isEmpty);
    expect(decoded.alchemy.market.lastSoldAtEpochSeconds, isEmpty);
    expect(
      codec.decode(codec.encode(decoded)).alchemy.market.unlistedItemNames,
      isEmpty,
    );
  });

  test('rejects negative persisted trade counters and rates', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    final alchemy = document['alchemy']! as Map<String, Object?>;
    final market = alchemy['market']! as Map<String, Object?>;

    market['totalTrades'] = <String, Object?>{'Old Item': -1};
    expect(
      () => codec.decode(jsonEncode(document)),
      throwsA(
        isA<PlannerStateFormatException>().having(
          (error) => error.path,
          'path',
          r'$.alchemy.market.totalTrades.Old Item',
        ),
      ),
    );

    market['totalTrades'] = <String, Object?>{'Old Item': 1};
    market['observedDailyTrades'] = <String, Object?>{'Old Item': -0.1};
    expect(
      () => codec.decode(jsonEncode(document)),
      throwsA(
        isA<PlannerStateFormatException>().having(
          (error) => error.path,
          'path',
          r'$.alchemy.market.observedDailyTrades.Old Item',
        ),
      ),
    );
  });

  test('older native state defaults missing recipe variant choices safely', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    for (final mode in const <String>['alchemy', 'cooking', 'processing']) {
      final modeState = document[mode]! as Map<String, Object?>;
      modeState.remove('recipeVariantChoices');
    }

    final decoded = codec.decode(jsonEncode(document));

    expect(decoded.alchemy.recipeVariantChoices, isEmpty);
    expect(decoded.cooking.recipeVariantChoices, isEmpty);
    expect(decoded.processing.recipeVariantChoices, isEmpty);
    final reencoded = jsonDecode(codec.encode(decoded)) as Map<String, Object?>;
    for (final mode in const <String>['alchemy', 'cooking', 'processing']) {
      final modeState = reencoded[mode]! as Map<String, Object?>;
      expect(modeState['recipeVariantChoices'], <String, String>{});
    }
  });

  test('older native state defaults missing AFK craft progress safely', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    for (final mode in const <String>['alchemy', 'cooking', 'processing']) {
      final modeState = document[mode]! as Map<String, Object?>;
      modeState.remove('afkCraftProgress');
    }

    final decoded = codec.decode(jsonEncode(document));

    expect(decoded.alchemy.afkCraftProgress, isEmpty);
    expect(decoded.cooking.afkCraftProgress, isEmpty);
    expect(decoded.processing.afkCraftProgress, isEmpty);
  });

  test('rejects AFK progress that can overclaim completed crafting', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    final alchemy = document['alchemy']! as Map<String, Object?>;
    final progress = alchemy['afkCraftProgress']! as Map<String, Object?>;
    final session = progress['Old%20Item']! as Map<String, Object?>;
    session['completedAttempts'] = 18;

    expect(
      () => codec.decode(jsonEncode(document)),
      throwsA(
        isA<PlannerStateFormatException>().having(
          (error) => error.path,
          'path',
          r'$.alchemy.afkCraftProgress.Old%20Item.completedAttempts',
        ),
      ),
    );
  });

  test('older native appearance defaults missing transition speed safely', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    for (final mode in const <String>['alchemy', 'cooking', 'processing']) {
      final modeState = document[mode]! as Map<String, Object?>;
      final appearance = modeState['appearance']! as Map<String, Object?>;
      appearance.remove('tabTransitionSpeed');
    }

    final decoded = codec.decode(jsonEncode(document));

    expect(decoded.alchemy.appearance.tabTransitionSpeed, 'normal');
    expect(decoded.cooking.appearance.tabTransitionSpeed, 'normal');
    expect(decoded.processing.appearance.tabTransitionSpeed, 'normal');
    final reencoded = jsonDecode(codec.encode(decoded)) as Map<String, Object?>;
    for (final mode in const <String>['alchemy', 'cooking', 'processing']) {
      final modeState = reencoded[mode]! as Map<String, Object?>;
      final appearance = modeState['appearance']! as Map<String, Object?>;
      expect(appearance['tabTransitionSpeed'], 'normal');
    }
  });

  test('captures unknown native fields in the nearest extension bucket', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    document['futureRootField'] = {'revision': 2};
    final alchemy = document['alchemy']! as Map<String, Object?>;
    alchemy['futureModeField'] = ['alpha', 'beta'];
    final market = alchemy['market']! as Map<String, Object?>;
    market['futureMarketField'] = 99;

    final state = codec.decode(jsonEncode(document));

    expect(state.extensions['futureRootField'], {'revision': 2});
    expect(state.alchemy.extensions['futureModeField'], ['alpha', 'beta']);
    expect(state.alchemy.market.extensions['futureMarketField'], 99);
    expect(
      codec.decode(codec.encode(state)).toJson(),
      state.toJson(),
      reason: 'captured extensions must survive the next native write',
    );
  });

  test('normalizes flexible recipe and metadata IDs to strings', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    final alchemy = document['alchemy']! as Map<String, Object?>;
    final edits = alchemy['recipeEdits']! as Map<String, Object?>;
    final recipe = edits['Old Item']! as Map<String, Object?>;
    recipe['marketId'] = 9007199254740991;
    final metadata = alchemy['ingredientMeta']! as Map<String, Object?>;
    final oldMetadata = metadata['Old Item']! as Map<String, Object?>;
    oldMetadata['marketId'] = true;

    final state = codec.decode(jsonEncode(document));

    expect(state.alchemy.recipeEdits['Old Item']!.marketId, '9007199254740991');
    expect(state.alchemy.ingredientMeta['Old Item']!.marketId, 'true');
  });

  test('persists reference-only recipe roles and rejects unknown roles', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    final alchemy = document['alchemy']! as Map<String, Object?>;
    final edits = alchemy['recipeEdits']! as Map<String, Object?>;
    final recipe = edits['Old Item']! as Map<String, Object?>;
    recipe['recipeRole'] = 'manual_conversion';

    final state = codec.decode(jsonEncode(document));
    expect(
      state.alchemy.recipeEdits['Old Item']?.role,
      RecipeRole.manualConversion,
    );
    final encoded = jsonDecode(codec.encode(state)) as Map<String, Object?>;
    final encodedAlchemy = encoded['alchemy']! as Map<String, Object?>;
    final encodedEdits = encodedAlchemy['recipeEdits']! as Map<String, Object?>;
    final encodedRecipe = encodedEdits['Old Item']! as Map<String, Object?>;
    expect(encodedRecipe['recipeRole'], 'manual_conversion');

    recipe['recipeRole'] = 'maybe_automatic';
    expect(
      () => codec.decode(jsonEncode(document)),
      throwsA(
        isA<PlannerStateFormatException>().having(
          (error) => error.path,
          'path',
          r'$.alchemy.recipeEdits.Old Item.recipeRole',
        ),
      ),
    );
  });

  test('normalizes recognized ingredient grades during native ingest', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    final alchemy = document['alchemy']! as Map<String, Object?>;
    alchemy['ingredientGrades'] = {
      'recipe:Old Item:Old Item': '  HiGh ',
      'blue-grade': '\tBLUE\n',
      'future-grade': ' rainbow ',
    };

    final state = codec.decode(jsonEncode(document));

    expect(state.alchemy.ingredientGrades, {
      'recipe:Old Item:Old Item': 'high',
      'blue-grade': 'blue',
      'future-grade': ' rainbow ',
    });
    expect(
      codec.decode(codec.encode(state)).alchemy.ingredientGrades,
      state.alchemy.ingredientGrades,
      reason: 'canonical grades and unknown future values must round-trip',
    );
  });

  test('round-trips the canonical Sakura background in every native mode', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    for (final mode in const <String>['alchemy', 'cooking', 'processing']) {
      final modeState = document[mode]! as Map<String, Object?>;
      final appearance = modeState['appearance']! as Map<String, Object?>;
      appearance['background'] = 'sakura-night-garden';
    }

    final decoded = codec.decode(jsonEncode(document));
    expect([
      decoded.alchemy.appearance.background,
      decoded.cooking.appearance.background,
      decoded.processing.appearance.background,
    ], everyElement('sakura-night-garden'));

    final redecoded = codec.decode(codec.encode(decoded));
    expect([
      redecoded.alchemy.appearance.background,
      redecoded.cooking.appearance.background,
      redecoded.processing.appearance.background,
    ], everyElement('sakura-night-garden'));
    expect(redecoded.toJson(), decoded.toJson());
  });

  test('rejects unsupported schemas and absent required native fields', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    for (final version in [0, 2]) {
      document['schemaVersion'] = version;
      expect(
        () => codec.decode(jsonEncode(document)),
        throwsA(
          isA<PlannerStateFormatException>().having(
            (error) => error.path,
            'path',
            r'$.schemaVersion',
          ),
        ),
      );
    }

    document['schemaVersion'] = 1;
    document.remove('alchemy');
    expect(
      () => codec.decode(jsonEncode(document)),
      throwsA(
        isA<PlannerStateFormatException>().having(
          (error) => error.path,
          'path',
          r'$.alchemy',
        ),
      ),
    );
  });

  test('rejects unknown fields on objects without extension storage', () {
    final document =
        jsonDecode(codec.encode(buildStateFixture())) as Map<String, Object?>;
    final alchemy = document['alchemy']! as Map<String, Object?>;
    final icons = alchemy['customIcons']! as Map<String, Object?>;
    final icon = icons['Old Item']! as Map<String, Object?>;
    icon['futureIconField'] = true;

    expect(
      () => codec.decode(jsonEncode(document)),
      throwsA(
        isA<PlannerStateFormatException>().having(
          (error) => error.path,
          'path',
          r'$.alchemy.customIcons.Old Item.futureIconField',
        ),
      ),
    );
  });

  test('exposes a byte validator suitable for AtomicFileStore', () {
    final encoded = codec.encode(buildStateFixture());
    expect(
      () => codec.validateBytes(Uint8List.fromList(utf8.encode(encoded))),
      returnsNormally,
    );
    expect(
      () => codec.validateBytes(Uint8List.fromList([0xff])),
      throwsA(isA<PlannerStateFormatException>()),
    );
  });
}
