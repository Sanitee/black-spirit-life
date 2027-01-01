import 'dart:math' as math;

import 'package:bdo_craft_planner_flutter/domain/market/guide_sale.dart';
import 'package:bdo_craft_planner_flutter/domain/market/profit_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Preview ticks cover only valid prices across changing increments', () {
    const mixed = GuideSalePrices(
      base: 1000000,
      lowestBid: 990000,
      lowestAsk: 1010000,
    );
    final ticks = mixed.priceSteps;
    expect(ticks.first, 925000);
    expect(ticks.last, 1070000);
    expect(ticks.sublist(ticks.indexOf(995000), ticks.indexOf(1010000) + 1), [
      995000,
      1000000,
      1010000,
    ]);
    expect(ticks.every(mixed.withinBand), isTrue);
    expect(ticks.toSet().length, ticks.length);
    expect(
      const GuideSalePrices(base: 780000, lowestAsk: 780000).priceSteps.first,
      725000,
    );
    expect(const GuideSalePrices().priceSteps, isEmpty);
    expect(const GuideSalePrices(base: 1).priceSteps, isEmpty);
    expect(
      const GuideSalePrices(base: 47000, lowestAsk: 46909).priceSteps,
      isEmpty,
    );
    expect(
      const GuideSalePrices(base: 47000, lowestBid: 42000).priceSteps,
      isEmpty,
    );
    expect(const GuideSalePrices(base: 999999999999999).priceSteps, isEmpty);
  });
  test('Maple and Sturdy Maple get distinct floors and seller quotes', () {
    const maple = GuideSalePrices(
      base: 47100,
      lowestBid: 43600,
      lowestAsk: 47000,
    );
    expect(maple.minimum, 43600);
    expect(maple.observedMinimum, isTrue);
    expect(maple.withinBand(43500), isFalse);
    expect(maple.withinBand(43601), isFalse);
    expect(maple.withinBand(47000), isTrue);
    expect(maple.withinBand(50500), isTrue);
    expect(maple.withinBand(51000), isFalse);
    const sturdy = GuideSalePrices(base: 780000, lowestAsk: 780000);
    expect(sturdy.minimum, 725000);
    expect(sturdy.observedMinimum, isFalse);
    expect(sturdy.withinBand(726000), isFalse);
    final saved = GuideSalePrices.fromJson(sturdy.toJson());
    expect(saved.minimum, 725000);
    expect(saved.lowestAsk, 780000);
    expect(saved.lowestBid, isNull);
  });

  test('Empty and inconsistent snapshots do not invent a minimum', () {
    expect(GuideSalePrices.fromJson(null).minimum, isNull);
    expect(
      GuideSalePrices.fromJson({'base': -1, 'ask': '50', 'bid': 0}).toJson(),
      isEmpty,
    );
    expect(
      const GuideSalePrices(base: 47100, lowestBid: 43000).minimum,
      isNull,
    );
    expect(
      const GuideSalePrices(base: 47100, lowestAsk: 43000).minimum,
      isNull,
    );
    expect(const GuideSalePrices(base: 2930).minimum, 2710);
    expect(const GuideSalePrices(base: 387).minimum, 357);
    expect(const GuideSalePrices(base: 1).minimum, 1);
  });

  const step = ProfitGuideStep('Maple Plywood', 'Chopping', 7601, 19003, 0, {
    'Maple Plank': 76010,
  });
  ProfitGuidePlan route(
    int sold,
    int net,
    int cost, {
    ProfitGuideHolding? holding,
    List<ProfitGuideGather> gathers = const [],
    bool direct = false,
  }) => ProfitGuidePlan(
    name: step.name,
    sold: sold,
    net: net,
    gross: 831646800,
    cost: cost,
    minBid: 43600,
    buys: const [],
    gathers: gathers,
    steps: direct ? const [] : const [step],
    surplus: const {'Maple Plywood': 1},
    holding: holding,
  );
  test(
    'Reprice only the sold units with one tax rounding and preserve the original fill',
    () {
      final maple = route(19002, 710850102, 315802310);
      final original = maple.toJson();
      for (final entry in {
        43600: 392347124,
        44000: 398843908,
        47000: 447569786,
      }.entries) {
        expect(
          estimateGuideSale(
            unit: entry.key,
            rate: 85475,
            quantity: 19002,
            plan: maple,
          ),
          (total: entry.value, extra: null),
        );
      }
      expect(
        estimateGuideSale(
          unit: 43600,
          rate: 85475,
          quantity: 19003,
          plan: maple,
        ),
        isNull,
      );
      expect(maple.toJson(), original);
      expect(maple.profit, 395047792);
    },
  );

  test(
    'Preserve leftover sales, opportunity cost and negative differences',
    () {
      final plan = route(
        2,
        200,
        16,
        holding: const ProfitGuideHolding('A', 10, 6, 299, 4, 300, 256, 75),
      );
      expect(
        estimateGuideSale(unit: 100, rate: 85475, quantity: 2, plan: plan),
        (total: 410, extra: 111),
      );
      expect(
        estimateGuideSale(unit: 10, rate: 85475, quantity: 2, plan: plan),
        (total: 257, extra: -42),
      );
      final gathered = route(
        8,
        400,
        280,
        gathers: const [
          ProfitGuideGather(
            'Test',
            10,
            null,
            partialSale: 68,
            partialQuantity: 1,
          ),
        ],
      );
      expect(
        estimateGuideSale(unit: 40, rate: 85475, quantity: 8, plan: gathered),
        (total: -75, extra: null),
      );
    },
  );
  test(
    'EU 29 Dec · first profit is a price tick, highest bids are one level',
    () {
      final potion = route(374, 1253131880, 1135155000);
      const prices = GuideSalePrices(base: 3650000);
      expect(prices.minimum, 3380000);
      expect(prices.firstProfitFor(potion, 85475), 3560000);
      int profit(int unit) => estimateGuideSale(
        unit: unit,
        rate: 85475,
        quantity: 374,
        plan: potion,
      )!.total;
      expect(profit(3550000), -303425);
      expect(profit(3560000), 2893340);
      // Split the top price and scramble the rows to exercise aggregation.
      final bids = [
        [3470000, 100],
        [3920000, 370],
        [3460000, 87],
        [3430000, 101],
        [3920000, 4],
        [3560000, 79],
        [3440000, 100],
      ];
      final risk = GuideBuyerRisk.replay(bids, potion.sold)!;
      expect(bids.first.first, 3470000);
      expect(risk.highest, 3920000);
      expect(risk.gross, 1300700000);
      expect(risk.afterTax(potion, 85475), -23381675);
      final saved = GuideBuyerRisk.fromJson(risk.toJson(), potion.sold);
      expect(saved!.afterTax(potion, 85475), -23381675);
    },
  );

  test(
    'No invented profit on partial orders, unpriced gathers or holdings',
    () {
      final p = route(5, 500, 200);
      final risk = GuideBuyerRisk.replay([
        [100, 6],
        [90, 4],
      ], 5)!;
      expect(risk.covered, 4);
      expect(risk.afterTax(p, 100000), isNull);
      expect(
        GuideBuyerRisk.replay([
          [100, 7],
        ], 5)!.covered,
        0,
      );
      expect(GuideBuyerRisk.replay([], 5), isNull);
      expect(
        GuideBuyerRisk.replay([
          [100, 4],
          [],
        ], 5),
        isNull,
      );
      expect(GuideBuyerRisk.fromJson(null, 5), isNull);
      expect(GuideBuyerRisk.fromJson([100, 6, 480], 5), isNull);
      expect(GuideBuyerRisk.fromJson([100, 5, 500], 5), isNull);
      const prices = GuideSalePrices(base: 100);
      expect(
        prices.firstProfitFor(route(5, 500, 200, direct: true), 100000),
        isNull,
      );
      expect(
        prices.firstProfitFor(
          route(
            5,
            500,
            200,
            gathers: const [ProfitGuideGather('Test', 1, null)],
          ),
          100000,
        ),
        isNull,
      );
      expect(
        prices.firstProfitFor(
          route(
            5,
            500,
            200,
            gathers: const [ProfitGuideGather('Test', 1, 280)],
          ),
          100000,
        ),
        97,
      );
      expect(
        prices.firstProfitFor(
          route(
            5,
            500,
            200,
            holding: const ProfitGuideHolding('A', 1, 1, 100, 0, 0, 0, 0),
          ),
          100000,
        ),
        isNull,
      );
      expect(prices.firstProfitFor(p, 0), isNull);
      expect(prices.firstProfitFor(route(5, 500, 600), 100000), isNull);
      expect(const GuideSalePrices().firstProfitFor(p, 100000), isNull);
      expect(
        const GuideSalePrices(base: 1000000000).firstProfitFor(
          route(100000000, 100000000000000000, 99999999999999999),
          100000,
        ),
        1000000000,
      );
    },
  );

  test(
    '2,185 thresholds match a whole-silver scan across price and tax bands',
    () {
      final rand = math.Random(1231);
      var tested = 0;
      for (final base in [
        1,
        13,
        49,
        499,
        500,
        984,
        1000,
        1920,
        4999,
        5000,
        5140,
        10000,
        50001,
        97000,
        100000,
        500000,
        991000,
        1000000,
        3550000,
        4890000,
        5000000,
        10000000,
        178000000,
      ]) {
        final prices = GuideSalePrices(base: base);
        final min = prices.minimum!;
        final step = math
            .pow(10, math.max(0, min.toString().length - 3))
            .toInt();
        for (var k = 0; k < 95; k++) {
          final qty = 1 + rand.nextInt(3000);
          final rate = [65000, 84500, 85475, 100000][k % 4];
          final cost =
              (base * qty * rate * (.80 + .42 * rand.nextDouble()) / 1e5)
                  .round();
          int? first;
          for (var unit = min; unit <= base * 43 ~/ 40; unit += step) {
            if (prices.withinBand(unit) && unit * qty * rate ~/ 100000 > cost) {
              first = unit;
              break;
            }
          }
          expect(
            prices.firstProfitFor(route(qty, 0, cost), rate),
            first,
            reason: 'base $base, rate $rate, amount $qty, cost $cost',
          );
          tested++;
        }
      }
      expect(tested, 2185);
    },
  );

  test('Direct and unbid holdings show net proceeds only', () {
    final direct = route(4, 99, 0, direct: true);
    expect(
      estimateGuideSale(unit: 25, rate: 85475, quantity: 4, plan: direct),
      (total: 85, extra: null),
    );
    expect(estimateGuideSale(unit: 725000, rate: 85475, quantity: 1000), (
      total: 619693750,
      extra: null,
    ));
    expect(estimateGuideSale(unit: 1, rate: 100000, quantity: 0), isNull);
    expect(estimateGuideSale(unit: 0, rate: 85475, quantity: 1), isNull);
    expect(estimateGuideSale(unit: 1, rate: 100001, quantity: 1), isNull);
    expect(
      estimateGuideSale(unit: 999999999999999, rate: 85475, quantity: 999999),
      isNull,
    );
  });
}
