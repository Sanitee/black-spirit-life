import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import '../../data/market/market_activity_archive.dart';
import '../../data/market/shared_market_repository.dart';

// Pass only the readings to the worker. A long history can take several
// frames to encode while the user is browsing their picks.
Future<String> _encodeHistory(
  Map<String, Map<String, Map<String, num>>> days,
) => Isolate.run(() => jsonEncode(days));

/// Sparse UTC days. Missing observations stay unknown, including gaps in sales.
class MarketHistory {
  MarketHistory(this.file);
  final File? file;
  final _days = <String, Map<String, Map<String, num>>>{};
  Future<void> _writes = Future.value();
  bool _dirty = false;
  static int day(DateTime value) =>
      value.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  Future<void> load() async {
    if (file == null || !await file!.exists()) return;
    try {
      final raw = jsonDecode(await file!.readAsString()) as Map;
      final cutoff = day(DateTime.now()) - 90;
      for (final entry in raw.entries) {
        final days = <String, Map<String, num>>{};
        for (final e in (entry.value as Map).entries) {
          if ((int.tryParse(e.key as String) ?? 0) < cutoff) continue;
          days[e.key as String] = Map<String, num>.from(e.value as Map);
        }
        if (days.isNotEmpty) _days[entry.key as String] = days;
      }
    } on FormatException {
      return;
    } on FileSystemException {
      return;
    } on TypeError {
      return;
    }
  }

  // Use the same dated numeric records as the rest of the local history. This
  // namespace cannot collide with a market item. Only the last check per region
  // is retained, including across midnight and when the inventory changes.
  Map<String, num>? pickCheck(String region, String signature, DateTime now) {
    final record = _days['picks-v1/$region']?.values.lastOrNull;
    if (record == null ||
        record[signature] != 1 ||
        (record['expiresAt'] ?? 0) <= now.millisecondsSinceEpoch) {
      return null;
    }
    return record;
  }

  void rememberPickCheck(
    String region,
    String signature,
    DateTime now,
    DateTime expires,
    bool more,
    Map<SharedMarketKey, DateTime> books, {
    bool partial = false,
  }) {
    _days['picks-v1/$region'] = {
      day(now).toString(): {
        signature: 1,
        'expiresAt': expires.millisecondsSinceEpoch,
        'more': more ? 1 : 0,
        'partial': partial ? 1 : 0,
        for (final e in books.entries)
          'book/${e.key}': e.value.millisecondsSinceEpoch,
      },
    };
    _dirty = true;
  }

  void observe(SharedMarketKey key, OpportunityMarketItem item) {
    void add(DateTime? at, String field, num? value) {
      if (at == null || value == null || day(at) < day(DateTime.now()) - 90) {
        return;
      }
      final days = _days.putIfAbsent(key.toString(), () => {});
      final sample = days.putIfAbsent(day(at).toString(), () => {});
      final stamp = at.millisecondsSinceEpoch;
      if (stamp < (sample['${field}At'] ?? 0) ||
          (sample[field] == value && sample['${field}At'] == stamp)) {
        return;
      }
      sample[field] = value;
      sample['${field}At'] = stamp;
      _dirty = true;
    }

    add(item.quoteFetchedAt, 'price', item.basePrice);
    add(item.quoteFetchedAt, 'total', item.totalTrades);
    if (item.aggregateStock == null) {
      add(item.quoteFetchedAt, 'stock', item.stock);
    }
    if (item.asks != null) {
      add(
        item.bookFetchedAt,
        'stock',
        item.asks!.fold<int>(0, (sum, level) => sum + level.quantity),
      );
    }
    add(item.bookFetchedAt, 'orders', item.preorderCount);
  }

  bool hasDailyPrices(SharedMarketKey key, DateTime now) =>
      _days[key.toString()]?[day(now).toString()]?['historyChecked'] == 1;

  bool hasActivityArchive(SharedMarketKey key, DateTime now) =>
      _days[key.toString()]?[day(now).toString()]?['archiveChecked'] == 1;

  bool archivePricesChecked(SharedMarketKey key, DateTime now) =>
      _days[key.toString()]?[day(now).toString()]?['archivePricesChecked'] == 1;

  bool needsPriceBackfill(SharedMarketKey key, int period, DateTime now) =>
      (window(key, period, now)['price'] as List)
          .take(period)
          .whereType<num>()
          .length <
      period;

  void importActivity(
    SharedMarketKey key,
    List<MarketActivitySample> samples,
    DateTime now,
  ) {
    final today = day(now);
    final days = _days.putIfAbsent(key.toString(), () => {});
    var observed = false;
    for (final sample in samples) {
      final date = day(sample.at);
      if (date < today - 90 || sample.at.isAfter(now)) continue;
      final row = days.putIfAbsent(date.toString(), () => {});
      final stamp = sample.at.millisecondsSinceEpoch;
      for (final (field, value) in [
        ('archivePrice', sample.price),
        ('archiveStock', sample.stock),
        ('archiveTotal', sample.total),
      ]) {
        if (value == null || stamp < (row['${field}At'] ?? 0)) continue;
        row[field] = value;
        row['${field}At'] = stamp;
        observed = true;
      }
    }
    if (observed) {
      final checked = days[today.toString()] ??= {};
      checked['archiveChecked'] = 1;
      checked['archivePricesChecked'] = 1;
      _dirty = true;
    }
  }

