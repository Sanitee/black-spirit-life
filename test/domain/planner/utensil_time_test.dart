import 'package:bdo_craft_planner_flutter/domain/planner/utensil_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('alchemy uses actions, not the forecast number of products', () {
    expect(
      estimateUtensilTime(crafts: 120, secondsPerAction: 1.25),
      const Duration(minutes: 2, seconds: 30),
    );
  });

  test('mass cooking consumes ten crafts only while ten are available', () {
    expect(expectedCookingActions(9, 3000), 9);
    expect(expectedCookingActions(10, 2000), 1);
    expect(expectedCookingActions(12797, 2000), 1279 + 7);
    expect(expectedCookingActions(10, 0), 10);
    // For exactly ten crafts, either one action or ten individual actions.
    expect(expectedCookingActions(10, 1000), closeTo(10 - 9 * .3399, 1e-10));
    expect(expectedCookingActions(10, 1900), closeTo(10 - 9 * .9044, 1e-10));
    expect(expectedCookingActions(10, 1950), closeTo(10 - 9 * .995, 1e-10));
    expect(
      estimateUtensilTime(
        crafts: 11394,
        secondsPerAction: 1.2,
        cookingMastery: 1894,
      ),
      const Duration(minutes: 25, seconds: 8),
    );
  });

  test('large batches have bounded work and unset times give no forecast', () {
    expect(
      expectedCookingActions(1000000000, 1000),
      closeTo(1000000000 / (1 + 9 * .3399), 9),
    );
    for (final time in [0.0, -1.0, double.infinity, double.nan, 1e300]) {
      expect(estimateUtensilTime(crafts: 10, secondsPerAction: time), isNull);
    }
    expect(estimateUtensilTime(crafts: 0, secondsPerAction: 1), isNull);
  });
}
