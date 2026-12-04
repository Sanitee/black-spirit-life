import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import '../../domain/market/market_cancellation.dart';
import '../../domain/market/shared_market_models.dart';
import '../../domain/opportunities/opportunity_market_models.dart';

/// Public price tiers from Arsha's regional market cache. Kept separate from
/// publisher receipts. A missing or malformed item is never an empty market.
class MarketPickListings {
  MarketPickListings({Uri? origin})
    : _origin = origin ?? Uri.https('api.arsha.io', '/');
  final Uri _origin;
  DateTime? _resumeAt;
  DateTime? _protectionAt;
  DateTime? _advertisedRetry;

  DateTime? advertisedRetrySince(DateTime started) {
    final retry = _advertisedRetry;
    if (retry == null ||
        retry.isBefore(started) ||
        (_protectionAt != null && !_protectionAt!.isBefore(started))) {
      return null;
    }
    return _resumeAt;
  }

  bool canRetrySince(DateTime started) =>
      (_protectionAt == null || _protectionAt!.isBefore(started)) &&
      (_resumeAt == null || !_resumeAt!.isAfter(DateTime.now()));

  // Holdings, early picks and the full scan can overlap; all share these
  // three connections even when two tabs or regions are being checked.
  static const _maxConcurrent = 3;
  int _active = 0;
  final _waiting = Queue<Completer<void>>();
  final _clients = Expando<HttpClient>();

  HttpClient _clientFor(MarketCancellationToken token, Duration timeout) {
    final end = token.whenCancelled;
    final active = _clients[end];
    if (active != null) return active;
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..maxConnectionsPerHost = _maxConcurrent;
    _clients[end] = client;
    unawaited(
      end.then((_) {
        _clients[end] = null;
        client.close(force: true);
      }),
    );
    return client;
  }

  Future<void> _acquire() {
    if (_active < _maxConcurrent) {
      _active++;
      return Future.value();
    }
    final ticket = Completer<void>();
    _waiting.addLast(ticket);
    return ticket.future;
  }

  void _release() {
    if (_waiting.isEmpty) {
      _active--;
    } else {
      _waiting.removeFirst().complete();
    }
  }

  static Map<SharedMarketKey, OpportunityMarketItem> decode(
    Object? json,
    Set<SharedMarketKey> wanted,
    DateTime received,
  ) {
    final result = <SharedMarketKey, OpportunityMarketItem>{};
    if (wanted.isEmpty) return result;
    final seen = <SharedMarketKey>{};
    for (final row in json is List ? json : [json]) {
      if (row is! Map ||
          row['id'] is! int ||
          (row['id'] as int) <= 0 ||
          row['sid'] != 0) {
        continue;
      }
      final key = SharedMarketKey(
        region: wanted.first.region,
        itemId: row['id'].toString(),
      );
      if (!wanted.contains(key)) continue;
      if (!seen.add(key)) {
        result.remove(key);
        continue;
      }
      final levels = row['orders'];
      if (levels is! List || levels.length > 1000) continue;
      final asks = <OpportunityMarketLevel>[],
          bids = <OpportunityMarketLevel>[];
      final prices = <int>{};
      var valid = true;
      for (final level in levels) {
        if (level is! Map) {
          valid = false;
          break;
        }
        final price = level['price'],
            sellers = level['sellers'],
            buyers = level['buyers'];
        if (price is! int ||
            price <= 0 ||
            sellers is! int ||
            sellers < 0 ||
            buyers is! int ||
            buyers < 0 ||
            !prices.add(price)) {
          valid = false;
          break;
        }
        if (sellers > 0) {
          asks.add(OpportunityMarketLevel(price: price, quantity: sellers));
        }
        if (buyers > 0) {
          bids.add(OpportunityMarketLevel(price: price, quantity: buyers));
        }
      }
      if (valid) {
        result[key] = OpportunityMarketItem(
          itemId: key.itemId,
          asks: asks,
          bids: bids,
          bookFetchedAt: received,
        );
      }
    }
    return result;
  }

