import 'market_batch.dart' show marketNetSilver;
import 'profit_guide.dart' show ProfitGuidePlan;

/// Listing estimates for the selected product, frozen with its quote.
/// The snapshot omits empty levels and absolute item limits. Neither the
/// cheapest seller nor the last buyer in a fill is the minimum listing price.
final class GuideSalePrices {
  const GuideSalePrices({this.base, this.lowestAsk, this.lowestBid});
  factory GuideSalePrices.fromJson(Object? raw) => raw is Map
      ? GuideSalePrices(
          base: _price(raw['base']),
          lowestAsk: _price(raw['ask']),
          lowestBid: _price(raw['bid']),
        )
      : const GuideSalePrices();
  final int? base, lowestAsk, lowestBid;

  // Standard ±7.5% band (Pearl Abyss, 21 Aug 2019). Truncate fractional
  // silver first, then round inwards on the tick at each endpoint. The
  // increments are inferred from EU/NA listings, not a fixed % of the base.
  static int _tick(int price) {
    var unit = 1;
    while (price >= unit * 1000) {
      unit *= 10;
    }
    return price >= unit * 500 ? unit * 5 : unit;
  }

  static int? _price(Object? n) =>
      n is int && n > 0 && n <= 999999999999999 ? n : null;

  int? get minimum {
    final value = _price(base);
    if (value == null) return null;
    final limit = value * 37 ~/ 40;
    final step = _tick(limit);
    final price = limit < 1 ? 1 : (limit + step - 1) ~/ step * step;
    // Inconsistent snapshots and nonstandard markets get no false floor.
    if (price > value ||
        (lowestAsk ?? price) < price ||
        (lowestBid ?? price) < price) {
      return null;
    }
    return price;
  }

  bool get observedMinimum =>
      minimum != null && (minimum == lowestAsk || minimum == lowestBid);

  /// Consecutive valid prices for the preview control. The market changes
  /// increment at price boundaries, so each position is a *price index*.
  /// Never approximate an unsupported book by drawing a continuous slider.
  List<int> get priceSteps {
    final low = minimum;
    if (low == null) return const [];
    final high = base! * 43 ~/ 40;
    if (high > 999999999999999) return const [];
    final levels = <int>[];
    for (var price = low; price <= high; price += _tick(price)) {
      levels.add(price);
    }
    if (levels.length < 2 ||
        (lowestAsk != null && !levels.contains(lowestAsk)) ||
        (lowestBid != null && !levels.contains(lowestBid))) {
      return const [];
    }
    return levels;
  }

  bool withinBand(int unit) {
    final value = _price(base);
    final low = minimum;
    if (value == null || low == null) return true;
    return unit >= low && unit <= value * 43 ~/ 40 && unit % _tick(unit) == 0;
  }

  /// Lowest valid listing that leaves at least one silver after tax. The
  /// market minimum and the break-even price are different quantities.
  /// Don't call proceeds on an existing holding or unpriced labour profit.
  int? firstProfitFor(ProfitGuidePlan plan, int rate) {
    final low = minimum;
    if (low == null ||
        plan.direct ||
        plan.holding != null ||
        plan.gatherValue == null ||
        plan.sold <= 0 ||
        rate <= 0 ||
        rate > 100000) {
      return null;
    }
    // Invert the integer rounding in marketNetSilver. A full-size order can
    // overflow a native int before division even when the answer is small.
    final required =
        BigInt.from(plan.cost) + BigInt.from(plan.gatherValue!) + BigInt.one;
    final divisor = BigInt.from(rate) * BigInt.from(plan.sold);
    final unit =
        (required * BigInt.from(100000) + divisor - BigInt.one) ~/ divisor;
    if (unit > BigInt.from(base! * 43 ~/ 40)) return null;
    final start = unit.toInt().clamp(low, base! * 43 ~/ 40);
    final tick = _tick(start);
    final price = (start + tick - 1) ~/ tick * tick;
    if (!withinBand(price)) return null;
    final estimate = estimateGuideSale(
      unit: price,
      rate: rate,
      quantity: plan.sold,
      plan: plan,
    );
    return estimate != null && estimate.total > 0 ? price : null;
  }

  Map<String, int> toJson() => {
    'base': ?base,
    'ask': ?lowestAsk,
    'bid': ?lowestBid,
  };
}

/// Replay the original quantity after removing *every* order at the highest
/// price. An incomplete fill reports coverage only, never extrapolated profit.
/// Store just the result with a pinned plan, not the entire market book.
final class GuideBuyerRisk {
  const GuideBuyerRisk._(this.highest, this.covered, this.gross);
  final int highest, covered, gross;

  static GuideBuyerRisk? replay(List<List<int>> bids, int quantity) {
    if (quantity <= 0 || bids.isEmpty) return null;
    if (bids.any((b) => b.length != 2 || b.first <= 0 || b.last <= 0)) {
      return null;
    }
    // The production reader already supplies descending bids.
    var sorted = bids;
    for (var i = 1; i < bids.length; i++) {
      if (bids[i - 1].first < bids[i].first) {
        sorted = [...bids]..sort((a, b) => b.first.compareTo(a.first));
        break;
      }
    }
    final high = sorted.first.first;
    var left = quantity, total = 0;
    for (final row in sorted) {
      if (row.first == high) continue;
      final take = row.last.clamp(0, left);
      if (row.first > ((1 << 60) - total) ~/ take) return null;
      total += take * row.first;
      left -= take;
      if (left == 0) break;
    }
    return GuideBuyerRisk._(high, quantity - left, total);
  }

  int? afterTax(ProfitGuidePlan plan, int rate) {
    if (covered != plan.sold || rate <= 0 || rate > 100000) return null;
    final net = marketNetSilver(gross, rate);
    return plan.direct
        ? net
        : plan.gainOverOrders +
              (net - plan.net) +
              (plan.holding?.baseline ?? 0);
  }

  List<int> toJson() => [highest, covered, gross];
  static GuideBuyerRisk? fromJson(Object? value, int quantity) =>
      switch (value) {
        [final int high, final int filled, final int total]
            when high > 0 &&
                filled >= 0 &&
                filled <= quantity &&
                total >= filled &&
                total <= 1 << 60 &&
                (filled == 0 ? total == 0 : total ~/ filled < high) =>
          GuideBuyerRisk._(high, filled, total),
        _ => null,
      };
}

/// A hypothetical sale at one unit price. Keep the route's buyer-backed
/// quantity, taxes, costs, partial gathering values and leftover sales intact.
/// A standalone holding without a buyer quote can only show proceeds.
({int total, int? extra})? estimateGuideSale({
  required int unit,
  required int rate,
  required int quantity,
  ProfitGuidePlan? plan,
}) {
  if (quantity <= 0 ||
      (plan != null && quantity != plan.sold) ||
      rate <= 0 ||
      rate > 100000 ||
      unit <= 0 ||
      unit > (1 << 60) ~/ quantity) {
    return null;
  }
  final net = marketNetSilver(unit * quantity, rate);
  if (plan == null || plan.direct) return (total: net, extra: null);
  final gain = plan.gainOverOrders + (net - plan.net);
  final baseline = plan.holding?.baseline ?? 0;
  return (total: gain + baseline, extra: baseline > 0 ? gain : null);
}
