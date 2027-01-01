import 'dart:io';

import 'package:bdo_gathering_companion/domain/bairog_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late BairogCalculatorData data;
  late BairogCalculator calculator;

  setUpAll(() {
    final source = File(
      'assets/data/bairog_calculator.json',
    ).readAsStringSync();
    data = BairogCalculatorData.fromJsonString(source);
    expect(data.gatheringTypes, hasLength(13));
    expect(data.gatheringItemTypes, hasLength(128));
    expect(data.dropRates, hasLength(342));
    expect(data.rotations, hasLength(22));
    calculator = BairogCalculator(data);
  });

  test(
    'December routes retain observed speeds and separate estimated drops',
    () {
      final mining = calculator.projectRoute(
        routeId: 54,
        settings: const BairogCalculatorSettings(),
      );
      final tanning = calculator.projectRoute(
        routeId: 55,
        settings: const BairogCalculatorSettings(),
      );
      for (final p in [mining, tanning]) {
        expect(p.route.videoUrl, isNull);
        expect(p.sourceBenchmark, isNull);
        expect(bairogAdditionalGuides[p.route.id], isNotNull);
      }
      expect(mining.route.sessionCount, 12);
      expect(mining.route.totalHours, 15.3);
      expect(mining.effectiveGathersPerHour, 784);
      expect(tanning.route.sessionCount, 2);
      expect(tanning.route.totalHours, 1.6);
      expect(tanning.effectiveGathersPerHour, 858);
      _expectRoute(mining, {
        4006: 784 * 3 * 5 * 1.45,
        4017: 784 * 0.17137216607323 * 2.4 * 5 * 1.45,
        4998: 169.7031799947646,
      });
      _expectRoute(tanning, {
        6025: 858 * 7 * 5 * 1.45,
        40754: 858 * 0.0020495500388565 * 4.0985 * 1.85 * 1.45,
        4998: 412.41044595555604,
      });
    },
  );

  test('Agris bonuses apply to base loot with identical point costs', () {
    for (final (id, cost, primary, roll) in [
      (54, 84, 4006, 3),
      (55, 44, 6025, 7),
    ]) {
      final settings = BairogCalculatorSettings(
        agrisEnabled: true,
        minigameMode: BairogMinigameMode.none,
        customGathersPerHour: {id: 100},
      );
      BairogRouteProjection project(BairogCalculatorSettings setup) =>
          calculator.projectRoute(
            routeId: id,
            settings: setup,
            marketPricesByBdoItemId: {primary: 1000},
          );
      final off = project(settings.copyWith(agrisEnabled: false));
      expect(off.agrisPointsPerHour, 0);
      for (final (completed, bonus) in [(false, 2), (true, 3)]) {
        final on = project(
          settings.copyWith(bookOfMargahanCompleted: completed),
        );
        expect(on.agrisPointsPerHour, 100 * cost);
        final extra = 100 * roll * bonus;
        expect(
          on.bdoItemAmountsPerHour[primary]! -
              off.bdoItemAmountsPerHour[primary]!,
          extra,
        );
        expect(on.agrisSilverBonusPerHour, closeTo(extra * 1000 * .845, .001));
        expect(on.bdoItemAmountsPerHour[4998], off.bdoItemAmountsPerHour[4998]);
      }
    }
  });

  test('Agris tier scales only the bonus on every route and minigame mode', () {
    for (final route in data.rotations) {
      for (final mode in BairogMinigameMode.values) {
        BairogRouteProjection project(bool agris, bool completed) =>
            calculator.projectRoute(
              routeId: route.id,
              settings: BairogCalculatorSettings(
                minigameMode: mode,
                agrisEnabled: agris,
                bookOfMargahanCompleted: completed,
              ),
            );
        final off = project(false, false);
        final normal = project(true, false);
        final book = project(true, true);
        expect(normal.agrisPointsPerHour, book.agrisPointsPerHour);
        expect(normal.agrisPointsPerHour, greaterThan(0));
        for (final entry in off.bdoItemAmountsPerHour.entries) {
          expect(
            normal.bdoItemAmountsPerHour[entry.key]! - entry.value,
            closeTo(
              (book.bdoItemAmountsPerHour[entry.key]! - entry.value) * 2 / 3,
              1e-8,
            ),
            reason: 'Route ${route.id} · $mode · item ${entry.key}',
          );
        }
      }
    }
  });

  test(
    'Agris preserves old enabled settings and remembers the Book while off',
    () {
      final old = BairogCalculatorSettings.fromJson({'agrisEnabled': true});
      expect(old.bookOfMargahanCompleted, isTrue);
      final fresh = BairogCalculatorSettings.fromJson(
        {},
      ).copyWith(agrisEnabled: true);
      expect(fresh.agrisBonusPercent, 200);
      expect(fresh.hasSameValuesAs(old), isFalse);
      for (final setup in [old, fresh]) {
        final restored = BairogCalculatorSettings.fromJsonString(
          setup.copyWith(agrisEnabled: false).toJsonString(),
        );
        expect(restored.agrisEnabled, isFalse);
        expect(
          restored.copyWith(agrisEnabled: true).hasSameValuesAs(setup),
          isTrue,
        );
      }
    },
  );

  test('mastery lookup uses the exact clamped 50-point site tiers', () {
    expect(bairogMasteryBonuses, hasLength(61));
    expect(bairogMasteryTier(-2), 0);
    expect(bairogMasteryTier(49), 0);
    expect(bairogMasteryTier(50), 50);
    expect(bairogMasteryTier(2049), 2000);
    expect(bairogMasteryTier(4000), 3000);
    final mastery = bairogBonusesForMastery(2000);
    expect(mastery.commonRatePercent, 80);
    expect(mastery.commonAmountPercent, 400);
    expect(mastery.specialRatePercent, 200);
    expect(mastery.specialAmountPercent, 100);
    expect(mastery.rareRatePercent, 249.85);
    expect(mastery.rareAmountPercent, 85);
  });

  test('saved calculator setup is validated and round-trips stably', () {
    final settings = BairogCalculatorSettings.fromJson(<String, dynamic>{
      'mastery': 9000,
      'additionalDroprateBonus': -4,
      'minigameMode': 'event',
      'hedgehogTier': 4,
      'agrisEnabled': true,
      'expensesEnabled': <String, dynamic>{
        '589': true,
        '821144': 'true',
        '999': true,
      },
      'displayMode': 'energy_dump',
      'yourEnergy': -100,
      'energyRecovery': '9',
      'includeAfuaru': false,
      'includeChest': true,
      'includeChestX10': true,
      'includeFeverTime': false,
      'includeWonCrystal': false,
      'showTaxed': true,
      'marketNetRate': 2,
      'dropTaxed': <String, dynamic>{'16': false, 'bad': true},
      'hiddenDropIds': <String, dynamic>{'27': true, '28': false},
      'customGathersPerHour': <String, dynamic>{'17': '999', '39': -1},
      'customItemPrices': <String, dynamic>{'16': '123.5', '17': -1},
    });

    expect(settings.mastery, 3000);
    expect(settings.gatheringDropRatePercent, 0);
    expect(settings.yourEnergy, 0);
    expect(settings.marketNetRate, 1);
    expect(settings.enabledExpenseItemIds, {589, 821144});
    expect(settings.hiddenDropItemTypeIds, {27});
    expect(settings.customGathersPerHour, {17: 999});
    expect(settings.customItemPrices, {16: 123.5});
    expect(settings.includeEvergreenShard, isFalse);
    expect(settings.toJson()['schemaVersion'], 2);
    expect(settings.toJson()['includeEvergreenShard'], isFalse);
    expect(settings.toJson(), isNot(contains('includeWonCrystal')));
    final restored = BairogCalculatorSettings.fromJsonString(
      settings.toJsonString(),
    );
    expect(restored.toJson(), settings.toJson());
  });

  test(
    'Legacy totals and tool families survive a round trip and project the intended yield',
    () {
      final old = BairogCalculatorSettings.fromJson({
        'additionalDroprateBonus': 46.5,
      });
      expect(old.tool, GatheringTool.manual);
      expect(old.rateBeyondTool, 46.5);
      final unknown = BairogCalculatorSettings.fromJson({
        ...old.toJson(),
        'gatheringTool': 'unknown',
      });
      expect(unknown.hasSameValuesAs(old), isTrue);
      for (final tool in GatheringTool.values) {
        final setup = old.copyWith(
          tool: tool,
          gatheringDropRatePercent: tool.bonus + 4.5,
        );
        final stored = BairogCalculatorSettings.fromJson(setup.toJson());
        expect(stored.tool, tool);
        expect(stored.rateBeyondTool, 4.5);
        final reference = old.copyWith(
          gatheringDropRatePercent: tool.bonus + 4.5,
          mastery: tool.fixedChance ? 0 : old.mastery,
        );
        final expected = calculator.projectRoute(
          routeId: 17,
          settings: reference,
        );
        final actual = calculator.projectRoute(routeId: 17, settings: stored);
        expect(actual.itemTypeAmountsPerHour, expected.itemTypeAmountsPerHour);
        expect(actual.chestsPerHour, expected.chestsPerHour);
      }
    },
  );

  group(
    'Bairog route fixtures with reviewed Evergreen and energy corrections',
    () {
      const setupA = BairogCalculatorSettings();
      const setupB = BairogCalculatorSettings(
        mastery: 1500,
        gatheringDropRatePercent: 0,
        minigameMode: BairogMinigameMode.none,
        hedgehogTier: BairogHedgehogTier.tier4,
        enabledExpenseItemIds: <int>{},
        includeAfuaru: false,
        includeChest: false,
        includeFeverTime: false,
        includeEvergreenShard: false,
      );
      const setupC = BairogCalculatorSettings(
        mastery: 2500,
        gatheringDropRatePercent: 100,
        minigameMode: BairogMinigameMode.event,
        hedgehogTier: BairogHedgehogTier.tier4,
        agrisEnabled: true,
        includeChestX10: true,
      );

      test('A: 2000 mastery, 60 GDR, normal minigame', () {
        _expectRoute(
          calculator.projectRoute(routeId: 17, settings: setupA),
          <int, double>{
            7913: 20227.5,
            821351: 115.91461265408212,
            4998: 271.0236682418373,
            721002: 97.1716236569637,
            721003: 9.524478365893247,
            4999: 588.6811837352092,
            5651: 968.3388356374436,
            5960: 116.50680818167397,
            766107: 6.969598746345174,
            50810: 6.332466176846929,
            821469: 0.48247805683330985,
          },
        );
        _expectRoute(
          calculator.projectRoute(routeId: 39, settings: setupA),
          <int, double>{
            5439: 22663.5,
            821350: 108.51258331720551,
            4998: 218.2795137369808,
            721002: 180.9035146584651,
            721003: 17.447672100272747,
            4999: 211.39951488881456,
            5651: 1462.7126015412339,
            5960: 144.12774523648116,
            766107: 5.908028916329016,
            50810: 3.2807001451528452,
            821469: 0.5405829410971064,
          },
        );
      });

      test('B: 1500 mastery, T4 pet and no optional sources', () {
        _expectRoute(
          calculator.projectRoute(routeId: 17, settings: setupB),
          <int, double>{
            7913: 11504.844000000001,
            821351: 48.31496620168089,
            4998: 88.05722808143092,
            721002: 35.75438950481069,
            721003: 3.9699468410427996,
            4999: 245.37123357009722,
            5651: 401.4441216419558,
            5960: 48.300214299482555,
            766107: 2.889385764520736,
            50810: 2.625249787196917,
          },
        );
        _expectRoute(
          calculator.projectRoute(routeId: 39, settings: setupB),
          <int, double>{
            5439: 12890.3736,
            821350: 45.229688262631946,
            4998: 66.95591610663551,
            721002: 70.08328183777243,
            721003: 7.272453994548213,
            4999: 88.11451967134808,
            5651: 606.3965978951956,
            5960: 59.75102305238728,
            766107: 2.449290880076799,
            50810: 1.3600794883689105,
          },
        );
      });

      test('C: 2500 mastery, event minigame, Agris and all sources', () {
        final wolves = calculator.projectRoute(routeId: 17, settings: setupC);
        _expectRoute(wolves, <int, double>{
          7913: 46364.97329999999,
          821351: 192.95057304989533,
          4998: 464.5777388995117,
          721002: 170.94063656236307,
          721003: 15.854373461823526,
          4999: 979.9141725501789,
          5651: 1631.7079795136997,
          5960: 196.32083479597915,
          766107: 11.744184442353628,
          50810: 10.67057853149084,
          821469: 0.8130039468642519,
        });
        final behr = calculator.projectRoute(routeId: 39, settings: setupC);
        _expectRoute(behr, <int, double>{
          5439: 51948.71201999999,
          821350: 180.62921192397195,
          4998: 382.2811710209036,
          721002: 311.42679091672,
          721003: 29.043260837016994,
          4999: 351.8940072033289,
          5651: 2464.7568968964565,
          5960: 242.86374078642828,
          766107: 9.955376745398976,
          50810: 5.528172999189638,
          821469: 0.910914099604893,
        });

        expect(wolves.sourceBenchmark?.sourceSessionCount, 8);
        expect(wolves.sourceBenchmark?.sourceHours, 10);
        expect(wolves.energy.energyUsePerHour, closeTo(1515.9, 1e-10));
        expect(wolves.energy.netEnergyDrainPerHour, closeTo(1155.9, 1e-10));
        expect(wolves.energy.sessionHours, closeTo(500 / 1155.9, 1e-12));
        expect(behr.energy.energyUsePerHour, closeTo(1698.46, 1e-10));
        expect(behr.energy.netEnergyDrainPerHour, closeTo(1338.46, 1e-10));
        expect(behr.energy.sessionHours, closeTo(500 / 1338.46, 1e-12));
      });

      test('Evergreen toggle removes only Evergreen Shard value', () {
        const prices = <int, double>{
          821469: 1000000,
          752023: 2000000,
          735353: 3000000,
          735367: 4000000,
          735351: 5000000,
          735352: 6000000,
          735356: 7000000,
        };
        const includedSettings = BairogCalculatorSettings(
          enabledExpenseItemIds: <int>{},
          includeAfuaru: false,
          includeChest: false,
          includeFeverTime: false,
          showTaxed: false,
        );
        const excludedSettings = BairogCalculatorSettings(
          enabledExpenseItemIds: <int>{},
          includeAfuaru: false,
          includeChest: false,
          includeFeverTime: false,
          includeEvergreenShard: false,
          showTaxed: false,
        );
        final included = calculator.projectRoute(
          routeId: 17,
          settings: includedSettings,
          marketPricesByBdoItemId: prices,
        );
        final excluded = calculator.projectRoute(
          routeId: 17,
          settings: excludedSettings,
          marketPricesByBdoItemId: prices,
        );
        final shard = included.itemByBdoId(bairogEvergreenShardItemId)!;
        final mass = included.itemByBdoId(752023)!;

        expect(mass.itemType.globalDrop, isTrue);
        expect(mass.totalPerHour, greaterThan(0));
        expect(
          included.totalSilverPerHour - excluded.totalSilverPerHour,
          closeTo(
            shard.totalPerHour * prices[bairogEvergreenShardItemId]!,
            1e-6,
          ),
        );
      });

      test(
        'mixed primary ratios price the same split shown in projected loot',
        () {
          final hiddenNonPrimary = <int>{
            for (final itemType in data.gatheringItemTypes)
              if (!itemType.isPrimary) itemType.id,
          };
          const tshiraPrices = <int, double>{7922: 30000, 7924: 22000};
          final tshira = calculator.projectRoute(
            routeId: 48,
            settings: BairogCalculatorSettings(
              enabledExpenseItemIds: const <int>{},
              includeAfuaru: false,
              includeChest: false,
              includeFeverTime: false,
              includeEvergreenShard: false,
              showTaxed: false,
              hiddenDropItemTypeIds: hiddenNonPrimary,
            ),
            marketPricesByBdoItemId: tshiraPrices,
          );
          final expectedTshiraSilver =
              tshira.bdoItemAmountsPerHour[7922]! * tshiraPrices[7922]! +
              tshira.bdoItemAmountsPerHour[7924]! * tshiraPrices[7924]!;
          // The live BDO Workshop branch scales primary drop amount by these
          // composition shares for a one-gathering-type route. At 2,000 Mastery
          // with the normal minigame, Butchering's 3-item primary roll becomes
          // one 21.75-item stream per gather, not one full stream per meat.
          const expectedPrimaryPerHour = 749 * 3 * 5 * 1.45;
          const expectedSnakePerHour = expectedPrimaryPerHour * .6669;
          const expectedScorpionPerHour = expectedPrimaryPerHour * .3331;
          const expectedSiteSilver =
              expectedSnakePerHour * 30000 + expectedScorpionPerHour * 22000;
          const rejectedDoubleFullStreamSilver =
              expectedPrimaryPerHour * 30000 + expectedPrimaryPerHour * 22000;

          expect(tshira.effectiveGathersPerHour, 749);
          expect(
            tshira.bdoItemAmountsPerHour[7922],
            closeTo(expectedSnakePerHour, 1e-6),
          );
          expect(
            tshira.bdoItemAmountsPerHour[7924],
            closeTo(expectedScorpionPerHour, 1e-6),
          );
          expect(expectedTshiraSilver, closeTo(expectedSiteSilver, .01));
          expect(tshira.baseSilverPerHour, closeTo(expectedTshiraSilver, .01));
          expect(tshira.totalSilverPerHour, closeTo(expectedTshiraSilver, .01));
          expect(
            tshira.totalSilverPerHour,
            lessThan(rejectedDoubleFullStreamSilver),
            reason:
                'Snake and Scorpion Meat must not each receive the complete '
                'primary stream.',
          );

          final mixedRoutes = data.rotations
              .where((route) => (route.primaryItemRatios?.length ?? 0) > 1)
              .toList(growable: false);
          expect(
            mixedRoutes.map((route) => route.id),
            containsAll(<int>[35, 40, 48]),
          );
          for (final route in mixedRoutes) {
            final primaryTypes = <BairogGatheringItemType>[
              for (final itemTypeId in route.primaryItemRatios!.keys)
                data.gatheringItemTypesById[itemTypeId]!,
            ];
            final prices = <int, double>{
              for (final itemType in primaryTypes)
                itemType.item.id: itemType.vendorUnitPrice ?? 1000,
            };
            final projection = calculator.projectRoute(
              routeId: route.id,
              settings: BairogCalculatorSettings(
                enabledExpenseItemIds: const <int>{},
                includeAfuaru: false,
                includeChest: false,
                includeFeverTime: false,
                includeEvergreenShard: false,
                showTaxed: false,
                hiddenDropItemTypeIds: hiddenNonPrimary,
              ),
              marketPricesByBdoItemId: prices,
            );
            final expectedSilver = projection.items
                .where(
                  (item) => item.itemType.isPrimary && item.totalPerHour > 0,
                )
                .fold<double>(
                  0,
                  (total, item) =>
                      total +
                      item.totalPerHour *
                          (item.itemType.vendorUnitPrice ??
                              prices[item.itemType.item.id]!),
                );

            expect(
              route.primaryItemRatios!.values.fold<double>(
                0,
                (total, ratio) => total + ratio,
              ),
              closeTo(1, 1e-9),
              reason: '${route.name} primary shares must form one yield stream',
            );
            expect(
              projection.totalSilverPerHour,
              closeTo(expectedSilver, .01),
              reason: '${route.name} must not price each primary at 100%',
            );
          }
        },
      );

      test('energy estimate uses the Professional 3+ no-consumption cap', () {
        BairogRouteProjection projection(BairogMinigameMode minigameMode) =>
            calculator.projectRoute(
              routeId: 17,
              settings: BairogCalculatorSettings(
                minigameMode: minigameMode,
                enabledExpenseItemIds: const <int>{},
                customGathersPerHour: const <int, int>{17: 100},
              ),
            );

        expect(
          projection(BairogMinigameMode.none).energy.energyUsePerHour,
          closeTo(70, 1e-10),
        );
        expect(
          projection(BairogMinigameMode.normal).energy.energyUsePerHour,
          closeTo(116.5, 1e-10),
        );
        expect(
          projection(BairogMinigameMode.event).energy.energyUsePerHour,
          closeTo(163, 1e-10),
        );
      });
    },
  );
}

void _expectRoute(BairogRouteProjection projection, Map<int, double> expected) {
  for (final entry in expected.entries) {
    expect(
      projection.bdoItemAmountsPerHour[entry.key],
      closeTo(entry.value, 1e-9),
      reason: '${projection.route.name}: BDO item ${entry.key}',
    );
  }
}
