import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../lib/data/opportunities/market_eligibility.dart';
import '../../lib/data/opportunities/opportunity_market_codec.dart';
import '../../lib/domain/catalog/enhanceable_market_items.dart';

const dayMs = 86400000;
int nowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

class Source {
  Source(this.host);
  final String host;
  final client = HttpClient()..userAgent = 'BlackSpiritLife/market-snapshot';
  bool paused = false;
  int errors = 0;

  Future<Uint8List?> read(
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    if (paused) return null;
    try {
      final uri = Uri.https(host, path, query);
      final req = await client
          .openUrl(body == null ? 'GET' : 'POST', uri)
          .timeout(const Duration(seconds: 12));
      req.followRedirects = false;
      req.headers.set('Accept', 'application/json, application/octet-stream');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 15));
      final bytes = BytesBuilder(copy: false);
      await for (final part in res.timeout(const Duration(seconds: 15))) {
        if (bytes.length + part.length > 8 * 1024 * 1024)
          throw const FormatException('Large response');
        bytes.add(part);
      }
      final data = bytes.takeBytes();
      if ([401, 403, 429, 503].contains(res.statusCode) ||
          res.headers.value('retry-after') != null ||
          res.headers.contentType?.mimeType == 'text/html' ||
          (data.isNotEmpty && data.first == 60)) {
        paused = true;
        stderr.writeln('$host paused (HTTP ${res.statusCode})');
        return null;
      }
      if (![200, 207].contains(res.statusCode)) return null;
      errors = 0;
      return data;
    } on Exception {
      if (++errors >= 3) paused = true;
      return null;
    }
  }
}

Iterable<List<T>> groups<T>(List<T> all, int size) sync* {
  for (var i = 0; i < all.length; i += size) {
    yield all.sublist(i, math.min(i + size, all.length));
  }
}

Object? decode(Uint8List? bytes) {
  if (bytes == null) return null;
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return null;
  }
}