  void importDailyPrices(SharedMarketKey key, MarketPriceHistory history) {
    final asOf = day(history.fetchedAt);
    final days = _days.putIfAbsent(key.toString(), () => {});
    // The first of the 90 daily points is 90 days ago. Today's live quote
    // remains separate from the last completed day's historical price.
    for (var i = 0; i < history.prices.length; i++) {
      final date = (asOf - history.prices.length + i).toString();
      (days[date] ??= {})['dailyPrice'] = history.prices[i] ?? 0;
    }
    (days[asOf.toString()] ??= {})['historyChecked'] = 1;
    _dirty = true;
  }

  Future<void> save() {
    _writes = _writes.then((_) async {
      if (!_dirty || file == null) return;
      final cutoff = day(DateTime.now()) - 90;
      for (final days in _days.values) {
        days.removeWhere((k, v) => int.parse(k) < cutoff);
      }
      _days.removeWhere((k, v) => v.isEmpty);
      _dirty = false;
      try {
        final tmp = File('${file!.path}.tmp');
        await tmp.parent.create(recursive: true);
        final encoded = _days.length < 64
            ? jsonEncode(_days)
            : await _encodeHistory(_days);
        await tmp.writeAsString(encoded, flush: true);
        await tmp.rename(file!.path);
      } on FileSystemException {
        _dirty = true;
      }
    });
    return _writes;
  }

  bool hasEarlierDay(SharedMarketKey key, int period, DateTime now) {
    final current = day(now);
    return _days[key.toString()]?.entries.any((entry) {
          final offset = current - int.parse(entry.key);
          return offset > 0 &&
              offset <= period &&
              (entry.value.containsKey('total') ||
                  entry.value.containsKey('archiveTotal'));
        }) ??
        false;
  }

  List<num?> salesWindow(SharedMarketKey? key, int period, DateTime end) {
    final values = _days[key.toString()];
    final first = day(end) - period;
    var previous = values?[first.toString()];
    return List<num?>.generate(period, (i) {
      final before = previous;
      final current = previous = values?[(first + i + 1).toString()];
      final a = before?['archiveTotal'], b = current?['archiveTotal'];
      if (a != null && b != null) return b >= a ? b - a : null;
      final x = before?['total'], y = current?['total'];
      return x == null || y == null || y < x ? null : y - x;
    });
  }

  Map<String, dynamic> window(
    SharedMarketKey? key,
    int period,
    DateTime now, {
    OpportunityMarketItem? quote,
  }) {
    final values = _days[key.toString()];
    final today = day(now);
    num? get(int d, String field) => values?[d.toString()]?[field];
    List<num?> series(String field) =>
        List.generate(period + 1, (i) => get(today - period + i, field));
    final prices = List<num?>.generate(period, (i) {
          final d = today - period + i;
          final daily = get(d, 'dailyPrice');
          if (daily != null && daily > 0) return daily;
          return get(d, 'archivePrice') ?? get(d, 'price');
        }),
        stocks = List<num?>.generate(period + 1, (i) {
          final d = today - period + i;
          return (get(d, 'stockAt') ?? -1) >= (get(d, 'archiveStockAt') ?? -1)
              ? get(d, 'stock')
              : get(d, 'archiveStock');
        }),
        orders = series('orders');
    // Daily history ends at yesterday. Only an observed base price can fill
    // today's slot. A snapshot's download time is not its price reading time.
    num? currentPrice;
    num latest = -1;
    void consider(num? price, num? timestamp) {
      if (price == null ||
          price <= 0 ||
          timestamp == null ||
          timestamp <= latest ||
          timestamp > now.millisecondsSinceEpoch ||
          timestamp ~/ Duration.millisecondsPerDay != today) {
        return;
      }
      currentPrice = price;
      latest = timestamp;
    }

    consider(quote?.basePrice, quote?.quoteFetchedAt?.millisecondsSinceEpoch);
    consider(get(today, 'price'), get(today, 'priceAt'));
    consider(get(today, 'archivePrice'), get(today, 'archivePriceAt'));
    final sales = salesWindow(key, period, now);
    double? average(Iterable<num?> ticks) {
      final known = ticks.whereType<num>().toList();
      return known.isEmpty
          ? null
          : known.fold<double>(0, (s, v) => s + v) / known.length;
    }

    num? change(List<num?> ticks) {
      final points = ticks.whereType<num>();
      return points.length < 2 ? null : points.last - points.first;
    }

    final split = period ~/ 2,
        prior = average(sales.take(split)),
        recent = average(sales.skip(split));
    final levels = prices.whereType<num>();
    return {
      'orders': orders,
      'stock': stocks,
      'price': [...prices, currentPrice],
      'sales': sales,
      'analysis': <String, dynamic>{
        'sales': average(sales),
        'previousSales': prior,
        'growth': prior == null || recent == null ? null : recent - prior,
        'change': change(prices),
        'orderChange': change(orders),
        'stockChange': change(stocks),
        'volatility': levels.length < 2
            ? null
            : levels.reduce(math.max) - levels.reduce(math.min),
        'returned':
            stocks.last != null &&
            stocks.last! > 0 &&
            stocks.reversed.skip(1).whereType<num>().firstOrNull == 0,
      },
    };
  }
}
