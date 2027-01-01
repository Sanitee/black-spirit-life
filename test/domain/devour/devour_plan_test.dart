import 'dart:math';

import 'package:bdo_craft_planner_flutter/domain/devour/devour_plan.dart';
import 'package:bdo_craft_planner_flutter/domain/opportunities/opportunity_market_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _normal = '65319';
const _essence = '65323';
const _faint = '767102';
const _refined = '767337';
const _refinedPiece = '767338';
const _dim = '760738';
const _resplendent = '767346';
const _resplendentPiece = '767347';
final _now = DateTime.utc(2026, 12, 21);
const _age = Duration(minutes: 5);

OpportunityMarketItem _book(String id, List<int> prices) =>
    OpportunityMarketItem(
      itemId: id,
      bookFetchedAt: _now,
      asks: [
        for (final p in prices) OpportunityMarketLevel(price: p, quantity: 1),
      ],
      bids: const [],
    );

DevourPlan _plan(
  int start,
  int target, {
  Map<String, List<int>> prices = const {},
  Map<String, int> owned = const {},
  Map<String, OpportunityMarketItem> overrides = const {},
}) => planDevour(
  start: start,
  target: target,
  now: _now,
  maxAge: _age,
  owned: owned,
  items: {
    for (final id in devourItemNames.keys)
      id: _book(id, prices[id] ?? const []),
    ...overrides,
  },
);