Future<void> main(List<String> args) async {
  if (args.length != 3 ||
      !['eu', 'na'].contains(args[0]) ||
      !['batch', 'finish'].contains(args[1]))
    throw ArgumentError('REGION batch|finish DIRECTORY');
  final region = args[0],
      finish = args[1] == 'finish',
      dir = Directory(args[2]);
  dir.createSync(recursive: true);
  final market = Source('$region-trade.naeu.playblackdesert.com');
  final mirror = Source('api.arsha.io'), history = Source('bdolytics.com');
  final catalog =
      jsonDecode(File('assets/data/app-data.json').readAsStringSync()) as Map;
  final ids = (catalog['marketIds'] as Map).values
      .map((id) => id.toString())
      .where(isOpportunityMarketRequestEligible)
      .where((id) => !isEnhanceableMarketItemId(id))
      .toSet()
      .toList();
  final path = File('${dir.path}/$region.json.gz');
  final data = path.existsSync()
      ? jsonDecode(utf8.decode(gzip.decode(path.readAsBytesSync()))) as Map
      : {'version': 1, 'region': region, 'items': {}, 'totals': {}};
  if (data['version'] != 1 || data['region'] != region)
    throw const FormatException('Wrong snapshot');
  final items = data['items'] as Map, totals = data['totals'] as Map;
  final start = nowMs(), day = start ~/ dayMs;
  // Retry missing historical days on the next UTC day. These totals describe
  // completed days and are shared across all hourly collections.
  final seedHistory = data['historyCheckedDay'] != day;
  // Every item retains the time at which its own listings were read.
  items.removeWhere((_, v) => v[0] < start - 2 * dayMs);
  for (final samples in totals.values.cast<Map>()) {
    samples.removeWhere((d, _) => int.parse(d) < day - 9);
  }
  final quotes = <String, List<int>>{};
  final scratch = File('${dir.path}/$region-quotes.json');
  var changed = 0;
  try {
    if (!finish) {
      for (final group in groups(ids, 100)) {
        final reply = decode(
          await market.read(
            '/Trademarket/GetWorldMarketSearchList',
            body: {'searchResult': group.join(',')},
          ),
        );
        if (reply case {'resultCode': 0, 'resultMsg': final String message}) {
          final wanted = group.toSet();
          for (final line in message.split('|')) {
            final bits = line.split('-');
            if (bits.length != 4 || !wanted.remove(bits.first)) continue;
            final values = bits.skip(1).map(int.tryParse).toList();
            if (values.any((i) => i == null || i < 0) || values[1] == 0)
              continue;
            quotes[bits.first] = values.cast<int>();
          }
        }
        if (market.paused) break;
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
      // Arsha's regional summary endpoint also returns identified stock and prices.
      for (final group in groups(
        ids.where((id) => !quotes.containsKey(id)).toList(),
        100,
      )) {
        final reply = decode(
          await mirror.read(
            '/v2/$region/GetWorldMarketSearchList',
            query: {'ids': group.join(',')},
          ),
        );
        for (final row in reply is List ? reply : [reply]) {
          if (row
              case {
                'id': final int id,
                'currentStock': final int stock,
                'basePrice': final int price,
                'totalTrades': final int trades,
              }
              when group.contains('$id') &&
                  stock >= 0 &&
                  price > 0 &&
                  trades >= 0) {
            quotes['$id'] = [stock, price, trades];
          }
        }
        if (mirror.paused) break;
        await Future<void>.delayed(const Duration(milliseconds: 1000));
      }
      if (quotes.isEmpty) throw StateError('No regional quotes');
      scratch.writeAsStringSync(
        jsonEncode({
          'at': start,
          'rows': quotes,
          'publisherPaused': market.paused,
        }),
      );
      for (final e in quotes.entries) {
        (totals[e.key] ??= {})['$day'] = e.value[2];
      }
      // Seed demand from full UTC days when available. Daily cumulative totals
      // collected above also build a seven-day window independently over time.
      Future<void> readHistory() async {
        for (final group in groups(
          quotes.keys.where((id) => (totals[id] as Map).length < 6).toList(),
          12,
        )) {
          if (history.paused) return;
          const method = 'market.getMarketItem';
          final inputs = [
            for (final id in group)
              {
                'language': 'en',
                'region': region.toUpperCase(),
                'itemId': int.parse(id),
                'timespan': 180,
              },
          ];
          final batch = group.length > 1;
          final reply = decode(
            await history.read(
              '/api/trpc/${List.filled(group.length, method).join(',')}',
              query: {
                if (batch) 'batch': '1',
                'input': jsonEncode(
                  batch
                      ? {
                          for (var i = 0; i < inputs.length; i++)
                            '$i': inputs[i],
                        }
                      : inputs.first,
                ),
              },
            ),
          );
          for (final entry in reply is List ? reply : [reply]) {
            if (entry case {
              'result': {
                'data': {
                  'itemId': final int id,
                  'enhancementLevels': final List levels,
                },
              },
            } when group.contains('$id')) {
              final samples = <int, (int, int)>{};
              for (final level in levels) {
                if (level case {
                  'enhancementLevel': 0,
                  'history': final List rows,
                }) {
                  for (final row in rows) {
                    if (row case {
                      'time': final String date,
                      'totalTrades': final int total,
                    } when total >= 0) {
                      final stamp = DateTime.tryParse(
                        RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(date)
                            ? date
                            : '${date}Z',
                      );
                      if (stamp == null) continue;
                      final ms = stamp.millisecondsSinceEpoch, d = ms ~/ dayMs;
                      if (d >= day - 9 && d < day && (samples[d]?.$1 ?? 0) < ms)
                        samples[d] = (ms, total);
                    }
                  }
                }
              }
              for (final e in samples.entries) {
                (totals['$id'] as Map).putIfAbsent(
                  '${e.key}',
                  () => e.value.$2,
                );
              }
            }
          }
          if (reply == null) return;
          await Future<void>.delayed(const Duration(milliseconds: 1200));
        }
      }

      final archive = seedHistory ? readHistory() : Future<void>.value();
      if (seedHistory) data['historyCheckedDay'] = day;
      for (final group in groups(quotes.keys.toList(), 24)) {
        if (mirror.paused) break;
        final reply = decode(
          await mirror.read(
            '/v2/$region/GetBiddingInfoList',
            query: {
              'id': group.join(','),
              'sid': List.filled(group.length, '0').join(','),
            },
          ),
        );
        for (final row in reply is List ? reply : [reply]) {
          if (row
              case {'id': final int id, 'sid': 0, 'orders': final List orders}
              when group.contains('$id') &&
                  orders.isNotEmpty &&
                  orders.length <= 1000) {
            final seen = <int>{}, tiers = <List<int>>[];
            var stock = 0, valid = true;
            for (final level in orders) {
              if (level case {
                'price': final int p,
                'sellers': final int s,
                'buyers': final int b,
              } when p > 0 && s >= 0 && b >= 0 && seen.add(p)) {
                stock += s;
                if (s + b > 0) tiers.add([p, s, b]);
              } else {
                valid = false;
                break;
              }
            }
            final quote = quotes['$id']!;
            if (valid && stock == quote[0]) {
              items['$id'] = [start, quote[1], tiers];
              changed++;
            }
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 1000));
      }
      await archive;
    } else {
      final saved = jsonDecode(scratch.readAsStringSync()) as Map;
      if (saved['publisherPaused'] == true) return;
      for (final e in (saved['rows'] as Map).entries) {
        quotes[e.key as String] = (e.value as List).cast<int>();
      }
      final since = saved['at'] as int;
      final deadline = since + const Duration(minutes: 43).inMilliseconds;
      final cursor = (data['lastAttemptedId'] as int?) ?? 0;
      final pending =
          quotes.keys.where((id) => (items[id]?[0] ?? 0) < since).toList()
            ..sort((a, b) {
              final age = ((items[a]?[0] ?? 0) as int).compareTo(
                (items[b]?[0] ?? 0) as int,
              );
              if (age != 0) return age;
              final left = int.parse(a), right = int.parse(b);
              if ((left > cursor) != (right > cursor))
                return left > cursor ? -1 : 1;
              return left.compareTo(right);
            });
      for (final group in groups(pending, 24)) {
        if (nowMs() >= deadline || market.paused) break;
        final observedAt = nowMs();
        final summary = decode(
          await market.read(
            '/Trademarket/GetWorldMarketSearchList',
            body: {'searchResult': group.join(',')},
          ),
        );
        final bases = <String, int>{};
        if (summary case {'resultCode': 0, 'resultMsg': final String msg}) {
          for (final row in msg.split('|')) {
            final fields = row.split('-');
            if (fields.length != 4 || !group.contains(fields.first)) continue;
            final base = int.tryParse(fields[2]);
            if (base != null && base > 0) bases[fields.first] = base;
          }
        }
        for (final e in bases.entries) {
          if (nowMs() >= deadline || market.paused) break;
          data['lastAttemptedId'] = int.parse(e.key);
          await Future<void>.delayed(const Duration(milliseconds: 2200));
          final bytes = await market.read(
            '/Trademarket/GetBiddingInfoList',
            body: {'keyType': 0, 'mainKey': int.parse(e.key), 'subKey': 0},
          );
          if (bytes == null) continue;
          try {
            final book = decodeOpportunityOrderBook(
              bytes: bytes,
              itemId: e.key,
              fetchedAt: DateTime.now(),
            );
            final prices = <int, List<int>>{};
            for (final l in book.asks!) {
              (prices[l.price] ??= [l.price, 0, 0])[1] = l.quantity;
            }
            for (final l in book.bids!) {
              (prices[l.price] ??= [l.price, 0, 0])[2] = l.quantity;
            }
            // This book is the publisher's own level-by-level observation. The
            // nearby summary supplies its base price. Use the book for actual
            // stock, including when an order filled between these two readings.
            items[e.key] = [observedAt, e.value, prices.values.toList()];
            changed++;
          } on FormatException {
            continue;
          }
        }
      }
    }
    if (items.isEmpty && finish)
      throw StateError('No exact listings for $region');
    data['checkedAt'] = start;
    data['coverage'] = {
      'quoted': quotes.length,
      'withListings': items.length,
      'readThisPass': changed,
    };

    final temp = File('${path.path}.tmp');
    temp.writeAsBytesSync(
      gzip.encode(utf8.encode(jsonEncode(data))),
      flush: true,
    );
    temp.renameSync(path.path);
    print(
      '$region: ${quotes.length} distinct quotes, $changed verified books, ${items.length} available',
    );
  } finally {
    for (final source in [market, mirror, history]) {
      source.client.close(force: true);
    }
  }
}
