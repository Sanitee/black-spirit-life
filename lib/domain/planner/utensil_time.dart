import 'mastery_yields.dart';

// Mass cooking chance in percentage points at 50 mastery intervals.
// https://garmoth.com/mastery-brackets/cooking
// https://www.blackdesertfoundry.com/life-skill-mastery/
// dart format off
const _massCookingChance = <double>[
  0, 10.89, 11.76, 12.67, 13.62, 14.59, 15.60, 16.65, 17.72, 18.84,
  19.98, 21.16, 22.37, 23.62, 24.90, 26.21, 27.56, 28.94, 30.58, 32.26,
  33.99, 35.76, 37.58, 39.44, 41.34, 44.22, 47.20, 50.27, 53.44, 56.70,
  60.06, 63.52, 67.08, 70.73, 74.48, 78.32, 82.26, 86.30, 90.44, 99.50,
  100, 100, 100, 100, 100, 100, 100, 100, 100, 100,
  100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100,
];
// dart format on

/// One action consumes either one or ten recipes. With fewer than ten
/// remaining the cook must finish with single actions.
double expectedCookingActions(int crafts, int mastery) {
  final p = masteryTableChance(_massCookingChance, mastery.toDouble());
  if (crafts < 10 || p == 0) return crafts.toDouble();
  if (p == 1) return (crafts ~/ 10 + crafts % 10).toDouble();

  // Only the last ten expectations are needed. Bound the work for extreme
  // inputs by costing the earlier whole groups at their long-run rate.
  final remainder = crafts > 10000 ? 10000 + crafts % 10 : crafts;
  final actions = List<double>.generate(10, (i) => i.toDouble());
  for (var n = 10; n <= remainder; n++) {
    actions[n % 10] = 1 + (1 - p) * actions[(n - 1) % 10] + p * actions[n % 10];
  }
  return (crafts - remainder) / (1 + 9 * p) + actions[remainder % 10];
}

/// The input is the time displayed at the utensil for one action.
/// A null mastery means residence alchemy, which uses single actions.
Duration? estimateUtensilTime({
  required int crafts,
  required double secondsPerAction,
  int? cookingMastery,
}) {
  if (crafts <= 0 || !secondsPerAction.isFinite || secondsPerAction <= 0) {
    return null;
  }
  final actions = cookingMastery == null
      ? crafts.toDouble()
      : expectedCookingActions(crafts, cookingMastery);
  final seconds = actions * secondsPerAction;
  // Duration stores signed 64-bit microseconds.
  const maximumSeconds = 0x7fffffffffffffff ~/ Duration.microsecondsPerSecond;
  if (!seconds.isFinite || seconds > maximumSeconds) return null;
  return Duration(seconds: seconds.round().clamp(1, maximumSeconds));
}