  static SharedMarketKey? _missingItem(
    String message,
    Set<SharedMarketKey> group,
  ) {
    try {
      if (jsonDecode(message) case {
        'status': 404,
        'code': 100,
        'message': final String detail,
      }) {
        final text = detail.toLowerCase();
        for (final key in group) {
          if (text ==
              "the item provided does not exist or has no data "
                  "(${key.region}): '${key.itemId}'/'${key.subId}'") {
            return key;
          }
        }
      }
    } on FormatException {
      // Other responses follow the existing service failure handling.
    }
    return null;
  }

  static bool _hasUnregistrableItem(String message) {
    try {
      return switch (jsonDecode(message)) {
        {
          'status': 500,
          'code': 104,
          'message':
              'One or more requests returned a response indicating that the item cannot be registered.',
        } =>
          true,
        _ => false,
      };
    } on FormatException {
      return false;
    }
  }

  Future<void> fetch(
    Set<SharedMarketKey> keys,
    MarketCancellationToken token, {
    required void Function(Map<SharedMarketKey, OpportunityMarketItem>) onBatch,
    void Function(Iterable<SharedMarketKey>)? onMissing,
  }) async {
    if (keys.isEmpty) return;
    final region = keys.first.region;
    if ((region != 'eu' && region != 'na') ||
        keys.any((k) => k.region != region || k.subId != 0)) {
      return;
    }
    if (_resumeAt?.isAfter(DateTime.now()) ?? false) return;
    final pending = keys.toList();
    const timeout = Duration(seconds: 6);
    const size = 32;
    token.throwIfCancelled();
    final client = _clientFor(token, timeout);
    var consecutiveFailures = 0, stopped = false;
    Future<void> readGroup(
      Set<SharedMarketKey> group,
      int namedRetries, {
      bool partition = false,
    }) async {
      if (stopped || (_resumeAt?.isAfter(DateTime.now()) ?? false)) return;
      token.throwIfCancelled();
      final retry = <Set<SharedMarketKey>>[];
      var nextNamed = namedRetries, split = partition;
      Future<void> receive() async {
        await _acquire();
        HttpClientRequest? opened;
        var finished = false;
        try {
          token.throwIfCancelled();
          if (stopped || (_resumeAt?.isAfter(DateTime.now()) ?? false)) return;
          final uri = _origin.replace(
            path: '/v2/$region/GetBiddingInfoList',
            queryParameters: {
              'id': group.map((k) => k.itemId).join(','),
              'sid': group.map((k) => k.subId).join(','),
            },
          );
          final request = await client
              .getUrl(uri)
              .then((value) {
                if (finished || token.isCancelled) {
                  value.abort();
                } else {
                  opened = value;
                }
                return value;
              })
              .timeout(timeout);
          request.followRedirects = false;
          final response = await request.close().timeout(timeout);
          if (response.statusCode != HttpStatus.ok) {
            // Throttling and protection apply to the service. A bad item
            // group can fail independently of the following groups.
            final code = response.statusCode;
            stopped =
                stopped ||
                code == 403 ||
                code == 429 ||
                code == 503 ||
                response.headers.value(HttpHeaders.retryAfterHeader) != null;
            var protection = code == 403;
            if (stopped) await response.listen(null).cancel();
            if (!stopped) {
              // The provider names an unavailable item when it rejects a
              // whole batch. Retry the remaining items, with a bounded cost
              // even when the source has no data for most of the group.
              final prefix = <int>[];
              await for (final chunk in response.timeout(timeout)) {
                prefix.addAll(chunk.take(4096 - prefix.length));
                if (prefix.length == 4096) break;
              }
              final message = utf8.decode(prefix, allowMalformed: true);
              final lower = message.toLowerCase();
              protection =
                  lower.contains('blocked') || lower.contains('imperva');
              if (!protection && code == HttpStatus.notFound) {
                final missing = _missingItem(message, group);
                if (missing != null) {
                  if (namedRetries < 2 && group.length > 1) {
                    nextNamed++;
                    retry.add({...group}..remove(missing));
                    onMissing?.call([missing]);
                  } else {
                    onMissing?.call(group);
                  }
                  return;
                }
              }
              if (!protection &&
                  code == HttpStatus.internalServerError &&
                  _hasUnregistrableItem(message)) {
                // An explicit item rejection invalidates this batch, not its
                // neighbours. Bound recovery to two levels (32 -> 8 -> 4).
                // The shared pool can read independent partitions concurrently.
                final width = group.length > 8 ? 8 : 4;
                if (group.length > width &&
                    (!partition || width == 4) &&
                    namedRetries < 2) {
                  final items = group.toList();
                  for (var i = 0; i < items.length; i += width) {
                    retry.add(items.skip(i).take(width).toSet());
                  }
                  split = true;
                } else {
                  onMissing?.call(group);
                }
                return;
              }
              stopped = stopped || protection || ++consecutiveFailures >= 2;
            }
            if (protection) _protectionAt = DateTime.now().toUtc();
            if (protection ||
                code == 429 ||
                code == 503 ||
                response.headers.value(HttpHeaders.retryAfterHeader) != null) {
              final retry = response.headers.value(
                HttpHeaders.retryAfterHeader,
              );
              final received = DateTime.now().toUtc();
              DateTime? advertised;
              if (retry != null) {
                final seconds = int.tryParse(retry);
                try {
                  if (seconds == null) {
                    advertised = HttpDate.parse(retry);
                  } else if (seconds >= 0) {
                    advertised = received.add(Duration(seconds: seconds));
                  }
                } on FormatException {
                  // Malformed dates fall back to the usual service pause.
                }
              }
              final until =
                  advertised ?? received.add(const Duration(minutes: 1));
              if (!protection &&
                  (code == 429 || code == 503) &&
                  advertised != null) {
                _advertisedRetry = until.isBefore(received) ? received : until;
              } else {
                _advertisedRetry = null;
              }
              if (_resumeAt == null || until.isAfter(_resumeAt!)) {
                _resumeAt = until;
              }
            }
            return;
          }
          final bytes = await response.timeout(timeout).fold(<int>[], (
            part,
            chunk,
          ) {
            if (part.length + chunk.length > 1024 * 1024) {
              throw const FormatException('Market response too large');
            }
            return part..addAll(chunk);
          });
          token.throwIfCancelled();
          final items = decode(
            jsonDecode(utf8.decode(bytes)),
            group,
            DateTime.now().toUtc(),
          );
          consecutiveFailures = 0;
          onBatch(items);
          if (items.length < group.length) {
            onMissing?.call(group.where((key) => !items.containsKey(key)));
          }
        } on MarketFetchCancelledException {
          rethrow;
        } on Exception {
          opened?.abort();
          if (++consecutiveFailures >= 2) stopped = true;
        } finally {
          finished = true;
          _release();
        }
      }

      await receive();
      if (retry.isNotEmpty && !stopped) {
        await Future.wait([
          for (final part in retry)
            readGroup(part, nextNamed, partition: split),
        ]);
      }
    }

    await Future.wait([
      for (var i = 0; i < pending.length; i += size)
        readGroup(pending.skip(i).take(size).toSet(), 0),
    ]);
    token.throwIfCancelled();
  }
}

/// Require a fresh publisher quote and compare scoped quantities. An
/// all-enhancement total is only an upper bound for a particular grade.
OpportunityMarketItem? corroboratedPickListing(
  OpportunityMarketItem official,
  OpportunityMarketItem book,
  DateTime now, {
  Duration maxBookAge = const Duration(minutes: 5),
}) {
  if (official.itemId != book.itemId ||
      official.subId != book.subId ||
      official.unlisted ||
      !official.quoteIsFresh(now, sharedMarketFreshness) ||
      !book.bookIsFresh(now, maxBookAge)) {
    return null;
  }
  final stock = book.asks!.fold<int>(0, (sum, level) => sum + level.quantity);
  if (official.aggregateStock case final total?) {
    if (stock > total) return null;
  } else if (official.stock != null && official.stock != stock) {
    return null;
  }
  return official.mergeFrom(
    OpportunityMarketItem(
      itemId: book.itemId,
      subId: book.subId,
      asks: book.asks,
      bids: book.bids,
      bookFetchedAt: book.bookFetchedAt,
    ),
  );
}