void main() {
  test(
    'fetch only marketable Origins and pieces within the two stack ranges',
    () {
      expect(devourMarketIds(100, 300), {
        _normal,
        _essence,
        _faint,
        _refined,
        _refinedPiece,
      });
      expect(devourMarketIds(300, 350), {_resplendent, _resplendentPiece});
      expect(
        devourMarketIds(299, 301),
        {...devourItemNames.keys}..remove(_dim),
      );
      expect(devourMarketIds(100, 100), isEmpty);
      expect(_plan(350, 350).reached, isTrue);
      expect(() => _plan(99, 100), throwsRangeError);
      expect(() => _plan(200, 150), throwsRangeError);
      expect(() => _plan(100, 351), throwsRangeError);
    },
  );

  test('Devour thresholds, March correction and upper limits', () {
    List<int> gains(int stack) => [
      for (final id in [_normal, _faint, _refined, _dim, _resplendent])
        devourGain(id, stack),
    ];
    expect(gains(99), [0, 0, 0, 0, 0]);
    expect(gains(100), [26, 13, 52, 6, 0]);
    expect(gains(105), [25, 12, 50, 5, 0]);
    expect(gains(147), [16, 7, 32, 3, 0]);
    expect(gains(206), [10, 4, 20, 2, 0]);
    expect(gains(236), [7, 3, 14, 1, 0]);
    expect(gains(290), [5, 2, 10, 1, 0]);
    expect(gains(291), [5, 2, 9, 1, 0]);
    expect(gains(292), [4, 2, 8, 1, 0]);
    expect(gains(298), [2, 2, 2, 1, 0]);
    expect(gains(299), [1, 1, 1, 1, 0]);
    expect(gains(300), [0, 0, 0, 0, 1]);
    expect(gains(349), [0, 0, 0, 0, 1]);
    expect(gains(350), [0, 0, 0, 0, 0]);
    for (var stack = 100; stack < 300; stack++) {
      expect(devourGain(_essence, stack), 0);
      for (final gain in gains(stack).take(4)) {
        expect(gain, inInclusiveRange(1, 300 - stack));
      }
    }
  });

  test('same Origins need different orders to reach +157 or +159 exactly', () {
    const prices = {
      _faint: [7],
      _refined: [22],
    };
    final a = _plan(100, 157, prices: prices);
    final b = _plan(100, 159, prices: prices);
    expect(a.steps.map((s) => s.itemId), [_faint, _refined]);
    expect(b.steps.map((s) => s.itemId), [_refined, _faint]);
    expect(a.end, 157);
    expect(b.end, 159);
    expect(a.totalSilver, 29);
    expect(b.totalSilver, 29);
  });

  test('prefer silver, then smaller overshoot, then fewer Devours', () {
    final cheap = _plan(
      100,
      113,
      prices: {
        _faint: [6],
        _normal: [5],
      },
    );
    expect(cheap.end, 126);
    expect(cheap.totalSilver, 5);
    final few = _plan(298, 300, owned: {_faint: 1, _dim: 2});
    expect(few.steps.single.itemId, _faint);
    expect(few.supplies.single.ownedUsed, 1);
    expect(few.totalSilver, 0);
  });

  test('whole, heated and owned can combine without reusing offers', () {
    final plan = _plan(
      300,
      305,
      prices: {
        _resplendent: [200, 102, 80],
        _resplendentPiece: [31, 26, 26, 24, 24, 25, 24, 24, 100],
      },
      owned: {_resplendent: 1, _resplendentPiece: 3},
    );
    expect(plan.end, 305);
    expect(plan.steps.where((s) => s.heated), hasLength(2));
    final whole = plan.supplies.singleWhere((s) => s.itemId == _resplendent);
    final pieces = plan.supplies.singleWhere(
      (s) => s.itemId == _resplendentPiece,
    );
    expect(
      (whole.ownedUsed, whole.toBuy, whole.totalSilver, whole.maxUnitPrice),
      (1, 2, 182, 102),
    );
    expect(
      (pieces.ownedUsed, pieces.toBuy, pieces.totalSilver, pieces.maxUnitPrice),
      (3, 5, 121, 25),
    );
    expect(plan.totalSilver, 303);
  });

  test(
    'partial heat, Dim offers and event-specific pieces cannot fill a gap',
    () {
      final plan = _plan(
        299,
        300,
        prices: {
          _essence: [1, 1, 1],
          _refinedPiece: [1, 1, 1],
          _dim: [1],
          _resplendentPiece: [1, 1, 1, 1],
        },
        owned: {'768408': 40, '768409': 10},
      );
      expect(plan.reached, isFalse);
      expect(plan.end, 299);
      expect(plan.supplies, isEmpty);
      expect(plan.unknownIds, isEmpty);
    },
  );

  test(
    'no preorder or stale base quote supplies stock, known empty differs from unknown',
    () {
      final plan = _plan(
        291,
        300,
        overrides: {
          _normal: OpportunityMarketItem(
            itemId: _normal,
            stock: 50,
            basePrice: 1,
            quoteFetchedAt: _now,
          ),
          _faint: OpportunityMarketItem(
            itemId: _faint,
            asks: const [],
            bids: const [OpportunityMarketLevel(price: 2, quantity: 8)],
            bookFetchedAt: _now,
          ),
          _refined: OpportunityMarketItem(
            itemId: _refined,
            asks: const [OpportunityMarketLevel(price: 1, quantity: 50)],
            bids: const [],
            bookFetchedAt: _now.subtract(const Duration(minutes: 6)),
          ),
          _essence: _book(_refinedPiece, [1, 1, 1, 1]),
          _refinedPiece: _book(_refinedPiece, [0, 0, 0, 0]),
        },
        owned: {_dim: 1},
      );
      expect(plan.unknownIds, {_normal, _refined, _essence, _refinedPiece});
      expect(plan.end, 292);
      expect(plan.totalSilver, 0);
      expect(plan.reached, isFalse);
    },
  );

  test('crossing +300 consumes disjoint stock and reports exact shortfall', () {
    final plan = _plan(
      291,
      305,
      prices: {
        _resplendentPiece: [5, 9, 5, 5, 5, 9],
        _refinedPiece: [1],
      },
      owned: {_refinedPiece: 3, _resplendent: 1},
    );
    expect(plan.steps.map((s) => s.after), [300, 301, 302]);
    expect(plan.steps.map((s) => s.heated), [true, false, true]);
    expect(plan.reached, isFalse);
    expect(plan.totalSilver, 21);
  });

  test('large books use multiple levels without expanding huge quantities', () {
    final plan = _plan(
      100,
      350,
      overrides: {
        for (final id in [_normal, _faint, _refined, _resplendent])
          id: OpportunityMarketItem(
            itemId: id,
            bookFetchedAt: _now,
            bids: const [],
            asks: const [
              OpportunityMarketLevel(price: 5000000000, quantity: 1000000000),
              OpportunityMarketLevel(price: 4000000000, quantity: 3),
            ],
          ),
      },
    );
    final order = plan.supplies.singleWhere((s) => s.itemId == _resplendent);
    expect(plan.end, 350);
    expect(order.toBuy, 50);
    expect(order.totalSilver, 247000000000);
    expect(order.maxUnitPrice, 5000000000);
  });

  test('finite books agree with exhaustive whole, piece and order search', () {
    final random = Random(937018);
    for (var i = 0; i < 350; i++) {
      final start = [
        100,
        105,
        127,
        150,
        192,
        214,
        254,
        283,
        290,
        295,
        299,
        300,
        340,
        349,
      ][i % 14];
      final target = min(350, start + 1 + random.nextInt(105));
      final prices = <String, List<int>>{};
      final owned = <String, int>{};
      for (var n = 0; n < 6; n++) {
        final id = devourItemNames.keys.elementAt(random.nextInt(8));
        final size = devourEssenceIds.containsValue(id) ? 4 : 1;
        for (var piece = 0; piece < size; piece++) {
          if (id == _dim || random.nextInt(4) == 0) {
            owned[id] = (owned[id] ?? 0) + 1;
          } else {
            (prices[id] ??= []).add(1 + random.nextInt(8));
          }
        }
      }
      final plan = _plan(start, target, prices: prices, owned: owned);
      final optimum = _bruteForce(start, target, prices, owned);
      expect(
        (plan.end, plan.totalSilver, plan.steps.length),
        optimum,
        reason: '$start to $target, $prices, $owned',
      );
      var stack = start;
      final consumed = <String, int>{};
      for (final step in plan.steps) {
        expect(step.before, stack);
        final id = step.heated ? devourEssenceIds[step.itemId]! : step.itemId;
        consumed[id] = (consumed[id] ?? 0) + (step.heated ? 4 : 1);
        stack += devourGain(step.itemId, stack);
        expect(step.after, stack);
      }
      expect(stack, plan.end);
      for (final row in plan.supplies) {
        final id = row.itemId;
        expect(row.toBuy + row.ownedUsed, consumed.remove(id));
        expect(row.ownedUsed, lessThanOrEqualTo(owned[id] ?? 0));
        final offers = [...?prices[id]]..sort();
        expect(row.toBuy, lessThanOrEqualTo(offers.length));
        expect(
          row.totalSilver,
          offers.take(row.toBuy).fold<int>(0, (sum, p) => sum + p),
        );
      }
      expect(consumed, isEmpty);
    }
  });
}

// Independent oracle. Enumerate every usable item, sourcing choice and order,
// including using a whole instead of heating on any given step.
(int, int, int) _bruteForce(
  int start,
  int target,
  Map<String, List<int>> prices,
  Map<String, int> owned,
) {
  final supplies = {
    for (final id in devourItemNames.keys)
      id: [...List.filled(owned[id] ?? 0, 0), ...?prices[id]]..sort(),
  };
  final used = <String, int>{};
  var best = (start, 0, 0);
  void visit(int stack, int cost, int uses) {
    final (end, silver, count) = best;
    if (min(stack, target) > min(end, target) ||
        min(stack, target) == min(end, target) &&
            (cost < silver ||
                cost == silver &&
                    (stack < end || stack == end && uses < count))) {
      best = (stack, cost, uses);
    }
    if (stack >= target) return;
    for (final id in [_dim, _faint, _normal, _refined, _resplendent]) {
      final gain = devourGain(id, stack);
      if (gain == 0) continue;
      for (final source in [id, ?devourEssenceIds[id]]) {
        final n = source == id ? 1 : 4;
        final offset = used[source] ?? 0;
        final remaining = supplies[source]!;
        if (offset + n > remaining.length) continue;
        final pay = remaining
            .sublist(offset, offset + n)
            .reduce((a, b) => a + b);
        used[source] = offset + n;
        visit(stack + gain, cost + pay, uses + 1);
        used[source] = offset;
      }
    }
  }

  visit(start, 0, 0);
  return best;
}
